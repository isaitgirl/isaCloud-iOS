//
//  IsaCloudLogArchiveTests.swift
//  MonalXMPPUnitTests
//
//  isaCloud: the log longo must not keep the text of messages (MLLongLog isaCloudRedactedText), the names of the log list
//  must be short and safe, and the tar of the archive must be a valid ustar file (header, checksum, size, content, padding).
//  The examples use example.com and made-up text only.
//

import Foundation
import Testing
import monalxmpp

struct IsaCloudLogArchiveTests {

    // MARK: redaction of the long log

    @Test func redactsBodyContent() {
        #expect(MLLongLog.isaCloudRedactedText("<message><body>oi tudo bem</body></message>") == "<message><body>[redacted 11]</body></message>")
    }

    @Test func redactsBodyKeepingAttributes() {
        #expect(MLLongLog.isaCloudRedactedText("<body xml:lang='pt'>segredo</body>") == "<body xml:lang='pt'>[redacted 7]</body>")
    }

    @Test func redactsBodyWithLineBreak() {
        //"linha um" + line break + "linha dois" = 19 characters
        #expect(MLLongLog.isaCloudRedactedText("<body>linha um\nlinha dois</body>") == "<body>[redacted 19]</body>")
    }

    @Test func redactsTwoBodies() {
        #expect(MLLongLog.isaCloudRedactedText("<a><body>x</body><body>yy</body></a>") == "<a><body>[redacted 1]</body><body>[redacted 2]</body></a>")
    }

    @Test func redactsSubjectPasswordAndHtml() {
        #expect(MLLongLog.isaCloudRedactedText("<subject>assunto</subject>") == "<subject>[redacted 7]</subject>")
        #expect(MLLongLog.isaCloudRedactedText("<password>abc</password>") == "<password>[redacted 3]</password>")
        #expect(MLLongLog.isaCloudRedactedText("<html xmlns='x'><p>oi</p></html>") == "<html xmlns='x'>[redacted 9]</html>")
    }

    @Test func cutsOpeningTagWithoutClosingOne() {
        //"parte do texto" = 14 characters, the opening tag stays
        #expect(MLLongLog.isaCloudRedactedText("texto solto <body>parte do texto") == "texto solto <body>[redacted 14]")
    }

    @Test func cutsTextBeforeClosingTagWithoutOpeningOne() {
        //"fim da parte" = 12 characters; the text after the closing tag stays
        #expect(MLLongLog.isaCloudRedactedText("fim da parte</body> resto") == "[redacted 12]</body> resto")
    }

    @Test func keepsSelfClosingBody() {
        #expect(MLLongLog.isaCloudRedactedText("<body/>") == "<body/>")
        #expect(MLLongLog.isaCloudRedactedText("<message><body xmlns='urn:x'/></message>") == "<message><body xmlns='urn:x'/></message>")
    }

    @Test func keepsElementsWithOtherNames() {
        #expect(MLLongLog.isaCloudRedactedText("<bodyfoo>texto</bodyfoo>") == "<bodyfoo>texto</bodyfoo>")
    }

    @Test func redactsFragmentOfAesgcmLink() {
        #expect(MLLongLog.isaCloudRedactedText("<x>aesgcm://upload.example.com/abc/foto.jpg#0123456789abcdef</x>") == "<x>aesgcm://upload.example.com/abc/foto.jpg#[redacted]</x>")
    }

    @Test func redactsTokenAttribute() {
        #expect(MLLongLog.isaCloudRedactedText("<auth token='abc123'/>") == "<auth token='[redacted 6]'/>")
    }

    @Test func redactsDecryptedText() {
        #expect(MLLongLog.isaCloudRedactedText("Decrypted: olá amigo") == "Decrypted: [redacted 9]")
    }

    @Test func redactsNotificationText() {
        #expect(MLLongLog.isaCloudRedactedText("notification manager should show notification for: oi tudo bem") == "notification manager should show notification for: [redacted 11]")
        #expect(MLLongLog.isaCloudRedactedText("notification manager should show notification in background: abc") == "notification manager should show notification in background: [redacted 3]")
    }

    @Test func redactsPreviewAndSharedTextLines() {
        #expect(MLLongLog.isaCloudRedactedText("Not showing preview for https://example.com/a, preview unavailable") == "Not showing preview for [redacted 42]")
        #expect(MLLongLog.isaCloudRedactedText("Got direct text file item: abc") == "Got direct text file item: [redacted 3]")
    }

    @Test func redactsQueryValues() {
        #expect(MLLongLog.isaCloudRedactedText("insert into message_history (message) values (?); params:(\n    segredo\n)") == "insert into message_history (message) values (?); params:[redacted 15]")
        let error = MLLongLog.isaCloudRedactedText("SQLite Exception: 19 constraint for query 'INSERT' having params (segredo)")
        #expect(error.hasPrefix("SQLite Exception: 19 constraint for query 'INSERT' having params [redacted"))
        #expect(!error.contains("segredo"))
    }

    @Test func redactsRepeatedMessageAndLinksInAttributes() {
        #expect(MLLongLog.isaCloudRedactedText("Message(1) abc with stanzaid def already existing, ignoring history update: segredo") == "Message(1) abc with stanzaid def already existing, ignoring history update: [redacted 7]")
        #expect(MLLongLog.isaCloudRedactedText("<url-data target='https://example.com/a'/>") == "<url-data target='[redacted 21]'/>")
        #expect(MLLongLog.isaCloudRedactedText("<reference uri='xmpp:fulana@example.com'/>") == "<reference uri='xmpp:fulana@example.com'/>")
    }

    @Test func redactsAuthenticationAndPlainFileLinks() {
        #expect(MLLongLog.isaCloudRedactedText("<initial-response>c2VncmVkbw==</initial-response>") == "<initial-response>[redacted 12]</initial-response>")
        #expect(MLLongLog.isaCloudRedactedText("<x xmlns='jabber:x:oob'><url>https://example.com/a.jpg</url></x>") == "<x xmlns='jabber:x:oob'><url>[redacted 25]</url></x>")
        #expect(MLLongLog.isaCloudRedactedText("<reaction>ok</reaction>") == "<reaction>[redacted 2]</reaction>")
    }

    @Test func keepsCommonTechnicalText() {
        let samples = [
            "App now started, state=active",
            "RECV Stanza <iq type='result' id='42'/>",
            "connecting account user@example.com, bind ok",
            "Parse finished for new stanza with 3 children",
            "a < b and c > d",
            "",
        ]
        for sample in samples {
            #expect(MLLongLog.isaCloudRedactedText(sample) == sample)
        }
    }

    // MARK: names in the list

    @Test func originLabelsOfTheFiles() {
        #expect(IsaCloudLogArchive.originLabel(forFileName: "Monal 2026-12-24--10-17-00-000.rawlog") == "App")
        #expect(IsaCloudLogArchive.originLabel(forFileName: "Monal-NotificationService 2026-12-24--10-17-00-000.rawlog") == "Notifications")
        #expect(IsaCloudLogArchive.originLabel(forFileName: "Monal-shareSheet 2026-12-24--10-17-00-000.rawlog") == "Sharing")
        #expect(IsaCloudLogArchive.originLabel(forFileName: "Monal-Outro 2026-12-24--10-17-00-000.rawlog") == "Outro")
        #expect(IsaCloudLogArchive.originLabel(forFileName: "estranho.rawlog") == "estranho.rawlog")
    }

    @Test func groupsHaveAppFirstThenNotificationsThenOthers() {
        let groups = IsaCloudLogArchive.groups(forFileNames: [
            "Monal-shareSheet 2026-12-24--10-20-00-000.rawlog",
            "Monal-NotificationService 2026-12-24--10-19-00-000.rawlog",
            "Monal 2026-12-24--10-18-00-000.rawlog",
            "Monal-NotificationService 2026-12-24--10-17-00-000.rawlog",
            "Monal 2026-12-24--10-16-00-000.rawlog",
        ])
        #expect(groups.map { $0.label } == ["App", "Notifications", "Sharing"])
        #expect(groups.map { $0.indexes } == [[2, 4], [1, 3], [0]])
        #expect(IsaCloudLogArchive.groups(forFileNames: []).isEmpty)
    }

    @Test func shortTitleIsOneLineWithOriginAndDate() {
        let title = IsaCloudLogArchive.shortTitle(forFileName: "Monal 2026-12-24--10-17-00-000.rawlog")
        #expect(title.hasPrefix("App · "))
        #expect(!title.contains("\n"))
        #expect(title.range(of: #"\d{1,2}:\d{2}$"#, options: .regularExpression) != nil)
        //a name without a date shows only the origin
        #expect(IsaCloudLogArchive.shortTitle(forFileName: "Monal-Outro sem data.rawlog") == "Outro")
    }

    @Test func archiveNamesAreShortAndUnique() {
        let names = IsaCloudLogArchive.archiveEntryNames(forFileNames: [
            "Monal 2026-12-24--10-17-00-000.rawlog",
            "Monal 2026-12-24--10-17-00-000.rawlog",
            "Monal-NotificationService 2026-12-24--10-17-00-000.rawlog",
        ])
        #expect(names == ["app-20261224-1017.rawlog", "app-20261224-1017-2.rawlog", "notificationservice-20261224-1017.rawlog"])
        for name in names {
            #expect(name.utf8.count <= 100)
            #expect(!name.contains(" "))
        }
    }

    @Test func archiveFileNameHasBuildAndUtcTime() {
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 24
        components.hour = 10
        components.minute = 17
        components.second = 0
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = calendar.date(from: components)!
        #expect(IsaCloudLogArchive.archiveFileName(build: "159", date: date) == "isacloud-logs-b159-20261224-101700Z.tar.gz")
    }

    // MARK: tar

    @Test func headerHasNameSizeChecksumAndMagic() {
        let header = IsaCloudLogArchive.tarHeader(name: "app-20261224-1017.rawlog", size: 1234, modificationTime: 1_767_000_000)
        let bytes = [UInt8](header)
        #expect(bytes.count == 512)
        #expect(readString(bytes, 0, 100) == "app-20261224-1017.rawlog")
        #expect(readOctal(bytes, 124, 12) == 1234)
        #expect(readOctal(bytes, 136, 12) == 1_767_000_000)
        #expect(readString(bytes, 257, 6) == "ustar")
        #expect(bytes[156] == UInt8(ascii: "0"))
        #expect(readOctal(bytes, 148, 8) == checksumOf(bytes))
    }

    @Test func tarRoundTripKeepsEveryFile() throws {
        let folder = (NSTemporaryDirectory() as NSString).appendingPathComponent("isacloud-tar-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }

        let big = Data((0..<1000).map { UInt8($0 % 251) })
        let odd = Data((0..<1025).map { UInt8(($0 * 7) % 256) })
        let files: [(name: String, data: Data)] = [("a.rawlog", big), ("vazio.rawlog", Data()), ("b.rawlog", odd)]
        var entries: [IsaCloudLogArchive.Entry] = []
        for file in files {
            let path = (folder as NSString).appendingPathComponent("src-" + file.name)
            try file.data.write(to: URL(fileURLWithPath: path))
            entries.append(IsaCloudLogArchive.Entry(url: URL(fileURLWithPath: path), name: file.name))
        }

        let tarPath = (folder as NSString).appendingPathComponent("out.tar")
        try IsaCloudLogArchive.writeTar(entries: entries, toPath: tarPath)
        let tar = [UInt8](try Data(contentsOf: URL(fileURLWithPath: tarPath)))
        #expect(tar.count % 512 == 0)

        var offset = 0
        for file in files {
            let header = Array(tar[offset..<(offset + 512)])
            #expect(readString(header, 0, 100) == file.name)
            let size = readOctal(header, 124, 12)
            #expect(size == Int64(file.data.count))
            #expect(readOctal(header, 148, 8) == checksumOf(header))
            offset += 512
            let content = Array(tar[offset..<(offset + Int(size))])
            #expect(content == [UInt8](file.data))
            let padded = (512 - Int(size) % 512) % 512
            offset += Int(size) + padded
            //the padding is zeros
            #expect(tar[(offset - padded)..<offset].allSatisfy { $0 == 0 })
        }
        //two empty blocks at the end
        #expect(tar.count - offset == 1024)
        #expect(tar[offset..<tar.count].allSatisfy { $0 == 0 })
    }

    // MARK: helpers for the checks

    private func readString(_ bytes: [UInt8], _ offset: Int, _ count: Int) -> String {
        let slice = bytes[offset..<(offset + count)].prefix { $0 != 0 }
        return String(decoding: slice, as: UTF8.self)
    }

    private func readOctal(_ bytes: [UInt8], _ offset: Int, _ count: Int) -> Int64 {
        let digits = bytes[offset..<(offset + count)].filter { $0 >= 0x30 && $0 <= 0x37 }
        return Int64(String(decoding: digits, as: UTF8.self), radix: 8) ?? -1
    }

    //the sum of the header bytes, with the checksum field counted as spaces
    private func checksumOf(_ header: [UInt8]) -> Int64 {
        var sum: Int64 = 0
        for (index, byte) in header.enumerated() {
            sum += (index >= 148 && index < 156) ? 0x20 : Int64(byte)
        }
        return sum
    }
}
