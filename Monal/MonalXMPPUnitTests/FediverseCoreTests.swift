//
//  FediverseCoreTests.swift
//  MonalXMPPUnitTests
//
//  isaCloud fediverse: the rules of the friends of the fediverse that do not touch XMPP (docs/contrato-fediverso.md): the address, the codes
//  of the directory, PKCE, the return of the browser, the search policy, the local file and the client of the instance (with a fake server).
//

import Testing
import Foundation

/// answers the requests of the client by path; the handler is set by each test, so the suites that use it are serialized
final class FediverseTestProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (status: Int, headers: [String: String], body: Data))?
    static var requests: [URLRequest] = []

    static func reset(_ handler: @escaping (URLRequest) -> (status: Int, headers: [String: String], body: Data)) {
        self.handler = handler
        requests = []
    }

    static func bodyText(_ request: URLRequest) -> String {
        if let data = request.httpBody {
            return String(decoding: data, as: UTF8.self)
        }
        guard let stream = request.httpBodyStream else {
            return ""
        }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 {
                break
            }
            data.append(buffer, count: read)
        }
        return String(decoding: data, as: UTF8.self)
    }

    override class func canInit(with request: URLRequest) -> Bool {
        return true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        return request
    }

    override func startLoading() {
        FediverseTestProtocol.requests.append(request)
        guard let handler = FediverseTestProtocol.handler, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let answer = handler(request)
        let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !answer.body.isEmpty {
            client?.urlProtocol(self, didLoad: answer.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private func jsonData(_ text: String) -> Data {
    return Data(text.utf8)
}

struct FediverseAddressTests {

    @Test("the address is normalized: no @, lowercase, spaces out, domain in ASCII")
    func normalizes() {
        #expect(FediverseAddress.normalize("@Bia@Bolha.US ") == "bia@bolha.us")
        #expect(FediverseAddress.normalize("x@bücher.de") == "x@xn--bcher-kva.de")
        #expect(FediverseAddress.normalize("bia@bolha.us") == "bia@bolha.us")
    }

    @Test("an address out of the format is refused")
    func refusesBadFormat() {
        #expect(FediverseAddress.normalize("bücher@bolha.us") == nil)
        #expect(FediverseAddress.normalize("a@b") == nil)
        #expect(FediverseAddress.normalize("a@1.2.3.4") == nil)
        #expect(FediverseAddress.normalize("a b@c.com") == nil)
        #expect(FediverseAddress.normalize("a@c.com/x") == nil)
        #expect(FediverseAddress.normalize("a@c.com:443") == nil)
        #expect(FediverseAddress.normalize("a@@c.com") == nil)
        #expect(FediverseAddress.normalize("") == nil)
        #expect(FediverseAddress.normalize(nil) == nil)
    }

    @Test("the api host of the server is a plain hostname")
    func validHost() {
        #expect(FediverseAddress.validHost("mastodon.social") == "mastodon.social")
        #expect(FediverseAddress.validHost("1.2.3.4") == nil)
        #expect(FediverseAddress.validHost("Mastodon.social") == nil)
        #expect(FediverseAddress.validHost("a.com:443") == nil)
        #expect(FediverseAddress.validHost("a.com/x") == nil)
        #expect(FediverseAddress.validHost("user@a.com") == nil)
        #expect(FediverseAddress.validHost("localhost") == nil)
    }
}

struct FediverseCodeTests {

    @Test("the vector of the contract gives the same code")
    func contractVector() {
        #expect(FediverseDirectory.codeText(salt: "c2FsLWRlLXRlc3Rl", address: "bia@bolha.us") == "VzmE5mJ3hbV8iWXlAJ8EFA3b0BqW17suW6EkZ5Yt7X0=")
    }

    @Test("the directory is compared with the codes of the list only")
    func matching() {
        let code = FediverseDirectory.code(salt: "c2FsLWRlLXRlc3Rl", address: "bia@bolha.us")
        let blocks = FediverseDirectory.blocks(code + Data(repeating: 7, count: 32))
        #expect(blocks.count == 2)
        #expect(FediverseDirectory.matching(candidates: ["x@y.com", "bia@bolha.us"], salt: "c2FsLWRlLXRlc3Rl", blocks: blocks) == ["bia@bolha.us"])
    }

    @Test("PKCE uses the vector of RFC 7636 and a random state every time")
    func pkce() {
        #expect(FediversePKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        #expect(FediversePKCE.makeVerifier().count == 43)
        #expect(FediversePKCE.makeState() != FediversePKCE.makeState())
    }

    @Test("the form values escape + and & and keep the unreserved characters")
    func formEncoding() {
        #expect(FediverseForm.encode("a+b&c=d e") == "a%2Bb%26c%3Dd%20e")
        #expect(FediverseForm.encode("azAZ09-._~") == "azAZ09-._~")
    }
}

struct FediverseCallbackTests {

    @Test("the return of the link is read, with or without the slash before the ?")
    func linkReturn() {
        let expected = FediverseCallback(kind: .link, key: "Zk3", code: "9fQ", error: nil)
        #expect(FediverseCallback.parse("isacloud-fediverse://done?session=Zk3&code=9fQ") == expected)
        #expect(FediverseCallback.parse("isacloud-fediverse://done/?session=Zk3&code=9fQ") == expected)
    }

    @Test("access denied and failed are read; any other error on the link is refused")
    func errors() {
        #expect(FediverseCallback.parse("isacloud-fediverse://done?session=Zk3&error=access_denied")?.error == "access_denied")
        #expect(FediverseCallback.parse("isacloud-fediverse://done?session=Zk3&error=failed")?.error == "failed")
        #expect(FediverseCallback.parse("isacloud-fediverse://done?session=Zk3&error=server_error") == nil)
    }

    @Test("on the list, any OAuth error of the instance becomes failed")
    func listErrors() {
        #expect(FediverseCallback.parse("isacloud-fediverse://list?state=S1&error=server_error")?.error == "failed")
        #expect(FediverseCallback.parse("isacloud-fediverse://list?state=S1&code=C1")?.kind == .list)
    }

    @Test("a wrong host, a repeated parameter, a bad escape or both code and error are refused")
    func refusals() {
        #expect(FediverseCallback.parse("isacloud-fediverse://other?session=Zk3&code=9fQ") == nil)
        #expect(FediverseCallback.parse("isacloud-fediverse://done?session=Zk3&session=Zk4&code=9fQ") == nil)
        #expect(FediverseCallback.parse("isacloud-fediverse://done?session=Zk%ZZ&code=9fQ") == nil)
        #expect(FediverseCallback.parse("isacloud-fediverse://done?session=Zk3&code=9fQ&error=failed") == nil)
        #expect(FediverseCallback.parse("isacloud-fediverse://done?session=Zk3#frag&code=9fQ") == nil)
        #expect(FediverseCallback.parse("isacloud-fediverse://done?session=Zk3") == nil)
        #expect(FediverseCallback.parse("isacloud-fediverse://done?session=Zk3&code=9f+Q") == nil)
    }

    @Test("the percent-encoded key is decoded")
    func decoding() {
        #expect(FediverseCallback.parse("isacloud-fediverse://done?session=Zk%33&code=9fQ")?.key == "Zk3")
    }
}

struct FediversePolicyTests {

    private let now = Date(timeIntervalSince1970: 2_000_000)

    @Test("a search waits 10 minutes; the first one and a clock that went back are allowed")
    func interval() {
        #expect(FediverseSearchPolicy.searchAllowed(lastSearchAt: nil, now: now, interval: 600))
        #expect(!FediverseSearchPolicy.searchAllowed(lastSearchAt: now.addingTimeInterval(-599), now: now, interval: 600))
        #expect(FediverseSearchPolicy.searchAllowed(lastSearchAt: now.addingTimeInterval(-600), now: now, interval: 600))
        #expect(FediverseSearchPolicy.searchAllowed(lastSearchAt: now.addingTimeInterval(100), now: now, interval: 600))
    }

    @Test("who was asked in the last 7 days is not asked again; no repeats, in the order of the list")
    func candidates() {
        let asked: [String: Date] = ["a@x.com": now.addingTimeInterval(-3 * 86400), "b@x.com": now.addingTimeInterval(-8 * 86400)]
        #expect(FediverseSearchPolicy.candidates(addresses: ["a@x.com", "b@x.com", "c@x.com", "c@x.com"], askedAt: asked, now: now) == ["b@x.com", "c@x.com"])
    }

    @Test("the asks go in groups of 100")
    func groups() {
        #expect(FediverseSearchPolicy.groups((0..<250).map { "u\($0)@x.com" }).map { $0.count } == [100, 100, 50])
        #expect(FediverseSearchPolicy.groups([]).isEmpty)
    }
}

struct FediverseErrorTests {

    @Test("the protocol codes give the errors; an unknown code is generic")
    func codes() {
        #expect(FediverseError(code: "identity-mismatch") == .identityMismatch)
        #expect(FediverseError(code: "no-connection") == .noConnection)
        #expect(FediverseError(code: "something-new") == .generic)
        #expect(FediverseError(code: nil) == .generic)
    }

    @Test("the texts are the ones of the contract")
    func texts() {
        #expect(FediverseError.noConnection.text == "No connection. Try again in a moment.")
        #expect(FediverseError.generic.text == "Something went wrong. Try again in a moment.")
        #expect(FediverseError.accessDenied.text == "You did not authorize access. Nothing was changed.")
    }

    @Test("a link from the protocol layer is checked; an empty one is not a link")
    func link() {
        let good = FediverseLink(dictionary: ["address": "Bia@Bolha.us", "api": "bolha.us", "discoverable": NSNumber(value: true)])
        #expect(good?.address == "bia@bolha.us")
        #expect(good?.discoverable == true)
        #expect(FediverseLink(dictionary: ["address": "bia@bolha.us", "api": "1.2.3.4"]) == nil)
        #expect(FediverseLink(dictionary: [:]) == nil)
    }

    @Test("the partner servers come with the link; without partners there is no option")
    func partners() {
        func link(_ peers: Any?) -> FediverseLink? {
            var dictionary: [AnyHashable: Any] = ["address": "bia@bolha.us", "api": "bolha.us"]
            dictionary["peers"] = peers
            return FediverseLink(dictionary: dictionary)
        }
        let on = link(["accepted": NSNumber(value: true), "domains": ["c.example", "", "B.example", "c.example"]] as [AnyHashable: Any])
        #expect(on?.partners?.accepted == true)
        #expect(on?.partners?.domains == ["b.example", "c.example"])
        let off = link(["domains": ["b.example"]] as [AnyHashable: Any])
        #expect(off?.partners?.accepted == false)
        #expect(link(nil) != nil)
        #expect(link(nil)?.partners == nil)
        #expect(link(["accepted": NSNumber(value: true), "domains": [String]()] as [AnyHashable: Any])?.partners == nil)
    }
}

struct FediverseLocalStoreTests {

    private let now = Date(timeIntervalSince1970: 2_000_000)

    private func makeStore() -> (FediverseLocalStore, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("fediverse-tests-\(UUID().uuidString)", isDirectory: true)
        return (FediverseLocalStore(directory: directory), directory)
    }

    private func sampleList() -> FediverseLocalList {
        return FediverseLocalList(jid: "ana@isacloud.im", address: "ana@mastodon.social",
                                  entries: [FediverseLocalEntry(address: "bia@bolha.us", name: "Bia")],
                                  loadedAt: now, truncated: false, lastSearchAt: now, asked: ["bia@bolha.us": now])
    }

    @Test("a list is written and read back, and it is excluded from the backup")
    func roundTrip() throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try store.write(sampleList(), accountID: 7)
        #expect(store.read(accountID: 7, jid: "ana@isacloud.im", address: "ana@mastodon.social") == sampleList())
        #expect(store.accountIDsOnDisk() == [7])
        let file = directory.appendingPathComponent("account-7.json")
        #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test("a file of another jid or another address is not valid")
    func mismatch() throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try store.write(sampleList(), accountID: 7)
        #expect(store.read(accountID: 7, jid: "outra@isacloud.im", address: "ana@mastodon.social") == nil)
        #expect(store.read(accountID: 7, jid: "ana@isacloud.im", address: "outra@mastodon.social") == nil)
    }

    @Test("an update changes only a valid file; a removed one is gone")
    func update() throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try store.write(sampleList(), accountID: 9)
        let changed = store.update(accountID: 9, jid: "ana@isacloud.im", address: "ana@mastodon.social") { list in
            list.asked["x@y.org"] = now
        }
        #expect(changed)
        #expect(store.read(accountID: 9, jid: "ana@isacloud.im", address: "ana@mastodon.social")?.asked["x@y.org"] == now)
        #expect(!store.update(accountID: 9, jid: "outra@isacloud.im", address: "ana@mastodon.social") { _ in })
        // turning the partner servers on forgets who was asked, but keeps the list
        #expect(store.update(accountID: 9, jid: "ana@isacloud.im", address: "ana@mastodon.social") { $0.forgetSearches() })
        let forgotten = store.read(accountID: 9, jid: "ana@isacloud.im", address: "ana@mastodon.social")
        #expect(forgotten?.asked.isEmpty == true)
        #expect(forgotten?.lastSearchAt == nil)
        #expect(forgotten?.entries == sampleList().entries)
        store.remove(accountID: 9)
        #expect(!store.update(accountID: 9, jid: "ana@isacloud.im", address: "ana@mastodon.social") { _ in })
    }
}

@Suite(.serialized)
struct FediverseClientTests {

    private let app = FediverseInstanceClient.AppRegistration(clientID: "cid", clientSecret: "csec")

    private func makeClient() -> FediverseInstanceClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FediverseTestProtocol.self]
        return FediverseInstanceClient(configuration: configuration)
    }

    /// the answers of a normal account with two pages of the following list
    private func happyPath(linkHeader: String = #"<https://api.mastodon.social/api/v1/accounts/109/following?max_id=2&limit=80>; rel="next""#) {
        FediverseTestProtocol.reset { request in
            switch request.url?.path ?? "" {
            case "/oauth/token":
                let body = FediverseTestProtocol.bodyText(request)
                #expect(body.contains("code_verifier=VER"))
                #expect(body.contains("client_secret=csec"))
                return (200, [:], jsonData(#"{"access_token":"TOK"}"#))
            case "/api/v1/accounts/verify_credentials":
                #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer TOK")
                #expect(request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("isaCloud-iOS/") == true)
                return (200, [:], jsonData(#"{"id":"109","username":"Ana"}"#))
            case "/api/v1/accounts/109/following":
                if (request.url?.query ?? "").contains("max_id=2") {
                    return (200, [:], jsonData(#"[{"acct":"zed@x.org"}]"#))
                }
                return (200, ["Link": linkHeader], jsonData(#"[{"acct":"bia@bolha.us","display_name":"  Bia  "},{"acct":"caio","display_name":""},{"acct":"ana@mastodon.social"}]"#))
            case "/oauth/revoke":
                return (200, [:], jsonData("{}"))
            default:
                return (404, [:], Data())
            }
        }
    }

    @Test("the whole load: pages followed, names trimmed, the token revoked")
    func fullLoad() async throws {
        happyPath()
        let result = try await makeClient().loadFollowing(api: "api.mastodon.social", address: "ana@mastodon.social", app: app, verifier: "VER", code: "CODE")
        #expect(result.entries.map { $0.address } == ["bia@bolha.us", "caio@mastodon.social", "ana@mastodon.social", "zed@x.org"])
        #expect(result.entries.first?.name == "Bia")
        #expect(result.entries[1].name == nil)
        #expect(result.truncated == false)
        #expect(FediverseTestProtocol.requests.contains { $0.url?.path == "/oauth/revoke" })
    }

    @Test("a redirect is not followed, the token is revoked anyway, and the request never reaches the other host")
    func redirectRefused() async {
        FediverseTestProtocol.reset { request in
            switch request.url?.path ?? "" {
            case "/oauth/token": return (200, [:], jsonData(#"{"access_token":"TOK"}"#))
            case "/api/v1/accounts/verify_credentials": return (200, [:], jsonData(#"{"id":"109","username":"ana"}"#))
            case "/api/v1/accounts/109/following": return (302, ["Location": "https://evil.example/x"], Data())
            default: return (200, [:], Data())
            }
        }
        do {
            _ = try await makeClient().loadFollowing(api: "api.mastodon.social", address: "ana@mastodon.social", app: app, verifier: nil, code: "C")
            Issue.record("a redirect must fail the load")
        } catch {
            #expect((error as? FediverseError) == .instanceUnreachable)
        }
        #expect(!FediverseTestProtocol.requests.contains { $0.url?.host == "evil.example" })
        #expect(FediverseTestProtocol.requests.contains { $0.url?.path == "/oauth/revoke" })
    }

    @Test("a Link to another host is ignored; the username is compared without case")
    func foreignLink() async throws {
        happyPath(linkHeader: #"<https://other.example/api/v1/accounts/109/following?max_id=2>; rel="next""#)
        let result = try await makeClient().loadFollowing(api: "api.mastodon.social", address: "ana@mastodon.social", app: app, verifier: "VER", code: "CODE")
        // the first page has 3 accounts; the page of the other host is never asked, so its account is not there
        #expect(result.entries.map { $0.address } == ["bia@bolha.us", "caio@mastodon.social", "ana@mastodon.social"])
    }

    @Test("another account on the token is an identity mismatch, and the token is revoked")
    func identityMismatch() async {
        FediverseTestProtocol.reset { request in
            switch request.url?.path ?? "" {
            case "/oauth/token": return (200, [:], jsonData(#"{"access_token":"TOK"}"#))
            case "/api/v1/accounts/verify_credentials": return (200, [:], jsonData(#"{"id":"109","username":"outra"}"#))
            default: return (200, [:], Data())
            }
        }
        do {
            _ = try await makeClient().loadFollowing(api: "api.mastodon.social", address: "ana@mastodon.social", app: app, verifier: nil, code: "C")
            Issue.record("a mismatch must fail")
        } catch {
            #expect((error as? FediverseError) == .identityMismatch)
        }
        #expect(FediverseTestProtocol.requests.contains { $0.url?.path == "/oauth/revoke" })
    }

    @Test("a 403 on the following list is an unsupported instance")
    func unsupported() async {
        FediverseTestProtocol.reset { request in
            switch request.url?.path ?? "" {
            case "/oauth/token": return (200, [:], jsonData(#"{"access_token":"TOK"}"#))
            case "/api/v1/accounts/verify_credentials": return (200, [:], jsonData(#"{"id":"109","username":"ana"}"#))
            case "/api/v1/accounts/109/following": return (403, [:], Data())
            default: return (200, [:], Data())
            }
        }
        do {
            _ = try await makeClient().loadFollowing(api: "api.mastodon.social", address: "ana@mastodon.social", app: app, verifier: nil, code: "C")
            Issue.record("a 403 must fail")
        } catch {
            #expect((error as? FediverseError) == .unsupportedInstance)
        }
    }

    @Test("an answer above 2 MB is refused while it arrives")
    func tooLarge() async {
        FediverseTestProtocol.reset { request in
            switch request.url?.path ?? "" {
            case "/oauth/token": return (200, [:], jsonData(#"{"access_token":"TOK"}"#))
            case "/api/v1/accounts/verify_credentials": return (200, [:], jsonData(#"{"id":"109","username":"ana"}"#))
            case "/api/v1/accounts/109/following": return (200, [:], Data(repeating: 0x20, count: 2 * 1024 * 1024 + 10))
            default: return (200, [:], Data())
            }
        }
        do {
            _ = try await makeClient().loadFollowing(api: "api.mastodon.social", address: "ana@mastodon.social", app: app, verifier: nil, code: "C")
            Issue.record("a big answer must fail")
        } catch {
            #expect((error as? FediverseError) == .instanceUnreachable)
        }
    }

    @Test("a refused token exchange is an expired session, and nothing is revoked")
    func exchangeRefused() async {
        FediverseTestProtocol.reset { _ in (400, [:], jsonData(#"{"error":"invalid_grant"}"#)) }
        do {
            _ = try await makeClient().loadFollowing(api: "api.mastodon.social", address: "ana@mastodon.social", app: app, verifier: nil, code: "C")
            Issue.record("a refused exchange must fail")
        } catch {
            #expect((error as? FediverseError) == .sessionExpired)
        }
        #expect(!FediverseTestProtocol.requests.contains { $0.url?.path == "/oauth/revoke" })
    }

    @Test("an api that is not a hostname is refused before any request")
    func badHost() async {
        FediverseTestProtocol.reset { _ in (200, [:], Data()) }
        do {
            _ = try await makeClient().registerApp(api: "10.0.0.1")
            Issue.record("an IP api must be refused")
        } catch {
            #expect((error as? FediverseError) == .instanceUnreachable)
        }
        #expect(FediverseTestProtocol.requests.isEmpty)
    }

    @Test("PKCE is used only when the instance announces S256")
    func pkceDiscovery() async {
        let client = makeClient()
        FediverseTestProtocol.reset { _ in (200, [:], jsonData(#"{"code_challenge_methods_supported":["plain","S256"]}"#)) }
        #expect(await client.supportsPKCE(api: "api.mastodon.social"))
        FediverseTestProtocol.reset { _ in (200, [:], jsonData(#"{"code_challenge_methods_supported":["plain"]}"#)) }
        #expect(await client.supportsPKCE(api: "api.mastodon.social") == false)
        FediverseTestProtocol.reset { _ in (302, [:], Data()) }
        #expect(await client.supportsPKCE(api: "api.mastodon.social") == false)
    }

    @Test("the authorize address is built with strict encoding")
    func authorizeAddress() throws {
        let url = try FediverseInstanceClient.authorizeURL(api: "api.mastodon.social", app: app, state: "S", challenge: "C+/")
        #expect(url.absoluteString.hasPrefix("https://api.mastodon.social/oauth/authorize?"))
        #expect(url.absoluteString.contains("code_challenge=C%2B%2F"))
        #expect(url.absoluteString.contains("redirect_uri=isacloud-fediverse%3A%2F%2Flist"))
    }
}
