//
//  FediverseService.swift
//  Monal
//
//  isaCloud fediverse: the friends of the fediverse, per account (docs/implementacao-fediverso-ios.md, sections 4 and 6.5). It links the account
//  to its instance, reads who the person follows and keeps that list only on this device, compares it with the directory of the server and
//  confirms the people who asked, even with the screen closed. The main app starts it once; the notification extension never does.
//  Disk, the hashes and the network are never on the main queue: the main actor only waits for them.
//

import Foundation
import monalxmpp

/// isaCloud fediverse: the first answer of a call (or its time limit) resumes the continuation; a second one is ignored
private final class FediverseOnceGate {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if claimed {
            return false
        }
        claimed = true
        return true
    }
}

/// isaCloud fediverse: an authorization of this app that waits for its callback. It lives in memory only (one per account and kind)
private struct FediversePendingAuthorization {
    let kind: FediverseCallback.Kind
    let key: String
    let expiresAt: Date
    /// the epoch of the account when it started: a change of the link makes it void
    let epoch: Int
    let api: String?
    let app: FediverseInstanceClient.AppRegistration?
    let verifier: String?
}

/// isaCloud fediverse: the answer of the inbox, with the matches already read from the dictionaries
private struct FediverseInbox {
    let questions: [String]
    let matches: [(jid: String, address: String, partner: String?)]
}

/// isaCloud fediverse: what the service keeps for one account, in memory
private struct FediverseAccountState {
    var pending: FediversePendingAuthorization?
    var list: FediverseLocalList?
    var friends: [FediverseFriend] = []
    var syncRunning = false
    var syncAgain = false
    var searchRunning = false
    var searchAgainInterval: TimeInterval?
    /// the next search forgets who was asked before (the partner servers were turned on)
    var searchFromScratch = false
}

/// isaCloud fediverse: the service. Main actor for its state; the work runs in the protocol layer, the instance and the disk
@MainActor
final class FediverseService {

    static let shared = FediverseService()
    static let callbackScheme = "isacloud-fediverse"
    /// the friends or the list of an account changed; object is the account id (NSNumber)
    static let updated = Notification.Name("isaCloudFediverseUpdated")

    /// start and finish: the instance answers in up to 30 seconds
    private static let linkTimeout: TimeInterval = 30
    /// the other calls of the protocol
    private static let shortTimeout: TimeInterval = 20
    /// how long a finish waits for the account to reconnect
    private static let connectWait: TimeInterval = 15
    private static let pendingLifetime: TimeInterval = 10 * 60
    private static let maxSyncRounds = 3
    private static let syncAgainDelay: UInt64 = 30 * 1_000_000_000
    /// for the first person who accepts the partners, the server still has to get their codes. More than the short interval between searches
    /// (1 minute), otherwise the second search would be skipped
    private static let partnersSearchAgainDelay: UInt64 = 75 * 1_000_000_000

    private let store: FediverseLocalStore
    private var started = false
    private var observers: [NSObjectProtocol] = []
    private var states: [Int: FediverseAccountState] = [:]
    /// per account, never removed: a change of the link makes every load that started before it give up
    private var epochs: [Int: Int] = [:]
    /// isaCloud fediverse: per account, whether it is linked to the fediverse; a missing value means it is not known yet
    private var linkedState: [Int: Bool] = [:]

    private init() {
        let directory = (try? FediverseLocalStore.defaultDirectory())
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("isaCloudFediverse", isDirectory: true)
        store = FediverseLocalStore(directory: directory)
    }

    // MARK: start

    /// isaCloud fediverse: once, at the launch of the main app. It watches the catch-up of the accounts, the changes that come from the
    /// server and the removal of accounts; it also deletes the lists of accounts that are gone
    func start() {
        guard !started else {
            return
        }
        started = true
        FediverseInstanceClient.trace = { text in
            DDLogInfo("isaCloud fediverse: instance: \(text)")
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSNotification.Name(kMonalFinishedCatchup), object: nil, queue: nil) { [weak self] notification in
            // isaCloud fediverse: posted on the receive queue of the account, so it only jumps to the main queue here
            guard let account = notification.object as? xmpp else {
                return
            }
            Task { @MainActor in
                self?.scheduleSync(account)
            }
        })
        observers.append(center.addObserver(forName: NSNotification.Name(kMonalIsaCloudFediverseChanged), object: nil, queue: nil) { [weak self] notification in
            guard let account = notification.object as? xmpp else {
                return
            }
            Task { @MainActor in
                self?.scheduleSync(account)
            }
        })
        observers.append(center.addObserver(forName: NSNotification.Name(kMonalIsaCloudAccountRemoved), object: nil, queue: nil) { [weak self] notification in
            guard let accountID = notification.userInfo?["accountID"] as? NSNumber else {
                return
            }
            Task { @MainActor in
                self?.forgetAccount(accountID.intValue)
            }
        })
        pruneOrphanFiles()
    }

    /// deletes the files of the accounts that are not in the app anymore. Nothing is deleted when the list of accounts is empty or cannot be read
    private func pruneOrphanFiles() {
        let store = self.store
        Task.detached(priority: .utility) {
            guard let rows = DataLayer.sharedInstance().accountList() as? [[String: Any]], !rows.isEmpty else {
                return
            }
            let ids = Set(rows.compactMap { ($0["account_id"] as? NSNumber)?.intValue })
            guard !ids.isEmpty else {
                return
            }
            for id in store.accountIDsOnDisk() where !ids.contains(id) {
                store.remove(accountID: id)
            }
        }
    }

    // MARK: availability and state for the screens

    /// the feature is announced by the server and the account is not supervised (supervised accounts neither use it nor show it)
    static func isAvailable(_ account: xmpp) -> Bool {
        return account.supportsFediverse() && !IsaCloudSupervision.isSupervised(accountID: account.accountID)
    }

    /// the connected accounts where the feature is available
    static func availableAccounts() -> [xmpp] {
        let connected = (MLXMPPManager.sharedInstance().connectedXMPP as? [xmpp]) ?? []
        return connected.filter { isAvailable($0) }
    }

    /// true when the account is bound (or further): it answers the calls of the protocol
    func waitUntilConnected(_ account: xmpp, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !isBound(account) {
            // isaCloud fediverse: a cancelled task does not sleep, so without this check the loop would spin on the main queue
            if Task.isCancelled || Date() >= deadline {
                return false
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return true
    }

    /// the link of the account, or nil when it is not linked
    func fetchLink(_ account: xmpp) async throws -> FediverseLink? {
        let id = accountID(account)
        // isaCloud fediverse: an answer that comes after an unlink or a new link is old, so it does not change the remembered state
        let startedEpoch = epoch(id)
        let dictionary = try await rawLink(account)
        if dictionary.isEmpty {
            if epoch(id) == startedEpoch {
                setLinked(false, for: id)
            }
            return nil
        }
        guard let link = FediverseLink(dictionary: dictionary) else {
            throw FediverseError.generic
        }
        if epoch(id) == startedEpoch {
            setLinked(true, for: id)
        }
        return link
    }

    /// isaCloud fediverse: true only when the account is known to be linked (the menu shows its icon)
    func isLinked(accountID: Int) -> Bool {
        return linkedState[accountID] == true
    }

    /// isaCloud fediverse: asks the link of each connected account whose state is not known yet; the errors are ignored
    func refreshLinkStates() {
        for account in FediverseService.availableAccounts() where linkedState[accountID(account)] == nil {
            Task { @MainActor in
                _ = try? await self.fetchLink(account)
            }
        }
    }

    /// isaCloud fediverse: the notification comes only when the value changes
    private func setLinked(_ linked: Bool, for id: Int) {
        guard linkedState[id] != linked else {
            return
        }
        linkedState[id] = linked
        notify(id)
    }

    /// what the screen shows about the local list (from the last read of this session)
    func listInfo(_ account: xmpp) -> FediverseListInfo? {
        guard let list = state(accountID(account)).list else {
            return nil
        }
        return FediverseListInfo(loadedAt: list.loadedAt, count: list.entries.count, truncated: list.truncated)
    }

    /// the confirmed friends, in order of name (the address when there is no name)
    func friends(_ account: xmpp) -> [FediverseFriend] {
        return state(accountID(account)).friends
    }

    /// when the screen opens: reads the inbox and searches (the search has its own interval)
    func refresh(_ account: xmpp) {
        guard FediverseService.isAvailable(account) else {
            return
        }
        scheduleSync(account)
        scheduleSearch(account, interval: FediverseSearchPolicy.minSearchInterval)
    }

    // MARK: link

    /// starts the link: the instance is checked by the server before the answer. Nothing is saved until finishLink
    func startLink(_ account: xmpp, address: String, discoverable: Bool) async throws -> FediverseAuthorization {
        return try await traced("start link", account) { try await runStartLink(account, address: address, discoverable: discoverable) }
    }

    private func runStartLink(_ account: xmpp, address: String, discoverable: Bool) async throws -> FediverseAuthorization {
        guard let normalized = FediverseAddress.normalize(address) else {
            throw FediverseError.invalidAddress
        }
        try checkAvailable(account)
        let answer: [AnyHashable: Any] = try await call(FediverseService.linkTimeout) { (finish: @escaping (Swift.Result<[AnyHashable: Any], FediverseError>) -> Void) in
            account.isaCloudFediverseStart(normalized, discoverable: discoverable) { session, code in
                finish(code == nil ? .success(session ?? [:]) : .failure(FediverseError(code: code)))
            }
        }
        guard let key = answer["session"] as? String, !key.isEmpty,
              let text = answer["url"] as? String, let url = URL(string: text), url.scheme?.lowercased() == "https" else {
            throw FediverseError.generic
        }
        let expiresAt = (answer["expires"] as? Date) ?? Date().addingTimeInterval(FediverseService.pendingLifetime)
        let id = accountID(account)
        let currentEpoch = epoch(id)
        // isaCloud fediverse: a new start replaces the pending one of the same account
        mutate(id) { state in
            state.pending = FediversePendingAuthorization(kind: .link, key: key, expiresAt: expiresAt, epoch: currentEpoch, api: nil, app: nil, verifier: nil)
        }
        return FediverseAuthorization(url: url, kind: .link, key: key, expiresAt: expiresAt)
    }

    /// the return of the browser for the link: only the session this app opened counts. Confirms the link and drops the old list if the address changed
    func finishLink(_ account: xmpp, authorization: FediverseAuthorization, callback: URL) async throws -> FediverseLink {
        return try await traced("finish link", account) { try await runFinishLink(account, authorization: authorization, callback: callback) }
    }

    private func runFinishLink(_ account: xmpp, authorization: FediverseAuthorization, callback: URL) async throws -> FediverseLink {
        guard await waitUntilConnected(account, timeout: FediverseService.connectWait) else {
            throw FediverseError.noConnection
        }
        let id = accountID(account)
        guard let answer = FediverseCallback.parse(callback.absoluteString), answer.kind == .link, answer.key == authorization.key else {
            throw FediverseError.ignoredCallback
        }
        guard pendingFor(id, kind: .link, key: authorization.key) != nil else {
            throw FediverseError.sessionExpired
        }
        // isaCloud fediverse: the pending authorization is used once
        mutate(id) { state in
            state.pending = nil
        }
        if let error = answer.error {
            throw error == "access_denied" ? FediverseError.accessDenied : FediverseError.generic
        }
        guard let code = answer.code else {
            throw FediverseError.generic
        }
        let dictionary: [AnyHashable: Any] = try await call(FediverseService.linkTimeout) { (finish: @escaping (Swift.Result<[AnyHashable: Any], FediverseError>) -> Void) in
            account.isaCloudFediverseFinish(authorization.key, code: code) { link, errorCode in
                finish(errorCode == nil ? .success(link ?? [:]) : .failure(FediverseError(code: errorCode)))
            }
        }
        guard let link = FediverseLink(dictionary: dictionary) else {
            throw FediverseError.generic
        }
        // isaCloud fediverse: the link changed, so every load that is still running gives up; the old list stays only for the same address
        bumpEpoch(id)
        setLinked(true, for: id)
        mutate(id) { state in
            state.list = nil
            state.friends = []
        }
        let store = self.store
        let jid = jid(account)
        let address = link.address
        await offMain { () -> Void in
            store.removeUnlessValid(accountID: id, jid: jid, address: address)
        }
        notify(id)
        scheduleSync(account)
        return link
    }

    /// the link, with a new "me encontrem" value. The value changes only after the answer
    func setDiscoverable(_ account: xmpp, _ discoverable: Bool) async throws -> FediverseLink {
        return try await traced("change visibility", account) { try await runSettings(account, discoverable: discoverable, partnersAccepted: nil) }
    }

    /// the link, with the partner servers turned on or off. `discoverable` repeats the current value, which the request needs.
    /// When turned on, it searches now and once more a little later
    func setPartnersAccepted(_ account: xmpp, discoverable: Bool, accepted: Bool) async throws -> FediverseLink {
        let link = try await traced("change partner servers", account) {
            try await runSettings(account, discoverable: discoverable, partnersAccepted: accepted)
        }
        scheduleSync(account)
        if accepted {
            // isaCloud fediverse: when the option is turned off the server forgets the questions to the partners. Without forgetting them here too,
            // whoever turns it on again would wait up to 7 days to find the same people
            mutate(accountID(account)) { state in
                state.searchFromScratch = true
            }
            scheduleSearch(account, interval: FediverseSearchPolicy.shortSearchInterval)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: FediverseService.partnersSearchAgainDelay)
                self?.scheduleSearch(account, interval: FediverseSearchPolicy.shortSearchInterval)
            }
        }
        return link
    }

    private func runSettings(_ account: xmpp, discoverable: Bool, partnersAccepted: Bool?) async throws -> FediverseLink {
        let dictionary: [AnyHashable: Any] = try await call(FediverseService.shortTimeout) { (finish: @escaping (Swift.Result<[AnyHashable: Any], FediverseError>) -> Void) in
            account.isaCloudFediverseSetDiscoverable(discoverable, peersAccepted: partnersAccepted.map { NSNumber(value: $0) }) { link, code in
                finish(code == nil ? .success(link ?? [:]) : .failure(FediverseError(code: code)))
            }
        }
        guard let link = FediverseLink(dictionary: dictionary) else {
            throw FediverseError.generic
        }
        notify(accountID(account))
        return link
    }

    /// unlinks the account: the server removes its questions and confirmations; here the list, the pending authorizations and the friends go away
    func unlink(_ account: xmpp) async throws {
        return try await traced("unlink", account) { try await runUnlink(account) }
    }

    private func runUnlink(_ account: xmpp) async throws {
        let id = accountID(account)
        try await call(FediverseService.shortTimeout) { (finish: @escaping (Swift.Result<Void, FediverseError>) -> Void) in
            account.isaCloudFediverseUnlink { code in
                finish(code == nil ? .success(()) : .failure(FediverseError(code: code)))
            }
        }
        bumpEpoch(id)
        setLinked(false, for: id)
        mutate(id) { state in
            state.pending = nil
            state.list = nil
            state.friends = []
        }
        let store = self.store
        await offMain { () -> Void in
            store.remove(accountID: id)
        }
        notify(id)
    }

    // MARK: list

    /// the second authorization: the app registers itself in the instance and returns the address to open in the browser
    func startList(_ account: xmpp) async throws -> FediverseAuthorization {
        return try await traced("start list", account) { try await runStartList(account) }
    }

    private func runStartList(_ account: xmpp) async throws -> FediverseAuthorization {
        try checkAvailable(account)
        let id = accountID(account)
        guard let link = try await fetchLink(account) else {
            throw FediverseError.notLinked
        }
        let currentEpoch = epoch(id)
        let client = FediverseInstanceClient()
        let app = try await client.registerApp(api: link.api)
        let supportsPKCE = await client.supportsPKCE(api: link.api)
        let verifier: String? = supportsPKCE ? FediversePKCE.makeVerifier() : nil
        let state = FediversePKCE.makeState()
        let url = try FediverseInstanceClient.authorizeURL(api: link.api, app: app, state: state,
                                                           challenge: verifier.map { FediversePKCE.challenge(for: $0) })
        guard epoch(id) == currentEpoch else {
            throw FediverseError.sessionExpired
        }
        let expiresAt = Date().addingTimeInterval(FediverseService.pendingLifetime)
        mutate(id) { stateOfAccount in
            stateOfAccount.pending = FediversePendingAuthorization(kind: .list, key: state, expiresAt: expiresAt, epoch: currentEpoch,
                                                                   api: link.api, app: app, verifier: verifier)
        }
        return FediverseAuthorization(url: url, kind: .list, key: state, expiresAt: expiresAt)
    }

    /// the return of the second authorization: reads the list straight from the instance and keeps it on this device only.
    /// Then it reads the inbox and searches again (short interval), so both sides see each other
    func finishList(_ account: xmpp, authorization: FediverseAuthorization, callback: URL) async throws -> FediverseListInfo {
        return try await traced("load list", account) { try await runFinishList(account, authorization: authorization, callback: callback) }
    }

    private func runFinishList(_ account: xmpp, authorization: FediverseAuthorization, callback: URL) async throws -> FediverseListInfo {
        guard await waitUntilConnected(account, timeout: FediverseService.connectWait) else {
            throw FediverseError.noConnection
        }
        let id = accountID(account)
        guard let answer = FediverseCallback.parse(callback.absoluteString), answer.kind == .list, answer.key == authorization.key else {
            throw FediverseError.ignoredCallback
        }
        guard let pending = pendingFor(id, kind: .list, key: authorization.key), let api = pending.api, let app = pending.app else {
            throw FediverseError.sessionExpired
        }
        mutate(id) { state in
            state.pending = nil
        }
        if let error = answer.error {
            throw error == "access_denied" ? FediverseError.accessDenied : FediverseError.generic
        }
        guard let code = answer.code else {
            throw FediverseError.generic
        }
        guard let link = try await fetchLink(account) else {
            throw FediverseError.notLinked
        }
        guard link.api.caseInsensitiveCompare(api) == .orderedSame else {
            throw FediverseError.sessionExpired
        }
        let currentEpoch = epoch(id)
        let result = try await FediverseInstanceClient().loadFollowing(api: link.api, address: link.address, app: app,
                                                                       verifier: pending.verifier, code: code)
        guard epoch(id) == currentEpoch else {
            throw FediverseError.sessionExpired
        }
        let now = Date()
        let store = self.store
        let jid = jid(account)
        let address = link.address
        // isaCloud fediverse: the search memory of the same address stays; a new address starts clean
        let previous: FediverseLocalList? = await offMain { () -> FediverseLocalList? in
            store.read(accountID: id, jid: jid, address: address)
        }
        let list = FediverseLocalList(jid: jid, address: address,
                                      entries: result.entries.map { FediverseLocalEntry(address: $0.address, name: $0.name) },
                                      loadedAt: now, truncated: result.truncated,
                                      lastSearchAt: previous?.lastSearchAt, asked: previous?.asked ?? [:])
        let saved: Bool = await offMain { () -> Bool in
            do {
                try store.write(list, accountID: id)
                return true
            } catch {
                return false
            }
        }
        guard saved else {
            throw FediverseError.generic
        }
        // isaCloud fediverse: the account was unlinked while the file was written: the list does not stay
        guard epoch(id) == currentEpoch else {
            await offMain { () -> Void in
                store.remove(accountID: id)
            }
            throw FediverseError.sessionExpired
        }
        mutate(id) { state in
            state.list = list
        }
        notify(id)
        scheduleSync(account)
        scheduleSearch(account, interval: FediverseSearchPolicy.shortSearchInterval)
        return FediverseListInfo(loadedAt: now, count: list.entries.count, truncated: list.truncated)
    }

    // MARK: inbox (confirmations and friends)

    /// reads the inbox, confirms who asked and is in the list, and updates the friends. One read at a time per account; a change during a read makes one more
    private func scheduleSync(_ account: xmpp) {
        guard FediverseService.isAvailable(account) else {
            return
        }
        let id = accountID(account)
        if state(id).syncRunning {
            mutate(id) { state in
                state.syncAgain = true
            }
            return
        }
        mutate(id) { state in
            state.syncRunning = true
        }
        Task { @MainActor in
            await self.runSyncRounds(account)
        }
    }

    private func runSyncRounds(_ account: xmpp) async {
        let id = accountID(account)
        var rounds = 0
        while true {
            await syncOnce(account)
            rounds += 1
            if state(id).syncAgain {
                if rounds >= FediverseService.maxSyncRounds {
                    // isaCloud fediverse: the rest waits a little, so the server is not asked again and again
                    mutate(id) { state in
                        state.syncAgain = false
                        state.syncRunning = false
                    }
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: FediverseService.syncAgainDelay)
                        self?.scheduleSync(account)
                    }
                    return
                }
                mutate(id) { state in
                    state.syncAgain = false
                }
                continue
            }
            mutate(id) { state in
                state.syncRunning = false
            }
            return
        }
    }

    private func syncOnce(_ account: xmpp) async {
        guard FediverseService.isAvailable(account) else {
            return
        }
        let id = accountID(account)
        let currentEpoch = epoch(id)
        let jid = jid(account)
        let store = self.store
        do {
            guard let link = try await fetchLink(account) else {
                DDLogInfo("isaCloud fediverse: [\(id)] sync: account not linked")
                await forgetLocalList(id, epoch: currentEpoch)
                if epoch(id) == currentEpoch {
                    mutate(id) { state in
                        state.friends = []
                    }
                    notify(id)
                }
                return
            }
            let address = link.address
            let list: FediverseLocalList? = await offMain { () -> FediverseLocalList? in
                store.read(accountID: id, jid: jid, address: address)
            }
            if list == nil, epoch(id) == currentEpoch {
                // isaCloud fediverse: a file of another address (or a broken one) is not used, and it goes away; not when the link changed meanwhile
                await offMain { () -> Void in
                    store.removeUnlessValid(accountID: id, jid: jid, address: address)
                }
            }
            guard epoch(id) == currentEpoch else {
                return
            }
            // isaCloud fediverse: a list that was loaded during this read stays
            if list != nil || state(id).list?.address != address {
                mutate(id) { state in
                    state.list = list
                }
            }
            let inbox = try await readInbox(account)
            var confirmed = false
            if let list = list {
                confirmed = try await confirmQuestions(account, inbox: inbox, list: list)
            }
            if confirmed {
                // isaCloud fediverse: whoever confirmed is also a mutual: search again soon, so both sides see each other
                scheduleSearch(account, interval: FediverseSearchPolicy.shortSearchInterval)
            }
            var friends: [FediverseFriend] = []
            for match in inbox.matches {
                guard let matchAddress = FediverseAddress.normalize(match.address), !match.jid.isEmpty else {
                    continue
                }
                friends.append(FediverseFriend(jid: match.jid, address: matchAddress, name: list?.name(of: matchAddress), partner: match.partner))
            }
            friends.sort { lhs, rhs in
                let left = (lhs.name ?? lhs.address).lowercased()
                let right = (rhs.name ?? rhs.address).lowercased()
                return left == right ? lhs.address < rhs.address : left < right
            }
            // isaCloud fediverse: the number of questions stays out of the log: it would tell that somebody who is not a mutual looks for this person
            DDLogInfo("isaCloud fediverse: [\(id)] sync: done (list on this device: \(list.map { String($0.entries.count) } ?? "none"), confirmed someone: \(confirmed ? "yes" : "no"), friends: \(friends.count))")
            if epoch(id) == currentEpoch {
                mutate(id) { state in
                    state.friends = friends
                }
                notify(id)
            }
        } catch {
            DDLogWarn("isaCloud fediverse: sync did not finish (\(FediverseService.describe(error)))")
        }
    }

    /// confirms the questions of the people who are in the list. Returns true when some group was accepted
    private func confirmQuestions(_ account: xmpp, inbox: FediverseInbox, list: FediverseLocalList) async throws -> Bool {
        let mine = Set(list.entries.map { $0.address })
        var seen = Set<String>()
        var toConfirm: [String] = []
        for question in inbox.questions {
            guard let address = FediverseAddress.normalize(question), mine.contains(address), seen.insert(address).inserted else {
                continue
            }
            toConfirm.append(address)
        }
        var confirmed = false
        for group in FediverseSearchPolicy.groups(toConfirm) {
            do {
                try await call(FediverseService.shortTimeout) { (finish: @escaping (Swift.Result<Void, FediverseError>) -> Void) in
                    account.isaCloudFediverseConfirm(group) { code in
                        finish(code == nil ? .success(()) : .failure(FediverseError(code: code)))
                    }
                }
                confirmed = true
            } catch {
                DDLogInfo("isaCloud fediverse: a group of confirmations was refused (\(FediverseService.describe(error)))")
            }
        }
        return confirmed
    }

    private func readInbox(_ account: xmpp) async throws -> FediverseInbox {
        return try await call(FediverseService.shortTimeout) { (finish: @escaping (Swift.Result<FediverseInbox, FediverseError>) -> Void) in
            account.isaCloudFediverseInbox { questions, matches, code in
                if let code = code {
                    finish(.failure(FediverseError(code: code)))
                    return
                }
                var pairs: [(jid: String, address: String, partner: String?)] = []
                for match in matches ?? [] {
                    if let jid = match["jid"] as? String, let address = match["address"] as? String {
                        pairs.append((jid: jid, address: address, partner: match["peer"] as? String))
                    }
                }
                finish(.success(FediverseInbox(questions: questions ?? [], matches: pairs)))
            }
        }
    }

    // MARK: search (directory and asks)

    /// compares the list with the directory and asks about the people who match. Silent: it never says how many matched
    private func scheduleSearch(_ account: xmpp, interval: TimeInterval) {
        let id = accountID(account)
        if state(id).searchRunning {
            mutate(id) { state in
                state.searchAgainInterval = min(state.searchAgainInterval ?? interval, interval)
            }
            return
        }
        mutate(id) { state in
            state.searchRunning = true
        }
        Task { @MainActor in
            await self.runSearch(account, interval: interval)
        }
    }

    private func runSearch(_ account: xmpp, interval: TimeInterval) async {
        let id = accountID(account)
        var current = interval
        while true {
            await searchOnce(account, interval: current)
            var next: TimeInterval?
            mutate(id) { state in
                next = state.searchAgainInterval
                state.searchAgainInterval = nil
                if next == nil {
                    state.searchRunning = false
                }
            }
            guard let following = next else {
                return
            }
            current = following
        }
    }

    private func searchOnce(_ account: xmpp, interval: TimeInterval) async {
        guard FediverseService.isAvailable(account) else {
            return
        }
        let id = accountID(account)
        let currentEpoch = epoch(id)
        let jid = jid(account)
        let store = self.store
        do {
            guard let link = try await fetchLink(account) else {
                return
            }
            let address = link.address
            let now = Date()
            if state(id).searchFromScratch, epoch(id) == currentEpoch {
                mutate(id) { state in
                    state.searchFromScratch = false
                }
                await offMain { () -> Void in
                    store.update(accountID: id, jid: jid, address: address) { found in
                        found.forgetSearches()
                    }
                }
            }
            guard let list = await offMain({ () -> FediverseLocalList? in
                store.read(accountID: id, jid: jid, address: address)
            }) else {
                DDLogInfo("isaCloud fediverse: [\(id)] search: no list on this device")
                return
            }
            guard FediverseSearchPolicy.searchAllowed(lastSearchAt: list.lastSearchAt, now: now, interval: interval) else {
                DDLogInfo("isaCloud fediverse: [\(id)] search: skipped, the last one was less than \(Int(interval)) s ago")
                return
            }
            let candidates = FediverseSearchPolicy.candidates(addresses: list.entries.map { $0.address }, askedAt: list.asked, now: now)
            // isaCloud fediverse: the number of people who matched the directory stays out of the log, as it stays out of the screen
            DDLogInfo("isaCloud fediverse: [\(id)] search: \(candidates.count) of \(list.entries.count) people to compare (the others were asked in the last 7 days)")
            guard !candidates.isEmpty else {
                return
            }
            let directory: (salt: String, hashes: Data) = try await call(FediverseService.shortTimeout) { (finish: @escaping (Swift.Result<(salt: String, hashes: Data), FediverseError>) -> Void) in
                account.isaCloudFediverseDirectory { salt, hashes, code in
                    if let code = code {
                        finish(.failure(FediverseError(code: code)))
                        return
                    }
                    guard let salt = salt, let hashes = hashes else {
                        finish(.failure(.generic))
                        return
                    }
                    finish(.success((salt: salt, hashes: hashes)))
                }
            }
            let matched: [String] = await offMain { () -> [String] in
                FediverseDirectory.matching(candidates: candidates, salt: directory.salt,
                                            blocks: FediverseDirectory.blocks(directory.hashes))
            }
            guard epoch(id) == currentEpoch else {
                return
            }
            // isaCloud fediverse: the search time is saved before the asks, as on Android
            let searchedAt = now
            let marked: Bool = await offMain { () -> Bool in
                store.update(accountID: id, jid: jid, address: address) { found in
                    found.lastSearchAt = searchedAt
                }
            }
            guard marked else {
                return
            }
            for group in FediverseSearchPolicy.groups(matched) {
                do {
                    try await call(FediverseService.shortTimeout) { (finish: @escaping (Swift.Result<Void, FediverseError>) -> Void) in
                        account.isaCloudFediverseAsk(group) { code in
                            finish(code == nil ? .success(()) : .failure(FediverseError(code: code)))
                        }
                    }
                } catch {
                    // isaCloud fediverse: a refused ask ends this search; the addresses of this group are not marked
                    DDLogInfo("isaCloud fediverse: an ask was refused (\(FediverseService.describe(error)))")
                    return
                }
                // isaCloud fediverse: marked as asked only after the answer, and the memory of more than 7 days goes away
                let askedAt = Date()
                let oldest = askedAt.addingTimeInterval(-FediverseSearchPolicy.askAgainAfter)
                await offMain { () -> Void in
                    store.update(accountID: id, jid: jid, address: address) { found in
                        for asked in group {
                            found.asked[asked] = askedAt
                        }
                        found.asked = found.asked.filter { $0.value >= oldest }
                    }
                }
            }
            DDLogInfo("isaCloud fediverse: [\(id)] search: done")
        } catch {
            DDLogWarn("isaCloud fediverse: search did not finish (\(FediverseService.describe(error)))")
        }
    }

    // MARK: account removal

    /// the account left the app: its list, its pending authorizations and its friends go away, and any load still running gives up
    private func forgetAccount(_ id: Int) {
        bumpEpoch(id)
        states[id] = nil
        linkedState[id] = nil
        let store = self.store
        Task.detached(priority: .utility) {
            store.remove(accountID: id)
        }
        notify(id)
    }

    /// deletes the local list when the link changed (the epoch is still the one the caller saw)
    private func forgetLocalList(_ id: Int, epoch expected: Int) async {
        guard epoch(id) == expected else {
            return
        }
        mutate(id) { state in
            state.list = nil
        }
        let store = self.store
        await offMain { () -> Void in
            store.remove(accountID: id)
        }
    }

    // MARK: calls of the protocol layer

    /// the link of the account as the protocol layer gives it (an empty dictionary when not linked)
    private func rawLink(_ account: xmpp) async throws -> [AnyHashable: Any] {
        return try await call(FediverseService.shortTimeout) { (finish: @escaping (Swift.Result<[AnyHashable: Any], FediverseError>) -> Void) in
            account.isaCloudFediverseLink { link, code in
                finish(code == nil ? .success(link ?? [:]) : .failure(FediverseError(code: code)))
            }
        }
    }

    /// runs one call of the protocol layer. Its answer comes on the main queue; the first answer or the time limit resumes it, and only once.
    /// A time limit is "no connection"
    private func call<T>(_ seconds: TimeInterval, _ start: (@escaping (Swift.Result<T, FediverseError>) -> Void) -> Void) async throws -> T {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            let gate = FediverseOnceGate()
            let finish: (Swift.Result<T, FediverseError>) -> Void = { result in
                guard gate.claim() else {
                    return
                }
                continuation.resume(with: result.mapError { $0 as Error })
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                finish(.failure(.noConnection))
            }
            start(finish)
        }
    }

    /// runs a function off the main queue (disk, hashes) and returns its value.
    /// The function must be @Sendable: without it, a closure written in this class belongs to the main actor and the app stops when it runs elsewhere
    private func offMain<T>(_ work: @escaping @Sendable () -> T) async -> T {
        return await Task.detached(priority: .utility) {
            work()
        }.value
    }

    private func checkAvailable(_ account: xmpp) throws {
        if IsaCloudSupervision.isSupervised(accountID: account.accountID) {
            throw FediverseError.supervised
        }
        guard account.supportsFediverse() else {
            throw FediverseError.generic
        }
    }

    private func isBound(_ account: xmpp) -> Bool {
        return account.accountState.rawValue >= xmppState.stateBound.rawValue
    }

    // MARK: per account state

    private func accountID(_ account: xmpp) -> Int {
        return account.accountID.intValue
    }

    private func jid(_ account: xmpp) -> String {
        return account.connectionProperties.identity.jid ?? ""
    }

    private func state(_ id: Int) -> FediverseAccountState {
        return states[id] ?? FediverseAccountState()
    }

    private func mutate(_ id: Int, _ body: (inout FediverseAccountState) -> Void) {
        var state = states[id] ?? FediverseAccountState()
        body(&state)
        states[id] = state
    }

    private func epoch(_ id: Int) -> Int {
        return epochs[id] ?? 0
    }

    private func bumpEpoch(_ id: Int) {
        epochs[id] = epoch(id) + 1
    }

    /// the pending authorization of the kind and key, when it is still valid for this epoch
    private func pendingFor(_ id: Int, kind: FediverseCallback.Kind, key: String) -> FediversePendingAuthorization? {
        guard let pending = state(id).pending, pending.kind == kind, pending.key == key,
              pending.epoch == epoch(id), pending.expiresAt > Date() else {
            return nil
        }
        return pending
    }

    private func notify(_ id: Int) {
        NotificationCenter.default.post(name: FediverseService.updated, object: NSNumber(value: id), userInfo: nil)
    }

    /// the kind of an error, for the log: only the name of the case, never a message of the system (it can carry a host or a URL)
    /// one step of the screen in the log: when it starts, how long it takes and the reason when it fails. No address, code or name
    private func traced<T>(_ step: String, _ account: xmpp, _ work: () async throws -> T) async throws -> T {
        let id = accountID(account)
        let startedAt = Date()
        DDLogInfo("isaCloud fediverse: [\(id)] \(step): started")
        do {
            let value = try await work()
            DDLogInfo("isaCloud fediverse: [\(id)] \(step): done after \(Int(Date().timeIntervalSince(startedAt) * 1000)) ms")
            return value
        } catch {
            DDLogWarn("isaCloud fediverse: [\(id)] \(step): failed after \(Int(Date().timeIntervalSince(startedAt) * 1000)) ms (\(FediverseService.describe(error)))")
            throw error
        }
    }

    /// what happened in the browser (closed by the person, or an error of the system)
    static func traceBrowser(_ account: xmpp, _ text: String) {
        DDLogInfo("isaCloud fediverse: [\(account.accountID.intValue)] browser: \(text)")
    }

    private static func describe(_ error: Error) -> String {
        if let fediverseError = error as? FediverseError {
            return "\(fediverseError)"
        }
        let other = error as NSError
        return "\(other.domain) \(other.code)"
    }
}

/// isaCloud fediverse: the launch of the main app calls it once (MonalAppDelegate.m)
@MainActor
@objc(FediverseLauncher)
final class FediverseLauncher: NSObject {
    @objc static func start() {
        FediverseService.shared.start()
    }

    /// isaCloud fediverse: for the menu of the accounts (Objective-C): the account is linked and the feature is available for it.
    /// Only a connected account can show the icon, because the availability is read from the connection
    @objc static func showsLinkIcon(accountID: NSNumber) -> Bool {
        let id = accountID.intValue
        guard FediverseService.shared.isLinked(accountID: id) else {
            return false
        }
        let connected = (MLXMPPManager.sharedInstance().connectedXMPP as? [xmpp]) ?? []
        guard let account = connected.first(where: { $0.accountID.intValue == id }) else {
            return false
        }
        return FediverseService.isAvailable(account)
    }

    /// isaCloud fediverse: for the menu of the accounts (Objective-C), asks the links of the accounts whose state is not known yet
    @objc static func refreshLinkStates() {
        FediverseService.shared.refreshLinkStates()
    }
}
