//
//  StickerArchiveTests.swift
//  MonalXMPPUnitTests
//
//  isaCloud: the sticker file (ZIP with manifest.json and images/) that is exported and imported. The files are built at run time: a ZIP
//  builder of its own writes the hostile ones, deflated with zlib and with data descriptors as the Android app does.
//

import CryptoKit
import Foundation
import ImageIO
import Testing
import zlib

struct StickerArchiveTests {

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("isacloud-archive-tests-\(UUID().uuidString)", isDirectory: true)

    private func prepare() throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func cleanUp() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func file(_ data: Data, _ name: String = "archive.zip") throws -> URL {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    // MARK: - Pictures

    private func encode(_ image: CGImage, type: String) -> Data {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type as CFString, 1, nil) else {
            return Data()
        }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
        return output as Data
    }

    private func image(width: Int, height: Int, shade: CGFloat) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        context.setFillColor(CGColor(red: shade, green: 0.3, blue: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private func png(shade: CGFloat, width: Int = 8, height: Int = 8) -> Data {
        guard let picture = image(width: width, height: height, shade: shade) else {
            return Data()
        }
        return encode(picture, type: "public.png")
    }

    private func gif(shade: CGFloat) -> Data {
        guard let picture = image(width: 8, height: 8, shade: shade) else {
            return Data()
        }
        return encode(picture, type: "com.compuserve.gif")
    }

    // MARK: - A ZIP builder of its own (the app only writes stored entries; these files are the other kinds)

    private struct ZipItem {
        var name: String
        var content: Data = Data()
        /// 0 stored, 8 deflated
        var method: UInt16 = 0
        /// the bytes kept for the entry, when they are not `content` (stored or deflated)
        var payload: Data?
        var crc: UInt32?
        var declaredSize: UInt32?
        var localName: String?
        var flags: UInt16 = 0x0800
        /// the sizes and CRC come after the data (a data descriptor), and the local header has zeros
        var descriptor = false
    }

    private func appendLE(_ value: UInt64, _ count: Int, _ bytes: inout [UInt8]) {
        for index in 0..<count {
            bytes.append(UInt8(truncatingIfNeeded: value >> (8 * UInt64(index))))
        }
    }

    private func rawDeflate(_ input: Data) -> Data {
        var stream = z_stream()
        guard deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION,
                            Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            return Data()
        }
        defer {
            _ = deflateEnd(&stream)
        }
        var inBytes = [UInt8](input)
        var output: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 65536)
        inBytes.withUnsafeMutableBufferPointer { inBuffer in
            stream.next_in = inBuffer.baseAddress
            stream.avail_in = uInt(inBuffer.count)
            var finished = false
            while !finished {
                let produced: Int = chunk.withUnsafeMutableBufferPointer { outBuffer in
                    stream.next_out = outBuffer.baseAddress
                    stream.avail_out = uInt(outBuffer.count)
                    _ = deflate(&stream, Z_FINISH)
                    return outBuffer.count - Int(stream.avail_out)
                }
                output.append(contentsOf: chunk[0..<produced])
                finished = stream.avail_out != 0
            }
        }
        return Data(output)
    }

    private func buildZip(_ items: [ZipItem]) -> Data {
        var out = Data()
        var central = Data()
        var count: UInt64 = 0
        for item in items {
            let content = item.content
            let payload = item.payload ?? (item.method == 8 ? rawDeflate(content) : content)
            let crc = item.crc ?? StickerZip.checksum(content)
            let size = item.declaredSize ?? UInt32(content.count)
            let compressed = UInt32(payload.count)
            let offset = UInt64(out.count)
            let localName = Array((item.localName ?? item.name).utf8)
            let centralName = Array(item.name.utf8)
            let flags = item.flags | (item.descriptor ? 0x0008 : 0)
            let inHeader = !item.descriptor
            var header: [UInt8] = []
            appendLE(0x04034b50, 4, &header)
            appendLE(20, 2, &header)
            appendLE(UInt64(flags), 2, &header)
            appendLE(UInt64(item.method), 2, &header)
            appendLE(0, 2, &header)
            appendLE(0x21, 2, &header)
            appendLE(inHeader ? UInt64(crc) : 0, 4, &header)
            appendLE(inHeader ? UInt64(compressed) : 0, 4, &header)
            appendLE(inHeader ? UInt64(size) : 0, 4, &header)
            appendLE(UInt64(localName.count), 2, &header)
            appendLE(0, 2, &header)
            header.append(contentsOf: localName)
            out.append(Data(header))
            out.append(payload)
            if item.descriptor {
                var descriptor: [UInt8] = []
                appendLE(0x08074b50, 4, &descriptor)
                appendLE(UInt64(crc), 4, &descriptor)
                appendLE(UInt64(compressed), 4, &descriptor)
                appendLE(UInt64(size), 4, &descriptor)
                out.append(Data(descriptor))
            }
            var record: [UInt8] = []
            appendLE(0x02014b50, 4, &record)
            appendLE(20, 2, &record)
            appendLE(20, 2, &record)
            appendLE(UInt64(flags), 2, &record)
            appendLE(UInt64(item.method), 2, &record)
            appendLE(0, 2, &record)
            appendLE(0x21, 2, &record)
            appendLE(UInt64(crc), 4, &record)
            appendLE(UInt64(compressed), 4, &record)
            appendLE(UInt64(size), 4, &record)
            appendLE(UInt64(centralName.count), 2, &record)
            appendLE(0, 2, &record)
            appendLE(0, 2, &record)
            appendLE(0, 2, &record)
            appendLE(0, 2, &record)
            appendLE(0, 4, &record)
            appendLE(offset, 4, &record)
            record.append(contentsOf: centralName)
            central.append(Data(record))
            count += 1
        }
        let centralOffset = UInt64(out.count)
        out.append(central)
        var end: [UInt8] = []
        appendLE(0x06054b50, 4, &end)
        appendLE(0, 2, &end)
        appendLE(0, 2, &end)
        appendLE(count, 2, &end)
        appendLE(count, 2, &end)
        appendLE(UInt64(central.count), 4, &end)
        appendLE(centralOffset, 4, &end)
        appendLE(0, 2, &end)
        out.append(Data(end))
        return out
    }

    // MARK: - Manifests and sticker files

    private func sticker(id: String = "sticker-1", content: Data, format: String, sha: String? = nil, created: Any = 1_800_000_000_000,
                         lastUsed: Any = 1_800_000_100_000, favorite: Any = false) -> [String: Any] {
        let hash = sha ?? StickerLibrary.sha256Hex(content)
        return ["id": id, "file": "images/\(hash).\(format)", "sha256": hash, "format": format, "created": created,
                "lastUsed": lastUsed, "favorite": favorite]
    }

    private func manifest(_ stickers: [Any], format: String = "isacloud-stickers", version: Any = 1, exportedAt: Any = 1_800_000_000_000) -> Data {
        let root: [String: Any] = ["format": format, "version": version, "exportedAt": exportedAt, "stickers": stickers]
        return (try? JSONSerialization.data(withJSONObject: root, options: [])) ?? Data()
    }

    /// the manifest first, then one deflated entry (with a data descriptor, as Android writes) for each picture
    private func archiveItems(manifest: Data, pictures: [(name: String, content: Data)]) -> [ZipItem] {
        var items = [ZipItem(name: "manifest.json", content: manifest, method: 8, flags: 0x0800, descriptor: true)]
        items.append(ZipItem(name: "images/", content: Data(), method: 0))
        for picture in pictures {
            items.append(ZipItem(name: picture.name, content: picture.content, method: 8, descriptor: true))
        }
        return items
    }

    private func standardArchive(_ stickers: [(content: Data, format: String)]) -> Data {
        let items = stickers.map { sticker(content: $0.content, format: $0.format) }
        let pictures = stickers.map { (name: "images/\(StickerLibrary.sha256Hex($0.content)).\($0.format)", content: $0.content) }
        return buildZip(archiveItems(manifest: manifest(items), pictures: pictures))
    }

    /// nil when the file is accepted; the reason when it is refused as a whole
    private func fatalReason(_ url: URL) -> StickerArchive.ArchiveError? {
        do {
            _ = try StickerArchive.inspect(url)
            return nil
        } catch let error as StickerArchive.ArchiveError {
            return error
        } catch {
            return nil
        }
    }

    private func isInvalid(_ url: URL) -> Bool {
        if case .invalid? = fatalReason(url) {
            return true
        }
        return false
    }

    // MARK: - Round trip

    @Test("the stickers of a library go to a file and come back the same, with their favorites and dates")
    func roundTrip() async throws {
        defer { cleanUp() }
        _ = try prepare()
        let source = StickerLibrary(folder: folder.appendingPathComponent("a", isDirectory: true))
        let picture = try #require(source.add(data: png(shade: 0.1)))
        let animation = try #require(source.add(data: gif(shade: 0.9)))
        source.toggleFavorite(animation.id)
        let url = folder.appendingPathComponent("export.zip")
        let exported = try StickerArchive.export(source.all, to: url)
        #expect(exported == StickerArchive.ExportResult(exported: 2, skipped: 0))
        let inspection = try StickerArchive.inspect(url)
        defer { inspection.cleanUp() }
        #expect(inspection.invalidCount == 0)
        #expect(inspection.entries.count == 2)
        let gifEntry = try #require(inspection.entries.first { $0.format == "gif" })
        #expect(gifEntry.favorite)
        #expect(gifEntry.stickerID == animation.id)
        #expect(StickerArchive.milliseconds(gifEntry.created) == StickerArchive.milliseconds(animation.created))
        #expect(StickerArchive.milliseconds(gifEntry.lastUsed) == StickerArchive.milliseconds(animation.lastUsed))
        #expect(try Data(contentsOf: gifEntry.url) == Data(contentsOf: animation.url))
        let pngEntry = try #require(inspection.entries.first { $0.format == "png" })
        #expect(pngEntry.favorite == false)
        #expect(try Data(contentsOf: pngEntry.url) == Data(contentsOf: picture.url))
        let target = StickerLibrary(folder: folder.appendingPathComponent("b", isDirectory: true))
        let result = await target.importEntries(inspection.entries)
        #expect(result == StickerArchive.ImportResult(imported: 2, alreadyThere: 0, invalid: 0))
        #expect(Set(target.all.map { $0.id }) == Set([picture.id, animation.id]))
        #expect(target.favorites.map { $0.id } == [animation.id])
        let importedAnimation = target.all.first { $0.id == animation.id }
        #expect(try Data(contentsOf: importedAnimation?.url ?? url) == Data(contentsOf: animation.url))
    }

    @Test("the manifest is the first entry, and the dates are whole milliseconds")
    func manifestFirstAndWholeDates() throws {
        defer { cleanUp() }
        _ = try prepare()
        let library = StickerLibrary(folder: folder.appendingPathComponent("a", isDirectory: true))
        _ = try #require(library.add(data: png(shade: 0.2)))
        _ = try #require(library.add(data: png(shade: 0.4)))
        let url = folder.appendingPathComponent("export.zip")
        _ = try StickerArchive.export(library.all, to: url)
        let bytes = [UInt8](try Data(contentsOf: url))
        let nameLength = Int(bytes[26]) | (Int(bytes[27]) << 8)
        let name = String(decoding: bytes[30..<(30 + nameLength)], as: UTF8.self)
        #expect(name == "manifest.json")
        let size = Int(bytes[18]) | (Int(bytes[19]) << 8) | (Int(bytes[20]) << 16) | (Int(bytes[21]) << 24)
        let text = String(decoding: bytes[(30 + nameLength)..<(30 + nameLength + size)], as: UTF8.self)
        #expect(text.contains("\"format\":\"isacloud-stickers\""))
        let datePattern = try NSRegularExpression(pattern: "\"(created|lastUsed|exportedAt)\":[0-9]+[,}]")
        #expect(datePattern.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) == 5)
        #expect(text.range(of: "\"created\":[0-9]+\\.", options: .regularExpression) == nil)
    }

    @Test("a picture already in the library is not kept twice and keeps its local favorite")
    func importTwice() async throws {
        defer { cleanUp() }
        _ = try prepare()
        let source = StickerLibrary(folder: folder.appendingPathComponent("a", isDirectory: true))
        _ = try #require(source.add(data: png(shade: 0.3)))
        let url = folder.appendingPathComponent("export.zip")
        _ = try StickerArchive.export(source.all, to: url)
        let target = StickerLibrary(folder: folder.appendingPathComponent("b", isDirectory: true))
        let local = try #require(target.add(data: png(shade: 0.3)))
        target.toggleFavorite(local.id)
        let inspection = try StickerArchive.inspect(url)
        defer { inspection.cleanUp() }
        let result = await target.importEntries(inspection.entries)
        #expect(result == StickerArchive.ImportResult(imported: 0, alreadyThere: 1, invalid: 0))
        #expect(target.all.count == 1)
        #expect(target.favorites.map { $0.id } == [local.id])
    }

    @Test("an id that is already used by another picture gets a new id")
    func conflictingID() async throws {
        defer { cleanUp() }
        _ = try prepare()
        let target = StickerLibrary(folder: folder.appendingPathComponent("b", isDirectory: true))
        let existing = try #require(target.add(data: png(shade: 0.5)))
        let items = [sticker(id: existing.id, content: png(shade: 0.6), format: "png")]
        let pictures = [(name: "images/\(StickerLibrary.sha256Hex(png(shade: 0.6))).png", content: png(shade: 0.6))]
        let url = try file(buildZip(archiveItems(manifest: manifest(items), pictures: pictures)))
        let inspection = try StickerArchive.inspect(url)
        defer { inspection.cleanUp() }
        #expect(inspection.entries.first?.stickerID == existing.id)
        let result = await target.importEntries(inspection.entries)
        #expect(result == StickerArchive.ImportResult(imported: 1, alreadyThere: 0, invalid: 0))
        #expect(target.all.count == 2)
        let ids = Set(target.all.map { $0.id })
        #expect(ids.contains(existing.id))
        #expect(ids.count == 2)
    }

    @Test("an export with nothing valid fails and leaves no file")
    func nothingToExport() throws {
        defer { cleanUp() }
        _ = try prepare()
        let url = folder.appendingPathComponent("empty.zip")
        var refused = false
        do {
            _ = try StickerArchive.export([], to: url)
        } catch StickerArchive.ArchiveError.nothingToExport {
            refused = true
        }
        #expect(refused)
        #expect(FileManager.default.fileExists(atPath: url.path) == false)
    }

    // MARK: - Items that are left out

    @Test("an invalid sticker is counted and does not stop the others")
    func invalidItemsAreCounted() throws {
        defer { cleanUp() }
        _ = try prepare()
        let good = png(shade: 0.7)
        let items: [Any] = [sticker(content: good, format: "png"), sticker(id: "bad id", content: good, format: "png"), "not an object"]
        let pictures = [(name: "images/\(StickerLibrary.sha256Hex(good)).png", content: good)]
        let url = try file(buildZip(archiveItems(manifest: manifest(items), pictures: pictures)))
        let inspection = try StickerArchive.inspect(url)
        defer { inspection.cleanUp() }
        #expect(inspection.entries.count == 1)
        #expect(inspection.invalidCount == 2)
    }

    @Test("a picture with the wrong SHA-256 is left out, and a PNG over 2048 pixels too")
    func wrongHashAndBigPNG() throws {
        defer { cleanUp() }
        _ = try prepare()
        let good = png(shade: 0.8)
        let wrongHash = String(repeating: "a", count: 64)
        let wrong = png(shade: 0.85)
        let huge = png(shade: 0.9, width: 2049, height: 1)
        let items: [Any] = [sticker(content: good, format: "png"),
                            sticker(id: "wrong", content: wrong, format: "png", sha: wrongHash),
                            sticker(id: "huge", content: huge, format: "png")]
        let pictures = [(name: "images/\(StickerLibrary.sha256Hex(good)).png", content: good),
                        (name: "images/\(wrongHash).png", content: wrong),
                        (name: "images/\(StickerLibrary.sha256Hex(huge)).png", content: huge)]
        let url = try file(buildZip(archiveItems(manifest: manifest(items), pictures: pictures)))
        let inspection = try StickerArchive.inspect(url)
        defer { inspection.cleanUp() }
        #expect(inspection.entries.count == 1)
        #expect(inspection.invalidCount == 2)
    }

    @Test("an absurd date does not stop the import, and the next export works")
    func absurdDates() async throws {
        defer { cleanUp() }
        _ = try prepare()
        let content = png(shade: 0.35)
        let items = [sticker(content: content, format: "png", created: 9e18, lastUsed: 9e18)]
        let pictures = [(name: "images/\(StickerLibrary.sha256Hex(content)).png", content: content)]
        let url = try file(buildZip(archiveItems(manifest: manifest(items), pictures: pictures)))
        let inspection = try StickerArchive.inspect(url)
        defer { inspection.cleanUp() }
        let entry = try #require(inspection.entries.first)
        #expect(abs(entry.created.timeIntervalSinceNow) < 120)
        #expect(entry.lastUsed >= entry.created)
        let target = StickerLibrary(folder: folder.appendingPathComponent("b", isDirectory: true))
        let result = await target.importEntries(inspection.entries)
        #expect(result == StickerArchive.ImportResult(imported: 1, alreadyThere: 0, invalid: 0))
        let again = folder.appendingPathComponent("again.zip")
        let exported = try StickerArchive.export(target.all, to: again)
        #expect(exported.exported == 1)
    }

    // MARK: - Files that are refused

    @Test("names that leave the folder, or are not allowed, refuse the whole file")
    func unsafeNames() throws {
        defer { cleanUp() }
        _ = try prepare()
        let names = ["../evil.png", "images/../evil.png", "/images/evil.png", "images\\evil.png", "images/a:b.png", "other/x.png",
                     "images/sub/x.png", "images//x.png", "manifest.json/", "images/./x.png", "images/x\u{1}.png", "sub/"]
        for name in names {
            let items = [ZipItem(name: "manifest.json", content: manifest([]), method: 8),
                         ZipItem(name: name, content: Data("x".utf8))]
            let url = try file(buildZip(items), "unsafe.zip")
            #expect(isInvalid(url), "\(name)")
        }
    }

    @Test("an entry the manifest does not cite, a repeated name, a missing or repeated manifest refuse the file")
    func extraAndMissingEntries() throws {
        defer { cleanUp() }
        _ = try prepare()
        let content = png(shade: 0.45)
        let name = "images/\(StickerLibrary.sha256Hex(content)).png"
        let extra = buildZip(archiveItems(manifest: manifest([]), pictures: [(name: name, content: content)]))
        #expect(isInvalid(try file(extra, "extra.zip")))
        let withItem = buildZip(archiveItems(manifest: manifest([sticker(content: content, format: "png")]),
                                             pictures: [(name: name, content: content), (name: name, content: content)]))
        #expect(isInvalid(try file(withItem, "repeated.zip")))
        let noManifest = buildZip([ZipItem(name: "images/", content: Data()), ZipItem(name: name, content: content)])
        #expect(isInvalid(try file(noManifest, "nomanifest.zip")))
        let twoManifests = buildZip([ZipItem(name: "manifest.json", content: manifest([])), ZipItem(name: "manifest.json", content: manifest([]))])
        #expect(isInvalid(try file(twoManifests, "two.zip")))
        let folderEntry = buildZip([ZipItem(name: "manifest.json", content: manifest([])), ZipItem(name: "other/", content: Data())])
        #expect(isInvalid(try file(folderEntry, "folder.zip")))
    }

    @Test("a manifest with the wrong format, version, date or list refuses the file")
    func badManifests() throws {
        defer { cleanUp() }
        _ = try prepare()
        let content = png(shade: 0.55)
        let item = sticker(content: content, format: "png")
        let pictures = [(name: "images/\(StickerLibrary.sha256Hex(content)).png", content: content)]
        let cases: [Data] = [
            manifest([item], format: "other"),
            manifest([item], version: 2),
            manifest([item], version: true),
            manifest([item], exportedAt: "today"),
            manifest([item], exportedAt: -5),
            manifest([item], exportedAt: true),
            Data("{\"format\": ".utf8),
            Data("[1, 2]".utf8),
            Data("{\"format\":\"isacloud-stickers\",\"version\":1,\"exportedAt\":1,\"stickers\":{}}".utf8),
            manifest(Array(repeating: item, count: 2001))
        ]
        for (index, bad) in cases.enumerated() {
            let url = try file(buildZip(archiveItems(manifest: bad, pictures: pictures)), "manifest-\(index).zip")
            #expect(isInvalid(url), "case \(index)")
        }
    }

    @Test("a bad CRC, a declared size that is too small or too big, refuse the file")
    func damagedEntries() throws {
        defer { cleanUp() }
        _ = try prepare()
        let content = png(shade: 0.65)
        let name = "images/\(StickerLibrary.sha256Hex(content)).png"
        let item = sticker(content: content, format: "png")
        var wrongCRC = ZipItem(name: name, content: content, method: 8)
        wrongCRC.crc = StickerZip.checksum(content) ^ 0xFFFF
        let badCRC = buildZip([ZipItem(name: "manifest.json", content: manifest([item])), wrongCRC])
        #expect(isInvalid(try file(badCRC, "crc.zip")))
        let big = Data(repeating: 0, count: 1_000_000)
        let bomb = ZipItem(name: "images/\(StickerLibrary.sha256Hex(content)).png", content: big, method: 8, declaredSize: 1000)
        #expect(isInvalid(try file(buildZip([ZipItem(name: "manifest.json", content: manifest([item])), bomb]), "bomb.zip")))
        let short = ZipItem(name: name, content: content, method: 8, declaredSize: UInt32(content.count + 10))
        #expect(isInvalid(try file(buildZip([ZipItem(name: "manifest.json", content: manifest([item])), short]), "short.zip")))
    }

    @Test("a file that is cut at many points, or has bytes changed, never breaks the app")
    func damagedFiles() throws {
        defer { cleanUp() }
        _ = try prepare()
        let good = standardArchive([(png(shade: 0.15), "png"), (gif(shade: 0.25), "gif")])
        let cut = folder.appendingPathComponent("cut.zip")
        var lengths = Set<Int>([0, 1, 4, 10, 21, 22, 29, 30, 46, good.count - 1, good.count - 22, good.count - 23])
        var length = 0
        while length < good.count {
            lengths.insert(length)
            length += max(1, good.count / 97)
        }
        for length in lengths where length >= 0 && length <= good.count {
            try Data(good.prefix(length)).write(to: cut)
            if let inspection = try? StickerArchive.inspect(cut) {
                inspection.cleanUp()
            }
        }
        var generator = SplitMix(state: 20261226)
        let mutated = folder.appendingPathComponent("mutated.zip")
        for _ in 0..<200 {
            var bytes = [UInt8](good)
            for _ in 0..<(1 + Int(generator.next() % 4)) {
                let index = Int(generator.next() % UInt64(bytes.count))
                bytes[index] = UInt8(truncatingIfNeeded: generator.next())
            }
            try Data(bytes).write(to: mutated)
            if let inspection = try? StickerArchive.inspect(mutated) {
                inspection.cleanUp()
            }
        }
        #expect(try StickerArchive.inspect(file(good, "good.zip")).entries.count == 2)
    }

    @Test("a file that is not a ZIP is refused without breaking")
    func notAZip() throws {
        defer { cleanUp() }
        _ = try prepare()
        let url = try file(Data("isso não é um zip".utf8), "text.zip")
        #expect(isInvalid(url))
    }
}

/// isaCloud: a generator with a fixed seed, so the mutated files are the same on every run
private struct SplitMix {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
