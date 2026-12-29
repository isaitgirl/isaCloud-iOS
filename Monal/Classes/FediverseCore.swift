//
//  FediverseCore.swift
//  Monal
//
//  isaCloud fediverse: the parts of "amigos do fediverso" that do not touch XMPP (docs/contrato-fediverso.md, docs/implementacao-fediverso-ios.md,
//  section 6.5): types, address, codes, PKCE, the return from the browser, the search policy, the local list and the client of the instance.
//  Only Foundation, CryptoKit and Security, so the same file compiles into the unit tests (no monalxmpp, no DDLog here).
//

import Foundation
import CryptoKit
import Security

// MARK: - Types of the service

/// isaCloud fediverse: the partner servers of ours, and whether the person accepted to use them (one choice for all of them)
struct FediversePartners: Equatable {
    let accepted: Bool
    /// in alphabetical order, without repeats
    let domains: [String]

    /// nil when there is no partner: there is nothing to accept, and the screen shows no option
    init?(dictionary: [AnyHashable: Any]?) {
        guard let dictionary = dictionary else {
            return nil
        }
        let domains = Set((dictionary["domains"] as? [String] ?? []).map { $0.lowercased() }.filter { !$0.isEmpty }).sorted()
        guard !domains.isEmpty else {
            return nil
        }
        self.accepted = (dictionary["accepted"] as? NSNumber)?.boolValue ?? false
        self.domains = domains
    }
}

/// isaCloud fediverse: the link of an account, as the server keeps it (contract, section 3)
struct FediverseLink: Equatable {
    let address: String
    let api: String
    let discoverable: Bool
    let linked: Date?
    /// nil when the server has no partners
    let partners: FediversePartners?

    /// nil when the answer is not a valid link (the server's dictionary is not trusted: the api is validated as a host)
    init?(dictionary: [AnyHashable: Any]) {
        guard let rawAddress = dictionary["address"] as? String,
              let address = FediverseAddress.normalize(rawAddress),
              let rawApi = dictionary["api"] as? String,
              let api = FediverseAddress.validHost(rawApi) else {
            return nil
        }
        self.address = address
        self.api = api
        self.discoverable = (dictionary["discoverable"] as? NSNumber)?.boolValue ?? false
        self.linked = dictionary["linked"] as? Date
        self.partners = FediversePartners(dictionary: dictionary["peers"] as? [AnyHashable: Any])
    }

    init(address: String, api: String, discoverable: Bool, linked: Date?, partners: FediversePartners? = nil) {
        self.address = address
        self.api = api
        self.discoverable = discoverable
        self.linked = linked
        self.partners = partners
    }
}

/// isaCloud fediverse: a confirmed friend (a match of the inbox), with the name of the local list when there is one
struct FediverseFriend: Identifiable, Equatable {
    let jid: String
    let address: String
    let name: String?
    /// the partner server that confirmed this friend; nil when the person is on our own server
    let partner: String?
    var id: String { jid }
}

/// isaCloud fediverse: what the screen shows about the local list (never the number of matches)
struct FediverseListInfo: Equatable {
    let loadedAt: Date
    let count: Int
    let truncated: Bool
}

/// isaCloud fediverse: an authorization in progress. The url is the only thing the screen opens; the rest is for the service
struct FediverseAuthorization {
    let url: URL
    /// the session (link) or the state (list) the callback must bring back
    let kind: FediverseCallback.Kind
    let key: String
    let expiresAt: Date
}

/// isaCloud fediverse: the errors of the contract (section 8). The text is for the user; the code comes from the protocol layer (xmpp.m)
enum FediverseError: Error, Equatable {
    case invalidAddress
    case unknownAddress
    case instanceUnreachable
    case unsupportedInstance
    case identityMismatch
    case sessionExpired
    case notLinked
    case rateLimit
    case supervised
    case accessDenied
    case noConnection
    case ignoredCallback
    case generic

    /// the element name of the contract (or "no-connection" and "generic"); anything else is generic
    init(code: String?) {
        switch code {
        case "invalid-address": self = .invalidAddress
        case "unknown-address": self = .unknownAddress
        case "instance-unreachable": self = .instanceUnreachable
        case "unsupported-instance": self = .unsupportedInstance
        case "identity-mismatch": self = .identityMismatch
        case "session-expired": self = .sessionExpired
        case "not-linked": self = .notLinked
        case "rate-limit": self = .rateLimit
        case "supervised": self = .supervised
        case "access-denied": self = .accessDenied
        case "no-connection": self = .noConnection
        default: self = .generic
        }
    }

    /// isaCloud fediverse: the English text of the app (the translations are in Localizable.strings). ignoredCallback is never shown
    var text: String {
        switch self {
        case .invalidAddress:
            return NSLocalizedString("Check the address. It looks like this: @username@instance.com", comment: "isaCloud fediverse: the address has the wrong format")
        case .unknownAddress:
            return NSLocalizedString("We could not find this address on the fediverse.", comment: "isaCloud fediverse: the instance does not know the account")
        case .instanceUnreachable:
            return NSLocalizedString("We could not reach this instance. Try again later.", comment: "isaCloud fediverse: the instance is down, slow or refused")
        case .unsupportedInstance:
            return NSLocalizedString("This instance is not compatible with finding friends yet.", comment: "isaCloud fediverse: the instance has no suitable API")
        case .identityMismatch:
            return NSLocalizedString("You signed in with another fediverse account. Sign in with the account you typed and try again.", comment: "isaCloud fediverse: authorized with another account")
        case .sessionExpired:
            return NSLocalizedString("The connection took too long. Try again.", comment: "isaCloud fediverse: the session of the authorization expired or is not ours")
        case .notLinked:
            return NSLocalizedString("Connect your fediverse account first.", comment: "isaCloud fediverse: there is no link yet")
        case .rateLimit:
            return NSLocalizedString("Too many attempts in a row. Try again in an hour.", comment: "isaCloud fediverse: the server limit of attempts")
        case .supervised:
            return NSLocalizedString("This account is supervised and cannot do that.", comment: "isaCloud fediverse: supervised account")
        case .accessDenied:
            return NSLocalizedString("You did not authorize access. Nothing was changed.", comment: "isaCloud fediverse: the person refused the authorization")
        case .noConnection:
            return NSLocalizedString("No connection. Try again in a moment.", comment: "isaCloud fediverse: the account is not connected")
        case .ignoredCallback, .generic:
            return NSLocalizedString("Something went wrong. Try again in a moment.", comment: "isaCloud fediverse: any other error")
        }
    }
}

// MARK: - Address

/// isaCloud fediverse: the address in the form of the contract (sections 2 and 7.1): usuario@dominio, in lowercase, the domain in ASCII, no leading @
enum FediverseAddress {

    private static let localPattern = "^[a-z0-9._+\\-]{1,64}$"
    private static let domainPattern = "^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$"
    private static let maxDomainLength = 253
    /// characters that must not reach the URL parser when the domain is converted
    private static let forbiddenInDomain = Set("/?#@:[]\\%<>\"' ")

    /// the normalized address, or nil when the text has no valid format. Accepts a leading @ and spaces at the ends
    static func normalize(_ raw: String?) -> String? {
        guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return nil
        }
        if value.hasPrefix("@") {
            value.removeFirst()
        }
        value = value.lowercased()
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            return nil
        }
        let local = String(parts[0])
        guard local.range(of: localPattern, options: .regularExpression) != nil else {
            return nil
        }
        guard let domain = asciiDomain(String(parts[1])), isHostname(domain) else {
            return nil
        }
        return local + "@" + domain
    }

    /// the domain (after the @) of a normalized address, or nil
    static func domain(of normalized: String) -> String? {
        guard let at = normalized.firstIndex(of: "@") else {
            return nil
        }
        return String(normalized[normalized.index(after: at)...])
    }

    /// the local part (before the @) of a normalized address, or nil
    static func localPart(of normalized: String) -> String? {
        guard let at = normalized.firstIndex(of: "@"), at != normalized.startIndex else {
            return nil
        }
        return String(normalized[..<at])
    }

    /// the api host the server sent: a plain lowercase ASCII hostname, no port, user, path or IP literal. nil otherwise
    static func validHost(_ api: String) -> String? {
        guard !api.isEmpty, api == api.lowercased(), api.unicodeScalars.allSatisfy({ $0.isASCII }),
              isHostname(api) else {
            return nil
        }
        return api
    }

    /// a hostname of at least two labels, in ASCII, with a letter in the last label (so an IPv4 address is not one)
    private static func isHostname(_ host: String) -> Bool {
        guard host.utf8.count <= maxDomainLength, host.range(of: domainPattern, options: .regularExpression) != nil,
              let lastLabel = host.split(separator: ".").last else {
            return false
        }
        return lastLabel.contains(where: { $0.isLetter })
    }

    /// the domain in ASCII (punycode), in lowercase; URL does the conversion on iOS 17 (checked by the tests)
    private static func asciiDomain(_ text: String) -> String? {
        guard !text.isEmpty, !text.contains(where: { forbiddenInDomain.contains($0) || $0.isWhitespace }) else {
            return nil
        }
        guard let host = URL(string: "https://\(text)")?.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        return host
    }
}

// MARK: - Codes, PKCE and state

/// isaCloud fediverse: the comparison on the device (contract, section 5.2): SHA-256(salt + "\0" + address), with the salt as text
enum FediverseDirectory {

    static let blockLength = 32

    /// the 32 bytes of the code of a normalized address
    static func code(salt: String, address: String) -> Data {
        var input = Data(salt.utf8)
        input.append(0)
        input.append(contentsOf: address.utf8)
        return Data(SHA256.hash(data: input))
    }

    /// the code as base64 (standard, with =), the way the directory sends it
    static func codeText(salt: String, address: String) -> String {
        return code(salt: salt, address: address).base64EncodedString()
    }

    /// the blocks of the directory, one by one (the length is already checked by the protocol layer)
    static func blocks(_ bytes: Data) -> Set<Data> {
        var result = Set<Data>()
        var start = bytes.startIndex
        while start + blockLength <= bytes.endIndex {
            result.insert(bytes.subdata(in: start..<(start + blockLength)))
            start += blockLength
        }
        return result
    }

    /// the candidates whose code is one of the blocks, in the same order
    static func matching(candidates: [String], salt: String, blocks: Set<Data>) -> [String] {
        return candidates.filter { blocks.contains(code(salt: salt, address: $0)) }
    }
}

/// isaCloud fediverse: PKCE (S256, RFC 7636) and the random state of the authorization
enum FediversePKCE {

    /// 32 random bytes in base64url without padding (43 characters)
    static func randomToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            // isaCloud fediverse: a failed system call still gives secure random bytes, from the Swift generator
            bytes = (0..<32).map { _ in UInt8.random(in: 0...255) }
        }
        return base64URL(Data(bytes))
    }

    static func makeVerifier() -> String {
        return randomToken()
    }

    static func makeState() -> String {
        return randomToken()
    }

    /// the S256 challenge of a verifier: base64url of its SHA-256
    static func challenge(for verifier: String) -> String {
        return base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func base64URL(_ data: Data) -> String {
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - Return from the browser

/// isaCloud fediverse: the return of the browser (contract, sections 4.2 and 5.1). The text comes from anywhere, so everything is checked here
struct FediverseCallback: Equatable {

    enum Kind: Equatable {
        case link
        case list
    }

    let kind: Kind
    let key: String
    let code: String?
    let error: String?

    private static let scheme = "isacloud-fediverse://"
    private static let maxLength = 4096
    private static let maxParams = 8
    private static let maxNameLength = 64
    private static let maxValueLength = 512
    private static let maxTokenLength = 256

    /// nil for anything that is not one of our returns. Never throws: the input is not trusted
    static func parse(_ text: String) -> FediverseCallback? {
        guard text.utf8.count <= maxLength, text.lowercased().hasPrefix(scheme) else {
            return nil
        }
        let rest = String(text.dropFirst(scheme.count))
        guard !rest.contains("#") else {
            return nil
        }
        let question = rest.firstIndex(of: "?")
        let authority = question.map { String(rest[..<$0]) } ?? rest
        let query = question.map { String(rest[rest.index(after: $0)...]) } ?? ""
        // isaCloud fediverse: some instances put "/" before the "?", so one trailing slash is accepted
        let host = authority.hasSuffix("/") ? String(authority.dropLast()) : authority
        let kind: Kind
        let keyParam: String
        switch host {
        case "done":
            kind = .link
            keyParam = "session"
        case "list":
            kind = .list
            keyParam = "state"
        default:
            return nil
        }
        guard let params = parseQuery(query), let key = params[keyParam], isToken(key) else {
            return nil
        }
        let code = params["code"]
        let error = params["error"]
        if code != nil && error != nil {
            return nil
        }
        if let code = code {
            return isToken(code) ? FediverseCallback(kind: kind, key: key, code: code, error: nil) : nil
        }
        if let error = error {
            if error == "access_denied" || error == "failed" {
                return FediverseCallback(kind: kind, key: key, code: nil, error: error)
            }
            // isaCloud fediverse: on the list return any OAuth error of the instance is "failed" (the state already vouches for the answer)
            if kind == .list && isToken(error) {
                return FediverseCallback(kind: kind, key: key, code: nil, error: "failed")
            }
            return nil
        }
        return nil
    }

    /// name=value pairs; a repeated name, a pair without "=", or bad percent-encoding gives nil
    private static func parseQuery(_ query: String) -> [String: String]? {
        var params: [String: String] = [:]
        if query.isEmpty {
            return params
        }
        for part in query.split(separator: "&", omittingEmptySubsequences: false) {
            guard let equals = part.firstIndex(of: "="), equals != part.startIndex else {
                return nil
            }
            let rawName = String(part[..<equals])
            let rawValue = String(part[part.index(after: equals)...])
            guard let name = percentDecode(rawName), let value = percentDecode(rawValue) else {
                return nil
            }
            guard name.count <= maxNameLength, value.count <= maxValueLength else {
                return nil
            }
            guard params[name] == nil, params.count < maxParams else {
                return nil
            }
            params[name] = value
        }
        return params
    }

    /// %XX decoding; "+" stays as it is; a bad escape or a byte outside the visible ASCII is nil
    private static func percentDecode(_ text: String) -> String? {
        var out: [UInt8] = []
        let bytes = Array(text.utf8)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == UInt8(ascii: "%") {
                guard index + 2 < bytes.count,
                      let high = hexValue(bytes[index + 1]),
                      let low = hexValue(bytes[index + 2]) else {
                    return nil
                }
                out.append(high * 16 + low)
                index += 3
            } else if byte > 0x20 && byte < 0x7F {
                out.append(byte)
                index += 1
            } else {
                return nil
            }
        }
        return String(bytes: out, encoding: .utf8)
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return byte - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): return byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): return byte - UInt8(ascii: "A") + 10
        default: return nil
        }
    }

    private static func isToken(_ value: String?) -> Bool {
        guard let value = value, !value.isEmpty, value.utf8.count <= maxTokenLength else {
            return false
        }
        return value.utf8.allSatisfy { byte in
            (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A) || (byte >= 0x30 && byte <= 0x39)
                || byte == UInt8(ascii: "_") || byte == UInt8(ascii: "-") || byte == UInt8(ascii: ".") || byte == UInt8(ascii: "~")
        }
    }
}

// MARK: - Search policy

/// isaCloud fediverse: when to search and whom to ask (contract, section 5.3): 10 minutes per account (1 minute after a change), 7 days per address, groups of 100
enum FediverseSearchPolicy {

    static let minSearchInterval: TimeInterval = 10 * 60
    /// the person has just updated the list, or has confirmed someone
    static let shortSearchInterval: TimeInterval = 60
    static let askAgainAfter: TimeInterval = 7 * 24 * 60 * 60
    static let groupSize = 100

    /// true when there was no search yet, or the interval has passed. A clock that went back counts as "allowed"
    static func searchAllowed(lastSearchAt: Date?, now: Date, interval: TimeInterval) -> Bool {
        guard let last = lastSearchAt, now >= last else {
            return true
        }
        return now.timeIntervalSince(last) >= interval
    }

    /// the addresses that can be asked now: no repeats, in the order of the list, without those asked in the last 7 days
    static func candidates(addresses: [String], askedAt: [String: Date], now: Date) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for address in addresses where seen.insert(address).inserted {
            if let asked = askedAt[address], now >= asked, now.timeIntervalSince(asked) < askAgainAfter {
                continue
            }
            result.append(address)
        }
        return result
    }

    /// the addresses cut in groups of at most `groupSize`
    static func groups(_ addresses: [String]) -> [[String]] {
        var result: [[String]] = []
        var start = 0
        while start < addresses.count {
            let end = min(start + groupSize, addresses.count)
            result.append(Array(addresses[start..<end]))
            start = end
        }
        return result
    }
}

// MARK: - Form values

/// isaCloud fediverse: application/x-www-form-urlencoded with strict percent-encoding ("+" and "&" are escaped)
enum FediverseForm {

    private static let unreserved: Set<UInt8> = {
        var set = Set<UInt8>()
        for byte in UInt8(ascii: "A")...UInt8(ascii: "Z") { set.insert(byte) }
        for byte in UInt8(ascii: "a")...UInt8(ascii: "z") { set.insert(byte) }
        for byte in UInt8(ascii: "0")...UInt8(ascii: "9") { set.insert(byte) }
        for byte in "-._~".utf8 { set.insert(byte) }
        return set
    }()

    private static let hexDigits = Array("0123456789ABCDEF".utf8)

    static func encode(_ value: String) -> String {
        var out: [UInt8] = []
        for byte in value.utf8 {
            if unreserved.contains(byte) {
                out.append(byte)
            } else {
                out.append(UInt8(ascii: "%"))
                out.append(hexDigits[Int(byte >> 4)])
                out.append(hexDigits[Int(byte & 0x0F)])
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    static func encode(_ pairs: [(String, String)]) -> String {
        return pairs.map { encode($0.0) + "=" + encode($0.1) }.joined(separator: "&")
    }
}

// MARK: - Local list

/// isaCloud fediverse: one account of the local list: the address and the display name (only on this device)
struct FediverseLocalEntry: Codable, Equatable {
    let address: String
    let name: String?
}

/// isaCloud fediverse: the list of who the person follows, read from the instance. It lives only on this device, outside the backup.
/// `asked` keeps when each address was asked (the search memory). The file only counts when the jid and the linked address match.
struct FediverseLocalList: Codable, Equatable {
    var jid: String
    var address: String
    var entries: [FediverseLocalEntry]
    var loadedAt: Date
    var truncated: Bool
    var lastSearchAt: Date?
    var asked: [String: Date]

    /// the display name of an address of the list, or nil
    func name(of address: String) -> String? {
        return entries.first(where: { $0.address == address })?.name
    }

    /// forgets who was asked and when, so the next search asks everybody again
    mutating func forgetSearches() {
        lastSearchAt = nil
        asked = [:]
    }
}

/// isaCloud fediverse: the files of the local lists, one per account in Application Support (the app area, not the App Group).
/// Written atomically, protected until the first unlock, excluded from the backup. The directory is injectable for the tests.
final class FediverseLocalStore {

    let directory: URL

    /// one lock for the files of this store: a read-modify-write of the search memory never overlaps a write of the list
    private let lock = NSLock()

    init(directory: URL) {
        self.directory = directory
    }

    /// Application Support/isaCloudFediverse
    static func defaultDirectory() throws -> URL {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return support.appendingPathComponent("isaCloudFediverse", isDirectory: true)
    }

    private func fileURL(accountID: Int) -> URL {
        return directory.appendingPathComponent("account-\(accountID).json", isDirectory: false)
    }

    /// the list of the account, only when its jid and its linked address are the ones given; anything else is nil
    func read(accountID: Int, jid: String, address: String) -> FediverseLocalList? {
        lock.lock()
        defer { lock.unlock() }
        return readLocked(accountID: accountID, jid: jid, address: address)
    }

    /// writes the list in one step (the old file stays until the new one is complete)
    func write(_ list: FediverseLocalList, accountID: Int) throws {
        lock.lock()
        defer { lock.unlock() }
        try writeLocked(list, accountID: accountID)
    }

    /// changes the list of the account in place, under the lock. Returns false when there is no valid list for the jid and the address
    @discardableResult
    func update(accountID: Int, jid: String, address: String, _ body: (inout FediverseLocalList) -> Void) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard var list = readLocked(accountID: accountID, jid: jid, address: address) else {
            return false
        }
        body(&list)
        do {
            try writeLocked(list, accountID: accountID)
            return true
        } catch {
            return false
        }
    }

    func remove(accountID: Int) {
        lock.lock()
        defer { lock.unlock() }
        try? FileManager.default.removeItem(at: fileURL(accountID: accountID))
    }

    /// removes the file only when it is not the list of this jid and address. Checked under the lock, so a list written meanwhile stays
    func removeUnlessValid(accountID: Int, jid: String, address: String) {
        lock.lock()
        defer { lock.unlock() }
        if readLocked(accountID: accountID, jid: jid, address: address) == nil {
            try? FileManager.default.removeItem(at: fileURL(accountID: accountID))
        }
    }

    /// the account ids that have a file here
    func accountIDsOnDisk() -> [Int] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.compactMap { name -> Int? in
            guard name.hasPrefix("account-"), name.hasSuffix(".json") else {
                return nil
            }
            return Int(name.dropFirst("account-".count).dropLast(".json".count))
        }
    }

    private func readLocked(accountID: Int, jid: String, address: String) -> FediverseLocalList? {
        guard let data = try? Data(contentsOf: fileURL(accountID: accountID)),
              let list = try? JSONDecoder().decode(FediverseLocalList.self, from: data),
              list.jid == jid, list.address == address else {
            return nil
        }
        return list
    }

    private func writeLocked(_ list: FediverseLocalList, accountID: Int) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        var directoryURL = directory
        try directoryURL.setResourceValues(excluded)
        let data = try JSONEncoder().encode(list)
        let url = fileURL(accountID: accountID)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var fileURLValue = url
        try fileURLValue.setResourceValues(excluded)
    }
}

// MARK: - Client of the instance

/// isaCloud fediverse: the client of the instance for the second authorization (contract, section 5.1). It talks to the api host
/// of the link, only over https. The list, the token and the secrets stay here and on the device.
/// No cookies, no cache, no redirects; 10 seconds per request (the whole request); 2 MB per response, counted while it arrives.
final class FediverseInstanceClient {

    static let redirectURI = "isacloud-fediverse://list"
    static let scope = "read:accounts"
    static let maxResponseBytes = 2 * 1024 * 1024
    static let maxAccounts = 5000
    static let maxPages = 126
    static let pageLimit = 80
    static let requestTimeout: TimeInterval = 10
    static let userAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        return "isaCloud-iOS/\(version) (+https://isacloud.com.br)"
    }()

    /// the app registration of one list load: kept in memory and in the pending authorization only
    struct AppRegistration: Equatable {
        let clientID: String
        let clientSecret: String
    }

    struct FollowingEntry: Equatable {
        let address: String
        let name: String?
    }

    struct FollowingResult: Equatable {
        let entries: [FollowingEntry]
        let truncated: Bool
    }

    private struct Reply {
        let status: Int
        let body: Data
        let link: String?

        var isSuccessful: Bool {
            return status >= 200 && status < 300
        }
    }

    /// the session of the client: ephemeral, no cookies, no cache, and the 10 seconds for the whole request
    static func makeConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = requestTimeout
        return configuration
    }

    /// diagnostics of the requests to the instance; the service sends it to the log of the app. Never a user name, an address, a code or a token
    static var trace: (@Sendable (String) -> Void)?

    private let session: URLSession
    private let redirectBlocker = FediverseNoRedirectDelegate()

    /// the tests pass a configuration with their own URLProtocol; the privacy settings are applied to it too
    init(configuration: URLSessionConfiguration = FediverseInstanceClient.makeConfiguration()) {
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = FediverseInstanceClient.requestTimeout
        configuration.timeoutIntervalForResource = FediverseInstanceClient.requestTimeout
        session = URLSession(configuration: configuration)
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    /// registers the app in the instance (a new registration on every load)
    func registerApp(api: String) async throws -> AppRegistration {
        let host = try checkedHost(api)
        let reply = try await send(url(host: host, path: "/api/v1/apps"), method: "POST", form: [
            ("client_name", "isaCloud"),
            ("redirect_uris", FediverseInstanceClient.redirectURI),
            ("scopes", FediverseInstanceClient.scope)
        ], token: nil)
        guard reply.isSuccessful else {
            // isaCloud fediverse: the instance answered, but does not offer this API
            throw unsupportedOrUnreachable(reply.status)
        }
        let json = try object(reply.body)
        return AppRegistration(clientID: try string(json, "client_id"), clientSecret: try string(json, "client_secret"))
    }

    /// PKCE only when the instance announces S256; any failure, redirect or odd answer means "no PKCE" (contract, section 5.1)
    func supportsPKCE(api: String) async -> Bool {
        guard let host = try? checkedHost(api),
              let reply = try? await send(url(host: host, path: "/.well-known/oauth-authorization-server"), method: "GET", form: nil, token: nil),
              reply.status == 200,
              let json = try? object(reply.body),
              let methods = json["code_challenge_methods_supported"] as? [Any] else {
            return false
        }
        return methods.contains { ($0 as? String) == "S256" }
    }

    /// the address of /oauth/authorize, ready for the browser
    static func authorizeURL(api: String, app: AppRegistration, state: String, challenge: String?) throws -> URL {
        let host = try FediverseInstanceClient.checkedHostStatic(api)
        var pairs: [(String, String)] = [
            ("client_id", app.clientID),
            ("redirect_uri", redirectURI),
            ("response_type", "code"),
            ("scope", scope),
            ("state", state)
        ]
        if let challenge = challenge {
            pairs.append(("code_challenge", challenge))
            pairs.append(("code_challenge_method", "S256"))
        }
        guard let url = URL(string: "https://\(host)/oauth/authorize?\(FediverseForm.encode(pairs))") else {
            throw FediverseError.instanceUnreachable
        }
        return url
    }

    /// exchanges the code for a token, checks the identity, reads the whole list and revokes the token.
    /// The revocation runs on success, on failure and on cancellation: it is not cancelled with this task.
    func loadFollowing(api: String, address: String, app: AppRegistration, verifier: String?, code: String) async throws -> FollowingResult {
        let host = try checkedHost(api)
        let token = try await exchangeCode(host: host, app: app, verifier: verifier, code: code)
        let outcome: Swift.Result<FollowingResult, Error>
        do {
            let accountID = try await verifyIdentity(host: host, token: token, address: address)
            outcome = .success(try await loadAll(host: host, address: address, accountID: accountID, token: token))
        } catch {
            outcome = .failure(error)
        }
        await revokeDetached(host: host, app: app, token: token)
        return try outcome.get()
    }

    // MARK: steps

    private func exchangeCode(host: String, app: AppRegistration, verifier: String?, code: String) async throws -> String {
        var form: [(String, String)] = [
            ("grant_type", "authorization_code"),
            ("code", code),
            ("client_id", app.clientID),
            ("client_secret", app.clientSecret),
            ("redirect_uri", FediverseInstanceClient.redirectURI)
        ]
        if let verifier = verifier {
            form.append(("code_verifier", verifier))
        }
        let reply = try await send(url(host: host, path: "/oauth/token"), method: "POST", form: form, token: nil)
        guard reply.isSuccessful else {
            throw FediverseError.sessionExpired
        }
        return try string(try object(reply.body), "access_token")
    }

    /// the account of the token must be the one of the address; returns its id in the instance
    private func verifyIdentity(host: String, token: String, address: String) async throws -> String {
        let reply = try await send(url(host: host, path: "/api/v1/accounts/verify_credentials"), method: "GET", form: nil, token: token)
        guard reply.isSuccessful else {
            throw FediverseError.instanceUnreachable
        }
        let json = try object(reply.body)
        let username = try string(json, "username")
        guard let local = FediverseAddress.localPart(of: address),
              local.caseInsensitiveCompare(username) == .orderedSame else {
            throw FediverseError.identityMismatch
        }
        let id = try string(json, "id")
        guard isAccountID(id) else {
            throw FediverseError.instanceUnreachable
        }
        return id
    }

    private func loadAll(host: String, address: String, accountID: String, token: String) async throws -> FollowingResult {
        let path = "/api/v1/accounts/\(accountID)/following"
        let domain = FediverseAddress.domain(of: address) ?? ""
        var entries: [FollowingEntry] = []
        var positions = Set<String>()
        var seenURLs = Set<String>()
        var next: URL? = url(host: host, path: path, query: [("limit", String(FediverseInstanceClient.pageLimit))])
        var truncated = false
        var pages = 0
        var seen = 0
        while let current = next {
            seenURLs.insert(current.absoluteString)
            pages += 1
            let reply = try await send(current, method: "GET", form: nil, token: token)
            // isaCloud fediverse: 403, 404 and 410 on the following list mean the instance has no suitable API
            guard reply.isSuccessful else {
                throw unsupportedOrUnreachable(reply.status)
            }
            guard let items = try JSONSerialization.jsonObject(with: reply.body) as? [Any] else {
                throw FediverseError.instanceUnreachable
            }
            for item in items {
                seen += 1
                guard let candidate = entry(of: item, domain: domain), positions.insert(candidate.address).inserted else {
                    continue
                }
                entries.append(candidate)
            }
            guard let following = nextPage(host: host, path: path, linkHeader: reply.link) else {
                break
            }
            if seen >= FediverseInstanceClient.maxAccounts || pages >= FediverseInstanceClient.maxPages {
                truncated = true
                break
            }
            if seenURLs.contains(following.absoluteString) {
                truncated = true
                break
            }
            next = following
        }
        return FollowingResult(entries: entries, truncated: truncated)
    }

    /// one account of the list; nil for an item out of the format (it is skipped)
    private func entry(of item: Any, domain: String) -> FollowingEntry? {
        guard let dictionary = item as? [String: Any], let acct = dictionary["acct"] as? String else {
            return nil
        }
        let withDomain = acct.contains("@") ? acct : acct + "@" + domain
        guard let address = FediverseAddress.normalize(withDomain) else {
            return nil
        }
        var name: String?
        if let text = dictionary["display_name"] as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                name = String(trimmed.prefix(200))
            }
        }
        return FollowingEntry(address: address, name: name)
    }

    /// the next page of the Link header, only over https on the same host and the same path; anything else ends the paging
    private func nextPage(host: String, path: String, linkHeader: String?) -> URL? {
        guard let target = nextLink(linkHeader),
              let components = URLComponents(string: target),
              components.scheme?.lowercased() == "https",
              components.host?.lowercased() == host,
              components.port == nil,
              components.user == nil,
              components.password == nil,
              components.percentEncodedPath == path else {
            return nil
        }
        return components.url
    }

    /// the target of rel="next" in a Link header, or nil
    private func nextLink(_ header: String?) -> String? {
        guard let header = header else {
            return nil
        }
        for part in header.split(separator: ",") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("<"), let close = trimmed.firstIndex(of: ">") else {
                continue
            }
            let target = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
            let params = trimmed[trimmed.index(after: close)...].split(separator: ";")
            for param in params {
                let pieces = param.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if pieces.count == 2, pieces[0].lowercased() == "rel",
                   pieces[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")).lowercased() == "next" {
                    return target
                }
            }
        }
        return nil
    }

    /// revokes the token in a task of its own: a cancelled load does not leave the token alive
    private func revokeDetached(host: String, app: AppRegistration, token: String) async {
        await Task.detached { [self] in
            // isaCloud fediverse: a failed revocation changes nothing for the person; the result of the load is already decided
            _ = try? await self.send(self.url(host: host, path: "/oauth/revoke"), method: "POST", form: [
                ("client_id", app.clientID),
                ("client_secret", app.clientSecret),
                ("token", token)
            ], token: nil)
        }.value
    }

    // MARK: HTTP

    private func send(_ url: URL, method: String, form: [(String, String)]?, token: String?) async throws -> Reply {
        var request = URLRequest(url: url, timeoutInterval: FediverseInstanceClient.requestTimeout)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(FediverseInstanceClient.userAgent, forHTTPHeaderField: "User-Agent")
        if let token = token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let form = form {
            request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(FediverseForm.encode(form).utf8)
        }
        let startedAt = Date()
        let step = "\(method) \(url.host ?? "?") \(FediverseInstanceClient.traceStep(url.path))"
        func took() -> Int {
            return Int(Date().timeIntervalSince(startedAt) * 1000)
        }
        do {
            let (bytes, response) = try await session.bytes(for: request, delegate: redirectBlocker)
            guard let http = response as? HTTPURLResponse else {
                throw FediverseError.instanceUnreachable
            }
            FediverseInstanceClient.trace?("\(step): HTTP \(http.statusCode) after \(took()) ms\(FediverseInstanceClient.traceHints(http))")
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
                // isaCloud fediverse: the limit applies while it arrives, not after the whole download
                if body.count > FediverseInstanceClient.maxResponseBytes {
                    throw FediverseError.instanceUnreachable
                }
            }
            return Reply(status: http.statusCode, body: body, link: http.value(forHTTPHeaderField: "Link"))
        } catch let error as FediverseError {
            FediverseInstanceClient.trace?("\(step): unusable answer after \(took()) ms")
            throw error
        } catch {
            if Task.isCancelled {
                throw CancellationError()
            }
            // only the domain and the number of the error: its text can carry the URL
            let failure = error as NSError
            FediverseInstanceClient.trace?("\(step): no answer after \(took()) ms (\(failure.domain) \(failure.code))")
            // isaCloud fediverse: the system message can carry the host or the URL, so it is not kept
            throw FediverseError.instanceUnreachable
        }
    }

    // MARK: diagnostics

    /// the path without the id of the account
    static func traceStep(_ path: String) -> String {
        return path.hasSuffix("/following") ? "/api/v1/accounts/…/following" : path
    }

    /// what tells a block or a challenge page of the instance (firewall, CDN, rate limit) from an answer of the API
    static func traceHints(_ http: HTTPURLResponse) -> String {
        guard http.statusCode < 200 || http.statusCode >= 300 || http.mimeType != "application/json" else {
            return ""
        }
        var hints = " [type=\(traceClean(http.mimeType))"
        for name in ["Server", "cf-mitigated", "Retry-After"] {
            if let value = http.value(forHTTPHeaderField: name) {
                hints += ", \(name.lowercased())=\(traceClean(value))"
            }
        }
        return hints + "]"
    }

    /// a header comes from outside: short, and only simple characters
    private static func traceClean(_ value: String?) -> String {
        let allowed = (value ?? "none").unicodeScalars.filter { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || " ./-_:,".unicodeScalars.contains($0)) }
        return String(String.UnicodeScalarView(allowed.prefix(40)))
    }

    // MARK: helpers

    private func checkedHost(_ api: String) throws -> String {
        return try FediverseInstanceClient.checkedHostStatic(api)
    }

    private static func checkedHostStatic(_ api: String) throws -> String {
        guard let host = FediverseAddress.validHost(api) else {
            throw FediverseError.instanceUnreachable
        }
        return host
    }

    private func url(host: String, path: String, query: [(String, String)] = []) -> URL {
        var text = "https://\(host)\(path)"
        if !query.isEmpty {
            text += "?" + FediverseForm.encode(query)
        }
        // the host and the path are checked before; this cannot fail for them
        return URL(string: text) ?? URL(fileURLWithPath: "/")
    }

    private func unsupportedOrUnreachable(_ status: Int) -> FediverseError {
        return status == 403 || status == 404 || status == 410 ? .unsupportedInstance : .instanceUnreachable
    }

    private func object(_ data: Data) throws -> [String: Any] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw FediverseError.instanceUnreachable
        }
        return json
    }

    /// only a non-empty string counts; a number or an object where a token should be is an invalid answer
    private func string(_ json: [String: Any], _ name: String) throws -> String {
        guard let value = json[name] as? String, !value.isEmpty else {
            throw FediverseError.instanceUnreachable
        }
        return value
    }

    private func isAccountID(_ id: String) -> Bool {
        guard !id.isEmpty, id.utf8.count <= 64 else {
            return false
        }
        return id.utf8.allSatisfy { byte in
            (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A) || (byte >= 0x30 && byte <= 0x39)
                || byte == UInt8(ascii: "_") || byte == UInt8(ascii: "-")
        }
    }
}

/// isaCloud fediverse: refuses every redirect, so the token never goes to another host. The 3xx answer then fails as "unreachable"
private final class FediverseNoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
