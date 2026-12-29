//
//  HelperToolsTest.swift
//  MonalXMPPUnitTests
//
//  Created by Matthew Fennell on 09/08/2026.
//  Copyright © 2026 monal-im.org. All rights reserved.
//

import Testing
import UIKit
import ImageIO
import monalxmpp

struct HelperToolsTest {

    @Test("parseDateTime treats UTC XEP-0082 DateTimes as UTC", arguments: ["2026-08-09T19:51:11Z", "2026-08-09T19:51:11+00:00", "2026-08-09T19:51:11.000-00:00", "2026-08-09T19:51:11.000Z"])
    func testParseDateTimeTreatsUTCDatesAsUTC(_ dateString: String) {
        let expected = try! Date.ISO8601FormatStyle.iso8601.parse("2026-08-09T19:51:11Z")
        #expect(HelperTools.parseDateTime(dateString) == expected)
    }

    @Test("parseDateTime takes timezone offset into account when parsing non-UTC XEP-0082 DateTimes", arguments: ["2026-08-09T17:51:11-02:00", "2026-08-09T18:51:11.000-01:00", "2026-08-09T20:51:11+01:00", "2026-08-09T21:51:11.000+02:00"])
    func testParseDateTimeTakesTimezoneIntoAccount(_ dateString: String) {
        let expected = try! Date.ISO8601FormatStyle.iso8601.parse("2026-08-09T19:51:11Z")
        #expect(HelperTools.parseDateTime(dateString) == expected)
    }

    //isaCloud: XEP-0202 entity time response
    @Test("setEntityTime adds a XEP-0202 time element with the local timezone offset and the current UTC time")
    func testSetEntityTime() throws {
        let iq: XMPPIQ = XMPPIQ(type: kiqResultType)
        let before = Date()
        iq.setEntityTime()
        let xml = iq.xmlString

        let pattern = #"<time xmlns=['"]urn:xmpp:time['"]><tzo>([+-]\d{2}:\d{2})</tzo><utc>(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z)</utc></time>"#
        let regex = try NSRegularExpression(pattern: pattern)
        let match = try #require(regex.firstMatch(in: xml, range: NSRange(xml.startIndex..., in: xml)), "unexpected XML: \(xml)")

        //timezone offset must match the device timezone
        let seconds = TimeZone.current.secondsFromGMT(for: before)
        let expectedTzo = String(format: "%@%02d:%02d", seconds < 0 ? "-" : "+", abs(seconds) / 3600, (abs(seconds) % 3600) / 60)
        #expect(String(xml[Range(match.range(at: 1), in: xml)!]) == expectedTzo)

        //utc must be the current time (within a few seconds)
        let utc = try #require(HelperTools.parseDateTime(String(xml[Range(match.range(at: 2), in: xml)!])))
        #expect(abs(utc.timeIntervalSince(before)) < 5)
    }

    //isaCloud: mention = whole word of the names, any case and accents
    @Test("text mentions a name as a whole word", arguments: ["oi isa", "isa, vem aqui", "@isa pode ver?", "ISA!", "obrigada, isa.", "(isa)", "usuaria@example.org escreveu", "Isa", "isá aqui"])
    func testTextMentionsWholeWord(_ text: String) {
        #expect(HelperTools.text(text, mentionsAnyOfNames: ["isa", "usuaria@example.org"]))
    }

    @Test("text does not mention a name inside another word", arguments: ["isafashiondev", "precisa", "analisar", "avisar", "pesquisa", "Elisa", "isaías", "isa_dev", "visão", "íisa"])
    func testTextIgnoresNameInsideWord(_ text: String) {
        #expect(!HelperTools.text(text, mentionsAnyOfNames: ["isa", "usuaria@example.org"]))
    }

    @Test("text mentions a name ignoring case and accents", arguments: ["oi zé", "ZE aqui", "Zé!"])
    func testTextMentionIgnoresCaseAndAccents(_ text: String) {
        #expect(HelperTools.text(text, mentionsAnyOfNames: ["Zé"]))
    }

    //isaCloud: display name with a space is searched as a whole
    @Test("text mentions a name with a space as a whole")
    func testTextMentionsNameWithSpace() {
        #expect(HelperTools.text("oi Isa Ribeiro!", mentionsAnyOfNames: ["Isa Ribeiro"]))
        #expect(!HelperTools.text("Elisa Ribeiro", mentionsAnyOfNames: ["Isa Ribeiro"]))
    }

    //isaCloud: nick with a hyphen is searched as a whole
    @Test("text mentions a name with a hyphen as a whole")
    func testTextMentionsNameWithHyphen() {
        #expect(HelperTools.text("valeu isa-dev", mentionsAnyOfNames: ["isa-dev"]))
        #expect(!HelperTools.text("pisa-dev", mentionsAnyOfNames: ["isa-dev"]))
    }

    //isaCloud: empty names never match and a rejected occurrence does not hide a valid one
    @Test("text never mentions empty names")
    func testTextIgnoresEmptyNames() {
        #expect(!HelperTools.text("oi isa", mentionsAnyOfNames: ["", "   "]))
        #expect(!HelperTools.text("oi isa", mentionsAnyOfNames: []))
        #expect(!HelperTools.text("", mentionsAnyOfNames: ["isa"]))
    }

    @Test("text finds a valid occurrence after a rejected one")
    func testTextFindsValidOccurrenceAfterRejected() {
        #expect(HelperTools.text("precisa falar com a isa", mentionsAnyOfNames: ["isa"]))
    }

    //isaCloud C50: each process writes its own rawlog files, and the debug screen lists them all
    @Test("rawlog prefix is Monal in the app and Monal-<process> in an extension")
    func testIsaCloudRawlogPrefix() {
        #expect(HelperTools.isaCloudRawlogPrefix(forExtension: false, processName: "isaCloud") == "Monal")
        #expect(HelperTools.isaCloudRawlogPrefix(forExtension: true, processName: "NotificationService") == "Monal-NotificationService")
        #expect(HelperTools.isaCloudRawlogPrefix(forExtension: true, processName: "share Sheet!") == "Monal-shareSheet")
        #expect(HelperTools.isaCloudRawlogPrefix(forExtension: true, processName: "") == "Monal-appex")
    }

    @Test("rawlog listing takes only the app and extension rawlog files, newest first")
    func testIsaCloudRawlogFileInfosInDirectory() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        for name in ["Monal 2026-12-14--10-00-00-000.rawlog", "Monal-NotificationService 2026-12-14--11-00-00-000.rawlog", "Monal 2026-12-13--10-00-00-000.rawlog.gz", "notas.txt", "MonalX 2026.rawlog"] {
            #expect(fm.createFile(atPath: dir.appendingPathComponent(name).path, contents: Data("x".utf8)))
        }
        //the app file is the newest one, the extension file is an hour older
        let appFile = dir.appendingPathComponent("Monal 2026-12-14--10-00-00-000.rawlog")
        let extFile = dir.appendingPathComponent("Monal-NotificationService 2026-12-14--11-00-00-000.rawlog")
        try fm.setAttributes([.modificationDate: Date()], ofItemAtPath: appFile.path)
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: extFile.path)

        let infos = HelperTools.isaCloudRawlogFileInfos(inDirectory:dir.path)
        #expect(infos.map { $0.fileName } == ["Monal 2026-12-14--10-00-00-000.rawlog", "Monal-NotificationService 2026-12-14--11-00-00-000.rawlog"])
        //a directory that does not exist has no files
        #expect(HelperTools.isaCloudRawlogFileInfos(inDirectory:dir.appendingPathComponent("nao-existe").path).isEmpty)
    }

    //isaCloud C52: the crash callback copies the rawlog by its full path, so newLogFileName must hand over logsDirectory + name
    //and still return only the file name. The path is kept in a C static without a getter, so the test swaps
    //+[HelperTools updateCurrentLogfilePath:] for a block that records its argument, and puts the original back in defer.
    @Test("newLogFileName gives the crash callback the full logfile path and returns only the file name")
    func testNewLogFileNamePassesFullPathToCrashCallback() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let manager = MLLogFileManager(logsDirectory: dir.path)
        let capture = LogfilePathCapture()
        let captureBlock: @convention(block) (AnyObject, NSString?) -> Void = { _, path in
            capture.paths.append((path as String?) ?? "<nil>")
        }
        let method = try #require(class_getClassMethod(HelperTools.self, #selector(HelperTools.updateCurrentLogfilePath(_:))))
        let original = method_getImplementation(method)
        _ = method_setImplementation(method, imp_implementationWithBlock(captureBlock))
        defer { _ = method_setImplementation(method, original) }

        let returned = manager.newLogFileName()

        //the return value is still only the file name
        #expect(returned.hasSuffix(".rawlog"))
        #expect(!returned.contains("/"))
        //the crash callback got exactly one call, with the directory of the manager and the same file name
        #expect(capture.paths.count == 1)
        let expectedPath = (manager.logsDirectory as NSString).appendingPathComponent(returned)
        #expect(capture.paths.first == expectedPath)
        #expect(capture.paths.first?.hasPrefix("/") == true)
    }
}

/// isaCloud C52: records the paths given to +[HelperTools updateCurrentLogfilePath:] by the test above
private final class LogfilePathCapture: @unchecked Sendable {
    var paths: [String] = []
}

/// isaCloud C52: an observable object whose Date property is nil, read through ObservableKVOWrapper as an optional
private final class KVOWrapperDateTestObject: NSObject {
    @objc dynamic var lastInteractionTime: Date? = nil
}

/// isaCloud C52: reading a nil Date through the wrapper must give nil and not throw ObservableKVOWrapperCastingError
struct ObservableKVOWrapperNilDateTests {
    @Test("ObservableKVOWrapper returns nil for an optional Date that is nil, and the value once it is set")
    func testOptionalDateNilThroughWrapper() {
        let obj = KVOWrapperDateTestObject()
        let wrapper = ObservableKVOWrapper(obj)
        let before: Date? = wrapper.lastInteractionTime
        #expect(before == nil)

        let date = Date(timeIntervalSince1970: 1_000)
        obj.lastInteractionTime = date
        let after: Date? = wrapper.lastInteractionTime
        #expect(after == date)
    }
}

/// isaCloud: photo reduction before the upload (docs/analise-comprimir-imagens.md)
/// Serialized: some tests set the reduction mode in the shared defaults for a moment (see withCompressionMode)
@Suite(.serialized)
struct ImageCompressionTests {
    private static let mib: UInt64 = 1024 * 1024

    /// isaCloud: runs `body` with the reduction mode set to `mode`, and puts the previous value back. The app default is "always"
    /// (since 09/11/2026), so a test of another mode has to set it.
    private static func withCompressionMode(_ mode: String, _ body: () throws -> Void) rethrows {
        let defaults = HelperTools.defaultsDB()
        let previous = defaults.object(forKey: "imageCompressionMode")
        defaults.set(mode, forKey: "imageCompressionMode")
        defer {
            if let previous {
                defaults.set(previous, forKey: "imageCompressionMode")
            } else {
                defaults.removeObject(forKey: "imageCompressionMode")
            }
        }
        try body()
    }

    @Test("large mode reduces only photos above 2 MiB")
    func largeModeLimit() {
        #expect(MLFiletransfer.shouldCompressImage(ofSize: 2 * Self.mib, inMode: "large") == false)
        #expect(MLFiletransfer.shouldCompressImage(ofSize: 2 * Self.mib + 1, inMode: "large") == true)
    }

    @Test("never mode does not reduce any photo")
    func neverModeKeepsOriginal() {
        #expect(MLFiletransfer.shouldCompressImage(ofSize: 50 * Self.mib, inMode: "never") == false)
        #expect(MLFiletransfer.shouldCompressImage(ofSize: 1, inMode: "never") == false)
    }

    @Test("always mode reduces every photo, even a small one")
    func alwaysModeReducesSmallPhotos() {
        #expect(MLFiletransfer.shouldCompressImage(ofSize: 1, inMode: "always") == true)
        #expect(MLFiletransfer.shouldCompressImage(ofSize: 50 * Self.mib, inMode: "always") == true)
    }

    @Test("a photo with EXIF orientation 6 keeps its visual orientation when reduced, and the longest side is within the limit")
    func resizedFileKeepsOrientation() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folder)
        }
        //400 x 200 pixels stored, shown rotated by 90 degrees: 200 x 400 (portrait) on the screen
        let source = folder.appendingPathComponent("foto.jpg")
        try Self.writeJPEG(width: 400, height: 200, orientation: 6, to: source)

        let resized = try #require(MLFiletransfer.resizedImageFile(for: source, maxPixelSize: 100, quality: 0.8))
        defer {
            try? FileManager.default.removeItem(at: resized.deletingLastPathComponent())
        }
        let image = try #require(UIImage(contentsOfFile: resized.path))
        //the pixels are already upright: no orientation is left to apply on the receiver
        #expect(image.imageOrientation == .up)
        #expect(image.size.height > image.size.width)
        #expect(max(image.size.width, image.size.height) <= 100)
        #expect(resized.lastPathComponent == "foto.jpg")
    }

    @Test("a landscape photo is reduced to the limit on its longest side")
    func resizedFileLongestSide() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folder)
        }
        let source = folder.appendingPathComponent("paisagem.jpg")
        try Self.writeJPEG(width: 3000, height: 2000, orientation: nil, to: source)

        let resized = try #require(MLFiletransfer.resizedImageFile(for: source, maxPixelSize: 1920, quality: 0.8))
        defer {
            try? FileManager.default.removeItem(at: resized.deletingLastPathComponent())
        }
        let image = try #require(UIImage(contentsOfFile: resized.path))
        #expect(image.size.width == 1920)
        #expect(image.size.height == 1280)
    }

    @Test("a small photo with a rotation tag is normalized even under the limit, without being enlarged")
    func smallRotatedPhotoIsNormalized() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folder)
        }
        //200 x 100 stored with orientation 6: shown as 100 x 200 (portrait), far below 2 MiB
        let source = folder.appendingPathComponent("pequena.jpg")
        try Self.writeJPEG(width: 200, height: 100, orientation: 6, to: source)
        #expect(MLFiletransfer.imageFileNeedsCompression(source) == true)

        let resized = try #require(MLFiletransfer.resizedImageFile(for: source, maxPixelSize: 1920, quality: 0.8))
        defer {
            try? FileManager.default.removeItem(at: resized.deletingLastPathComponent())
        }
        let image = try #require(UIImage(contentsOfFile: resized.path))
        #expect(image.imageOrientation == .up)
        #expect(image.size == CGSize(width: 100, height: 200))
    }

    @Test("a photo without rotation tag and under the limit is not reduced in large mode")
    func untaggedSmallPhotoIsKept() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folder)
        }
        let source = folder.appendingPathComponent("normal.jpg")
        try Self.writeJPEG(width: 200, height: 100, orientation: nil, to: source)
        Self.withCompressionMode("large") {
            #expect(MLFiletransfer.imageFileNeedsCompression(source) == false)
        }
    }

    @Test("an in-memory image with orientation right is drawn upright when reduced")
    func resizedImageKeepsOrientation() throws {
        let cgImage = try #require(Self.makeImage(width: 400, height: 200).cgImage)
        //shown rotated by 90 degrees: 200 x 400 (portrait)
        let image = UIImage(cgImage: cgImage, scale: 1, orientation: .right)
        let data = try #require(MLFiletransfer.resizedJPEGData(for: image, maxPixelSize: 100, quality: 0.8))
        let result = try #require(UIImage(data: data))
        #expect(result.imageOrientation == .up)
        #expect(result.size.height > result.size.width)
        #expect(max(result.size.width, result.size.height) <= 100)
    }

    @Test("a file that is not an image gives no resized copy, so the original is sent")
    func unreadableFileGivesNoCopy() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folder)
        }
        let source = folder.appendingPathComponent("texto.jpg")
        try Data("isso não é uma imagem".utf8).write(to: source)
        #expect(MLFiletransfer.resizedImageFile(for: source, maxPixelSize: 100, quality: 0.8) == nil)
    }

    @Test("a temporary copy of the outbox is judged by the name it is sent with, not by its own extension")
    func temporaryCopyUsesSendName() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folder)
        }
        //the outbox keeps the photo as tmp.<uuid> (no extension); the name it is sent with is <uuid>.jpg
        let temporary = folder.appendingPathComponent("tmp.\(UUID().uuidString)")
        try Self.writeJPEG(width: 200, height: 100, orientation: 6, to: temporary)
        #expect(MLFiletransfer.imageFileNeedsCompression(temporary) == false)
        #expect(MLFiletransfer.imageFileNeedsCompression(temporary, asFilename: "\(UUID().uuidString).jpg") == true)

        let untagged = folder.appendingPathComponent("tmp.\(UUID().uuidString)")
        try Self.writeJPEG(width: 200, height: 100, orientation: nil, to: untagged)
        //in "large" mode a small photo without the tag goes as it is (in "always", the default, every photo is reduced)
        Self.withCompressionMode("large") {
            #expect(MLFiletransfer.imageFileNeedsCompression(untagged, asFilename: "\(UUID().uuidString).jpg") == false)
        }
    }

    @Test("gifs and non-images are never reduced, whatever the mode or the tag")
    func gifAndNonImageAreKept() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folder)
        }
        let source = folder.appendingPathComponent("foto.jpg")
        try Self.writeJPEG(width: 200, height: 100, orientation: 6, to: source)
        #expect(MLFiletransfer.imageFileNeedsCompression(source, asFilename: "animada.gif") == false)
        #expect(MLFiletransfer.imageFileNeedsCompression(source, asFilename: "documento.pdf") == false)
        #expect(MLFiletransfer.imageFileNeedsCompression(source, asFilename: "foto.jpg") == true)
    }

    private static func makeImage(width: Int, height: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            //left half red, right half blue: the halves tell the orientation apart
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
            UIColor.blue.setFill()
            context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        }
    }

    private static func writeJPEG(width: Int, height: Int, orientation: Int?, to url: URL) throws {
        let image = makeImage(width: width, height: height)
        guard let cgImage = image.cgImage,
              let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        var properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9]
        if let orientation {
            properties[kCGImagePropertyOrientation] = orientation
        }
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}

//isaCloud: reactions as the database keeps them (joined without separators, read back by createReactionsSetFromString) must come back
//as they were sent. Keycaps (1️⃣…9️⃣) used to come back as 0031 20E3 FE0F, which does not match the emoji of a poll option (docs/implementacao-enquetes-ios.md)
struct ReactionRoundTripTests {

    private func roundTrip(_ sent: [String]) -> [String] {
        let stored = sent.joined()     //DataLayer setReactions:... joins the set the same way
        return (HelperTools.createReactionsSet(from: stored).array as? [String]) ?? []
    }

    @Test("keycap reactions 1 to 9 come back with VS16 after the base character")
    func testKeycapsRoundTrip() {
        let keycaps = (1...9).map { "\($0)\u{FE0F}\u{20E3}" }
        for keycap in keycaps {
            #expect(roundTrip([keycap]) == [keycap])
        }
        #expect(roundTrip(keycaps) == keycaps)
        //# and * keycaps, too
        #expect(roundTrip(["#\u{FE0F}\u{20E3}", "*\u{FE0F}\u{20E3}"]) == ["#\u{FE0F}\u{20E3}", "*\u{FE0F}\u{20E3}"])
    }

    @Test("other reactions are not changed by the keycap fix")
    func testOtherReactionsRoundTrip() {
        //thumbs up has no VS16 and stays as it is
        #expect(roundTrip(["\u{1F44D}"]) == ["\u{1F44D}"])
        //red heart is sent with VS16 and comes back with it
        #expect(roundTrip(["\u{2764}\u{FE0F}"]) == ["\u{2764}\u{FE0F}"])
        //a mix of keycaps and other reactions keeps the order
        #expect(roundTrip(["\u{1F44D}", "2\u{FE0F}\u{20E3}", "\u{2764}\u{FE0F}"]) == ["\u{1F44D}", "2\u{FE0F}\u{20E3}", "\u{2764}\u{FE0F}"])
    }
}

/// isaCloud: visibility of the accounts in the chat list (the eye button), saved in defaultsDB
/// Serialized: the tests change the same key of the shared defaults
@Suite(.serialized)
struct ChatListAccountVisibilityTests {
    private static let key = "isaCloudHiddenChatListAccounts"

    /// isaCloud: runs `body` with no hidden account, and puts the previous value of the key back
    private static func withSavedHiddenAccounts(_ body: () throws -> Void) rethrows {
        let defaults = HelperTools.defaultsDB()
        let previous = defaults.object(forKey: key)
        defaults.removeObject(forKey: key)
        defer {
            if let previous {
                defaults.set(previous, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
        try body()
    }

    @Test("an unknown account is visible")
    func unknownAccountIsVisible() {
        Self.withSavedHiddenAccounts {
            #expect(HelperTools.isChatListAccountHidden(NSNumber(value: 990001)) == false)
        }
    }

    @Test("hiding an account is saved under the key and read back, another account is not affected")
    func hiddenAccountIsSavedAndReadBack() {
        Self.withSavedHiddenAccounts {
            HelperTools.setChatListAccount(NSNumber(value: 990001), hidden: true)
            #expect(HelperTools.isChatListAccountHidden(NSNumber(value: 990001)) == true)
            #expect(HelperTools.isChatListAccountHidden(NSNumber(value: 990002)) == false)
            let stored = HelperTools.defaultsDB().array(forKey: Self.key) as? [NSNumber]
            #expect(stored?.map { $0.intValue } == [990001])
        }
    }

    @Test("showing the last hidden account again removes the key")
    func showingLastHiddenAccountRemovesKey() {
        Self.withSavedHiddenAccounts {
            HelperTools.setChatListAccount(NSNumber(value: 990001), hidden: true)
            HelperTools.setChatListAccount(NSNumber(value: 990001), hidden: false)
            #expect(HelperTools.isChatListAccountHidden(NSNumber(value: 990001)) == false)
            #expect(HelperTools.defaultsDB().object(forKey: Self.key) == nil)
        }
    }

    @Test("wrong values under the key do not break the reading")
    func invalidStoredValueIsIgnored() {
        Self.withSavedHiddenAccounts {
            let defaults = HelperTools.defaultsDB()
            defaults.set("990001", forKey: Self.key)
            #expect(HelperTools.hiddenChatListAccountIDs().isEmpty)
            #expect(HelperTools.isChatListAccountHidden(NSNumber(value: 990001)) == false)
            let mixed: [Any] = ["990001", NSNumber(value: 990002)]
            defaults.set(mixed, forKey: Self.key)
            #expect(HelperTools.isChatListAccountHidden(NSNumber(value: 990001)) == false)
            #expect(HelperTools.isChatListAccountHidden(NSNumber(value: 990002)) == true)
        }
    }

    @Test("a nil account changes nothing")
    func nilAccountChangesNothing() {
        Self.withSavedHiddenAccounts {
            HelperTools.setChatListAccount(nil, hidden: true)
            #expect(HelperTools.isChatListAccountHidden(nil) == false)
            #expect(HelperTools.defaultsDB().object(forKey: Self.key) == nil)
        }
    }
}
