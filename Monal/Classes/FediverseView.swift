//
//  FediverseView.swift
//  isaCloud
//
//  isaCloud fediverse: the screen "Fediverso" (docs/contrato-fediverso.md, section 9): links the fediverse account and finds the friends who are here too.
//

import SwiftUI
import AuthenticationServices
import Combine

//isaCloud fediverse: a localized text with one value that comes from outside (an address, a name), never read as Markdown
fileprivate func isaCloudFediverseFormat(_ key: String, _ value: String) -> String {
    return String(format: NSLocalizedString(key, comment: "isaCloud fediverse"), value)
}

//isaCloud fediverse: a name or an address from another server as one line of text
fileprivate func isaCloudFediverseLine(_ raw: String) -> String {
    return raw.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
}

//isaCloud fediverse: the work of a screen. It is cancelled when the model goes away (the screen is left), never when the browser is shown
final class FediverseTaskBag {
    private var tasks: [Task<Void, Never>] = []

    func add(_ task: Task<Void, Never>) {
        tasks.append(task)
    }

    func cancelAll() {
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
    }

    deinit {
        cancelAll()
    }
}

//isaCloud fediverse: the state of the screen. Each account has its own work: an answer of an account that is no longer shown is ignored (epoch)
@MainActor
final class FediverseModel: ObservableObject {
    enum Phase: Equatable {
        case loading
        case failed(String)
        case unlinked
        case connecting
        case linked
    }

    //isaCloud fediverse: the row of a friend: already a contact, request sent, or add
    enum Relation {
        case contact
        case requested
        case add
    }

    private enum LoadOutcome {
        case noConnection
        case loaded(FediverseLink?)
        case failed(Error)
    }

    private enum LinkOutcome {
        case linked(FediverseLink)
        case stop
        case failed(Error)
    }

    private enum ListStep {
        case ready(FediverseAuthorization, URL)
        case stop
        case failed(Error)
    }

    @Published private(set) var account: xmpp?
    @Published private(set) var phase: Phase = .loading
    @Published private(set) var link: FediverseLink?
    @Published private(set) var listInfo: FediverseListInfo?
    @Published private(set) var friends: [FediverseFriend] = []
    @Published private(set) var contacts: [String: MLContact] = [:]
    @Published private(set) var requestedJids: Set<String> = []
    @Published private(set) var savingOption = false
    @Published private(set) var loadingList = false
    @Published private(set) var authorizing = false
    @Published var address = ""
    @Published var discoverableDraft = false
    @Published var showingSecondStep = false
    @Published var showingUnlinkConfirm = false
    @Published var alertText: String? = nil

    private var epoch = 0
    private var opened = false
    private var secondStepAccepted = false
    private let tasks = FediverseTaskBag()
    private var cancellables = Set<AnyCancellable>()

    init(account: xmpp?) {
        self.account = account
        NotificationCenter.default.publisher(for: FediverseService.updated)
            .receive(on: RunLoop.main)
            .sink { [weak self] notification in
                self?.serviceUpdated(notification.object)
            }
            .store(in: &cancellables)
        //isaCloud fediverse: the roster changed, so the rows of the friends are read again
        NotificationCenter.default.publisher(for: NSNotification.Name(kMonalContactRefresh))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.reloadContacts()
            }
            .store(in: &cancellables)
    }

    var canConnect: Bool {
        return phase == .unlinked && !authorizing && !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var canToggleDiscoverable: Bool {
        return phase == .linked && !savingOption
    }

    var canStartList: Bool {
        return phase == .linked && !loadingList && !authorizing && !showingSecondStep
    }

    //isaCloud fediverse: the option is on, but this device has no list, so nobody is confirmed by it
    var showsNoListNotice: Bool {
        return phase == .linked && (link?.discoverable ?? false) && listInfo == nil && !loadingList
    }

    //opens the screen the first time: later appearances (after the invitation) keep the state
    func openIfNeeded() {
        guard !opened else {
            return
        }
        opened = true
        load()
    }

    //isaCloud fediverse: another account: everything is read again, and the work of the previous account is dropped
    func select(_ newAccount: xmpp) {
        guard account?.accountID != newAccount.accountID else {
            return
        }
        account = newAccount
        address = ""
        discoverableDraft = false
        load()
    }

    //reads the link of the account, after the connection; also used by "Try again"
    func load() {
        tasks.cancelAll()
        epoch += 1
        let token = epoch
        resetLinkedState()
        guard let account = account else {
            phase = .failed(NSLocalizedString("Finding friends on the fediverse is not available for this account.", comment: "isaCloud fediverse"))
            return
        }
        phase = .loading
        tasks.add(Task { [weak self] in
            let outcome = await FediverseModel.loadOutcome(account)
            guard let self, !Task.isCancelled, self.epoch == token else {
                return
            }
            self.apply(outcome)
        })
    }

    func acceptSecondStep() {
        secondStepAccepted = true
    }

    //the alert of the second authorization is gone: true when "Continue" was the choice
    func takeSecondStepAccepted() -> Bool {
        let accepted = secondStepAccepted
        secondStepAccepted = false
        return accepted
    }

    //isaCloud fediverse: the first authorization (link), then the browser; the second one is asked by the alert (see FediverseView)
    func connect(authenticate: @escaping (URL) async throws -> URL) {
        guard canConnect, let account = account else {
            return
        }
        let typed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let discoverable = discoverableDraft
        let token = epoch
        authorizing = true
        phase = .connecting
        tasks.add(Task { [weak self] in
            let outcome = await FediverseModel.linkOutcome(account, address: typed, discoverable: discoverable, authenticate: authenticate)
            guard let self, self.epoch == token else {
                return
            }
            self.authorizing = false
            switch outcome {
            case .linked(let newLink):
                self.link = newLink
                self.phase = .linked
                self.reloadFromService()
                self.showingSecondStep = true
            case .stop:
                self.phase = .unlinked
            case .failed(let error):
                self.phase = .unlinked
                self.alertText = self.text(for: error)
            }
        })
    }

    //isaCloud fediverse: the second authorization (list), only after "Continue" or the button "Find friends" / "Update list"
    func startList(authenticate: @escaping (URL) async throws -> URL) {
        guard canStartList, let account = account else {
            return
        }
        let token = epoch
        authorizing = true
        tasks.add(Task { [weak self] in
            let step = await FediverseModel.listStep(account, authenticate: authenticate)
            guard let self, self.epoch == token else {
                return
            }
            self.authorizing = false
            switch step {
            case .stop:
                return
            case .failed(let error):
                self.alertText = self.listFailure(error)
            case .ready(let authorization, let callback):
                self.loadingList = true
                let result = await FediverseModel.attempt {
                    try await FediverseService.shared.finishList(account, authorization: authorization, callback: callback)
                }
                guard self.epoch == token else {
                    return
                }
                self.loadingList = false
                switch result {
                case .success:
                    self.reloadFromService()
                case .failure(let error):
                    self.alertText = self.listFailure(error)
                }
            }
        })
    }

    //the option changes only after the answer of the server; on error the switch goes back to the value it had
    func setDiscoverable(_ value: Bool) {
        guard canToggleDiscoverable, let account = account else {
            return
        }
        saveOption {
            try await FediverseService.shared.setDiscoverable(account, value)
        }
    }

    //the partner servers: one option for all of them, which also changes only after the answer
    func setPartnersAccepted(_ value: Bool) {
        guard canToggleDiscoverable, let account = account, let link = link, link.partners != nil else {
            return
        }
        saveOption {
            try await FediverseService.shared.setPartnersAccepted(account, discoverable: link.discoverable, accepted: value)
        }
    }

    private func saveOption(_ work: @escaping () async throws -> FediverseLink) {
        let token = epoch
        savingOption = true
        tasks.add(Task { [weak self] in
            let result = await FediverseModel.attempt(work)
            guard let self, self.epoch == token else {
                return
            }
            self.savingOption = false
            switch result {
            case .success(let updated):
                self.link = updated
            case .failure(let error):
                self.alertText = self.text(for: error)
            }
        })
    }

    func unlink() {
        guard phase == .linked, !savingOption, let account = account else {
            return
        }
        let token = epoch
        savingOption = true
        tasks.add(Task { [weak self] in
            let result = await FediverseModel.attempt {
                try await FediverseService.shared.unlink(account)
            }
            guard let self, self.epoch == token else {
                return
            }
            self.savingOption = false
            switch result {
            case .success:
                self.epoch += 1
                self.resetLinkedState()
                self.phase = .unlinked
            case .failure(let error):
                self.alertText = self.text(for: error)
            }
        })
    }

    //a row of a friend found: only "Add" changes the roster, and the row changes at once (no second tap)
    func relation(for friend: FediverseFriend) -> Relation {
        guard let contact = contacts[friend.jid] else {
            return requestedJids.contains(friend.jid) ? .requested : .add
        }
        if contact.isSubscribedTo {
            return .contact
        }
        if requestedJids.contains(friend.jid) || contact.hasOutgoingContactRequest {
            return .requested
        }
        return .add
    }

    func add(_ friend: FediverseFriend) {
        guard relation(for: friend) == .add, let contact = contacts[friend.jid] else {
            return
        }
        requestedJids.insert(friend.jid)
        contact.addToRoster()
    }

    private func apply(_ outcome: LoadOutcome) {
        guard let account = account else {
            return
        }
        switch outcome {
        case .noConnection:
            phase = .failed(FediverseError.noConnection.text)
        case .failed(let error):
            phase = .failed(text(for: error))
        case .loaded(let found):
            link = found
            if found != nil {
                phase = .linked
                reloadFromService()
                FediverseService.shared.refresh(account)
            } else {
                phase = .unlinked
            }
        }
    }

    private func serviceUpdated(_ object: Any?) {
        guard phase == .linked, let accountNumber = object as? NSNumber, accountNumber == account?.accountID else {
            return
        }
        reloadFromService()
    }

    private func reloadFromService() {
        guard let account = account else {
            return
        }
        listInfo = FediverseService.shared.listInfo(account)
        friends = FediverseService.shared.friends(account)
        reloadContacts()
    }

    private func reloadContacts() {
        guard let account = account else {
            contacts = [:]
            return
        }
        var map: [String: MLContact] = [:]
        for friend in friends {
            map[friend.jid] = MLContact.createContact(fromJid: friend.jid, andAccountID: account.accountID)
        }
        contacts = map
    }

    private func resetLinkedState() {
        link = nil
        listInfo = nil
        friends = []
        contacts = [:]
        requestedJids = []
        savingOption = false
        loadingList = false
        authorizing = false
        showingSecondStep = false
        secondStepAccepted = false
    }

    private func text(for error: Error) -> String {
        return (error as? FediverseError)?.text ?? FediverseError.generic.text
    }

    //a failed list: the specific texts of the contract, otherwise the text that says the account is connected; nil when the screen was left
    private func listFailure(_ error: Error) -> String? {
        if error is CancellationError {
            return nil
        }
        if let known = error as? FediverseError, known != .generic {
            return known.text
        }
        return NSLocalizedString("Your account is connected, but we could not read your list. Try again later.", comment: "isaCloud fediverse")
    }

    //the work runs without the model: the model is only touched again after the answer
    private static func loadOutcome(_ account: xmpp) async -> LoadOutcome {
        guard await FediverseService.shared.waitUntilConnected(account, timeout: 15) else {
            return .noConnection
        }
        do {
            return .loaded(try await FediverseService.shared.fetchLink(account))
        } catch {
            return .failed(error)
        }
    }

    private static func linkOutcome(_ account: xmpp, address: String, discoverable: Bool, authenticate: (URL) async throws -> URL) async -> LinkOutcome {
        do {
            let authorization = try await FediverseService.shared.startLink(account, address: address, discoverable: discoverable)
            FediverseService.traceBrowser(account, "opened")
            let callback = try await authenticate(authorization.url)
            FediverseService.traceBrowser(account, "came back")
            return .linked(try await FediverseService.shared.finishLink(account, authorization: authorization, callback: callback))
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            FediverseService.traceBrowser(account, "closed by the person")
            return .stop
        } catch FediverseError.ignoredCallback {
            return .stop
        } catch {
            return .failed(error)
        }
    }

    private static func listStep(_ account: xmpp, authenticate: (URL) async throws -> URL) async -> ListStep {
        do {
            let authorization = try await FediverseService.shared.startList(account)
            FediverseService.traceBrowser(account, "opened")
            let callback = try await authenticate(authorization.url)
            FediverseService.traceBrowser(account, "came back")
            return .ready(authorization, callback)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            FediverseService.traceBrowser(account, "closed by the person")
            return .stop
        } catch FediverseError.ignoredCallback {
            return .stop
        } catch {
            return .failed(error)
        }
    }

    private static func attempt<T>(_ work: () async throws -> T) async -> Swift.Result<T, Error> {
        do {
            return .success(try await work())
        } catch {
            return .failure(error)
        }
    }
}

//isaCloud fediverse: the screen, with the states of the contract (section 9). It is opened from the settings of an account, or from the contacts.
struct FediverseView: View {
    @StateObject private var model: FediverseModel
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var accounts: [xmpp]
    @State private var selectedAccount: Int = 0
    @State private var showingInvitation = false
    @State private var showingPartners = false

    //from the settings of one account (no picker)
    init(account: xmpp) {
        self._accounts = State(wrappedValue: [account])
        self._model = StateObject(wrappedValue: FediverseModel(account: account))
    }

    //from the contacts: the accounts whose server has the feature; with more than one, a picker chooses
    init() {
        let available = FediverseService.availableAccounts()
        self._accounts = State(wrappedValue: available)
        self._model = StateObject(wrappedValue: FediverseModel(account: available.first))
    }

    //isaCloud fediverse: the browser of the system, without a web view of our own and without the private mode, so the login of the person is reused
    private func authorize(_ url: URL) async throws -> URL {
        return try await webAuthenticationSession.authenticate(using: url, callbackURLScheme: FediverseService.callbackScheme)
    }

    private var discoverableBinding: Binding<Bool> {
        return Binding(
            get: { model.link?.discoverable ?? false },
            set: { model.setDiscoverable($0) })
    }

    private var discoverableSummary: String {
        return isaCloudFediverseFormat("People you follow who also follow you back can see your address %@ and send you a contact request.", model.account?.connectionProperties.identity.jid ?? "")
    }

    private var partnersBinding: Binding<Bool> {
        return Binding(
            get: { model.link?.partners?.accepted ?? false },
            set: { model.setPartnersAccepted($0) })
    }

    private var partnersSummary: String {
        return isaCloudFediverseFormat("Find friends who have accounts on other XMPP servers. If the option above is on, they can find you too.\n\nFor this, your fediverse address and %@ are sent to the server of the people you find there.", model.account?.connectionProperties.identity.jid ?? "")
    }

    var body: some View {
        List {
            if accounts.count > 1 {
                Section {
                    Picker("Use account", selection: $selectedAccount) {
                        ForEach(accounts.indices, id: \.self) { index in
                            Text(verbatim: accounts[index].connectionProperties.identity.jid).tag(index)
                        }
                    }
                }
            }
            content
        }
        .navigationTitle(Text("Fediverse"))
        .navigationBarTitleDisplayMode(.inline)
        //isaCloud: on iOS 27 the title above disappeared when the screen was opened a second time, so it is also placed in the bar by hand (as in CirclesView)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Fediverse").font(.headline)
            }
        }
        .onAppear {
            model.openIfNeeded()
        }
        .onChange(of: selectedAccount) { _, index in
            if accounts.indices.contains(index) {
                model.select(accounts[index])
            }
        }
        //isaCloud fediverse: the second authorization starts only after the alert is gone (see the alert below)
        .onChange(of: model.showingSecondStep) { _, shown in
            if !shown && model.takeSecondStepAccepted() {
                model.startList(authenticate: authorize)
            }
        }
        .alert(Text("Fediverse"), isPresented: $model.showingSecondStep) {
            Button("Continue") {
                model.acceptSecondStep()
            }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("One more step! Your instance will ask for one more authorization, this time so the app can read who you follow. It may ask you to log in again, and that is normal. That list does not go through our server.")
        }
        .alert(Text("Unlink"), isPresented: $model.showingUnlinkConfirm) {
            Button("Unlink", role: .destructive) {
                model.unlink()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: isaCloudFediverseFormat("Unlink %@? Your mutuals will no longer find you here. Your contacts stay as they are.", "@" + (model.link?.address ?? "")))
        }
        .alert(Text("Fediverse"), isPresented: Binding(
            get: { model.alertText != nil },
            set: { if !$0 { model.alertText = nil } })) {
            Button("OK", role: .cancel) {
                model.alertText = nil
            }
        } message: {
            Text(verbatim: model.alertText ?? "")
        }
        .sheet(isPresented: $showingPartners) {
            FediversePartnersSheet(domains: model.link?.partners?.domains ?? [])
        }
        .sheet(isPresented: $showingInvitation) {
            NavigationStack {
                InvitationMenu()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") {
                                showingInvitation = false
                            }
                        }
                    }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            Section {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            }
        case .failed(let text):
            Section {
                Text(verbatim: text)
                Button {
                    model.load()
                } label: {
                    Text("Try again")
                }
            }
        case .unlinked, .connecting:
            unlinkedSections
        case .linked:
            linkedSections
        }
    }

    //the state without a link: the explanation, the address, the option off, the privacy text and "Connect"
    @ViewBuilder
    private var unlinkedSections: some View {
        let connecting = model.phase == .connecting
        Section {
            Text("Connect your Mastodon or other fediverse account to see who you follow, and who follows you back, that is also here.")
        }
        Section {
            //isaCloud fediverse: verbatim, because Text turns an address into a blue link
            TextField(text: $model.address, prompt: Text(verbatim: NSLocalizedString("@username@instance.com", comment: "isaCloud fediverse: example in the address field"))) {
                Text("Your fediverse address")
            }
            .labelsHidden()
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .disabled(connecting)
            .accessibilityLabel(Text("Your fediverse address"))
            Toggle(isOn: $model.discoverableDraft) {
                Text("Allow my fediverse mutuals to find me")
            }
            .disabled(connecting)
            Text(verbatim: discoverableSummary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } header: {
            Text("Your fediverse address")
        }
        Section {
            Text("The list of who you follow stays only on this device. Our server keeps your fediverse address and, for up to 30 days, the confirmation requests between you and the people you find. We do not post anything to your profile.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button {
                model.connect(authenticate: authorize)
            } label: {
                HStack {
                    Spacer()
                    if connecting {
                        ProgressView()
                        Text("Connecting…")
                    } else {
                        Text("Connect")
                    }
                    Spacer()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(Color("isaCloudPink"))
            .disabled(!model.canConnect)
        }
    }

    //the state with a link: the account, the option, the list and the friends found, and "Unlink" at the end
    @ViewBuilder
    private var linkedSections: some View {
        Section {
            if let link = model.link {
                Text(verbatim: isaCloudFediverseFormat("Connected as %@", "@" + link.address))
                    .font(.body)
                Toggle(isOn: discoverableBinding) {
                    Text("Allow my fediverse mutuals to find me")
                }
                .disabled(!model.canToggleDiscoverable)
                Text(verbatim: discoverableSummary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                //isaCloud fediverse: only when the server has partners
                if link.partners != nil {
                    Toggle(isOn: partnersBinding) {
                        Text("Also use partner servers")
                    }
                    .disabled(!model.canToggleDiscoverable)
                    Text(verbatim: partnersSummary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button {
                        showingPartners = true
                    } label: {
                        Text("See partner servers")
                    }
                }
                if model.showsNoListNotice {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No list")
                            .font(.headline)
                        Text("Load your list on this device to find friends and be found.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        Section {
            listStatus
            Button {
                model.startList(authenticate: authorize)
            } label: {
                HStack(spacing: 8) {
                    if model.listInfo == nil {
                        Text("Find friends")
                    } else {
                        Text("Update list")
                    }
                    if model.authorizing {
                        ProgressView()
                    }
                }
            }
            .disabled(!model.canStartList)
        }
        Section {
            if model.friends.isEmpty {
                Text("No one confirmed yet. Your mutuals appear here as their apps connect, and that can take a while. Want to invite someone?")
                    .foregroundStyle(.secondary)
                Button {
                    showingInvitation = true
                } label: {
                    Text("Invite someone")
                }
            } else {
                ForEach(model.friends) { friend in
                    FediverseFriendRow(
                        friend: friend,
                        relation: model.relation(for: friend),
                        onAdd: {
                            model.add(friend)
                        })
                }
            }
        } header: {
            Text("Friends found")
        }
        Section {
            Button(role: .destructive) {
                model.showingUnlinkConfirm = true
            } label: {
                Text("Unlink")
            }
            .disabled(model.savingOption)
        }
    }

    //the state of the list: reading it now, the date of the last reading, and the note when the list was cut
    @ViewBuilder
    private var listStatus: some View {
        if model.loadingList {
            HStack(spacing: 8) {
                ProgressView()
                Text("Reading your list…")
            }
        } else if let info = model.listInfo {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: isaCloudFediverseFormat("List read on %@. Update it when you follow or unfollow someone.", info.loadedAt.formatted(date: .abbreviated, time: .shortened)))
                if info.truncated {
                    Text(verbatim: String(format: NSLocalizedString("You follow a lot of people! We read the first %ld accounts.", comment: "isaCloud fediverse"), info.count))
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }
}

//isaCloud fediverse: the partner servers, in alphabetical order, out of the way of the main screen
private struct FediversePartnersSheet: View {
    let domains: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(domains, id: \.self) { domain in
                        Label {
                            Text(verbatim: isaCloudFediverseLine(domain))
                                .textSelection(.enabled)
                        } icon: {
                            Image(systemName: "globe")
                                .foregroundStyle(Color("isaCloudPink"))
                        }
                    }
                } header: {
                    Text("XMPP servers where you can also find friends.")
                        .textCase(nil)
                } footer: {
                    Text("This list may change.")
                }
            }
            .navigationTitle(Text("Partner servers"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

//isaCloud fediverse: one friend found. The name and the address come from other servers: they are shown as plain text, one line each.
private struct FediverseFriendRow: View {
    let friend: FediverseFriend
    let relation: FediverseModel.Relation
    let onAdd: () -> Void

    private var friendName: String {
        let name = isaCloudFediverseLine(friend.name ?? "")
        return name.isEmpty ? isaCloudFediverseLine(friend.address) : name
    }

    var body: some View {
        HStack(spacing: 12) {
            //isaCloud: no avatar, as on Android: for somebody who is not a contact yet it was only the letter of the JID, often not the one of the name
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: friendName)
                    .font(.body)
                    .lineLimit(1)
                Text(verbatim: "@" + isaCloudFediverseLine(friend.address))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(verbatim: isaCloudFediverseLine(friend.jid))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                //isaCloud fediverse: the server of the person is who says that it is this person, so the row tells which one it was
                if let partner = friend.partner {
                    Text(verbatim: isaCloudFediverseFormat("Confirmed by %@", isaCloudFediverseLine(partner)))
                        .font(.caption)
                        //isaCloud: the blue of Android, to stand out from the addresses, and with room for the whole domain
                        .foregroundStyle(Color("isaCloudPartner"))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch relation {
        case .contact:
            Text("Already your contact")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .requested:
            Text("Request sent")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .add:
            Button {
                onAdd()
            } label: {
                Text("Add")
                    .fontWeight(.medium)
                    .foregroundStyle(Color("isaCloudPink"))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            //isaCloud: only text, as on Android; borderless keeps the tap on the button and not on the whole row
            .buttonStyle(.borderless)
        }
    }
}
