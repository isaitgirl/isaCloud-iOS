//
//  StickerArchive.swift
//  Monal
//
//  isaCloud: the sticker file shared with the Android app (contract version 1): a ZIP with `manifest.json` (first) and `images/<sha256>.<png|gif>`.
//  export writes the stickers of the library to such a file, and inspect reads one that was chosen to be imported. The file is hostile:
//  a fatal problem stops the inspection, while an item that is not valid is only counted and left out (see StickerLibrary.importEntries).
//

import Foundation
import ImageIO

enum StickerArchive {

    enum ArchiveError: Error {
        case invalid(String)
        case cannotRead
        case cannotWrite
        case nothingToExport
    }

    /// isaCloud: a valid sticker of an inspected file. `url` is its picture in a temporary folder: it is there until the Inspection is cleaned up.
    struct Entry: Identifiable, Equatable {
        var id: String { return sha256 }
        let stickerID: String
        let sha256: String
        /// "png" or "gif"
        let format: String
        let created: Date
        let lastUsed: Date
        let favorite: Bool
        let url: URL
    }

    struct ExportResult: Equatable {
        let exported: Int
        let skipped: Int
    }

    struct ImportResult: Equatable {
        var imported: Int
        var alreadyThere: Int
        var invalid: Int
    }

    /// isaCloud: the valid stickers of a file and how many items were left out. `cleanUp()` removes the temporary folder (also when deallocated).
    final class Inspection {
        let entries: [Entry]
        let invalidCount: Int
        private let folder: URL

        fileprivate init(entries: [Entry], invalidCount: Int, folder: URL) {
            self.entries = entries
            self.invalidCount = invalidCount
            self.folder = folder
        }

        func cleanUp() {
            try? FileManager.default.removeItem(at: folder)
        }

        deinit {
            cleanUp()
        }
    }

    static let formatName = "isacloud-stickers"
    static let contractVersion = 1
    static let manifestName = "manifest.json"
    static let imageFolder = "images/"
    static let maxStickers = 2000
    static let maxEntries = 2004
    /// the same limit of a picture in the library
    static let maxImageBytes = StickerLibrary.maxFileBytes
    static let maxPNGSide = 2048
    static let maxManifestBytes = 4 * 1024 * 1024
    static let maxTotalBytes = 256 * 1024 * 1024
    static let maxArchiveBytes = 276 * 1024 * 1024
    /// a date in milliseconds: from 1 ms to the last millisecond of year 9999 (outside it, the import uses now)
    static let minMilliseconds: Double = 1
    static let maxMilliseconds: Double = 253402300799000
    /// the manifest is not nested deeper than this (the real one is 3 levels deep)
    private static let maxNesting = 32
    /// a rough size of what a ZIP entry adds besides its data (headers, names)
    private static let entryOverhead = 400

    /// the name of the file to export, for example isacloud-figurinhas-20261226-1530.zip (local time)
    static func suggestedName(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return "isacloud-figurinhas-\(formatter.string(from: date)).zip"
    }

    /// writes the stickers to a file at `url`. The pictures are checked first: the ones that are not valid are left out and counted as skipped.
    /// Nothing valid gives .nothingToExport. The second pass reads each picture again and fails if its bytes changed. A failed export leaves no file.
    static func export(_ stickers: [Sticker], to url: URL, now: Date = Date()) throws -> ExportResult {
        var chosen: [(sticker: Sticker, sha256: String, format: String)] = []
        var seen = Set<String>()
        var totalBytes = 0
        let imageBudget = maxTotalBytes - maxManifestBytes
        let archiveBudget = maxArchiveBytes - maxManifestBytes - 4096
        for sticker in stickers {
            guard chosen.count < maxStickers else {
                break
            }
            guard let checked = checkedPicture(of: sticker) else {
                continue
            }
            guard !seen.contains(checked.sha256) else {
                continue
            }
            let size = checked.size
            guard totalBytes + size <= imageBudget, totalBytes + size + (chosen.count + 1) * entryOverhead <= archiveBudget else {
                continue
            }
            seen.insert(checked.sha256)
            totalBytes += size
            chosen.append((sticker, checked.sha256, checked.format))
        }
        guard !chosen.isEmpty else {
            throw ArchiveError.nothingToExport
        }
        do {
            let manifest = try manifestData(for: chosen, now: now)
            let writer = try StickerZip.Writer(url: url)
            try writer.add(manifestName, manifest)
            for item in chosen {
                try autoreleasepool {
                    let data: Data
                    do {
                        data = try Data(contentsOf: item.sticker.url)
                    } catch {
                        throw ArchiveError.cannotRead
                    }
                    guard StickerLibrary.sha256Hex(data) == item.sha256 else {
                        throw ArchiveError.cannotRead
                    }
                    try writer.add(imageName(sha256: item.sha256, format: item.format), data)
                }
            }
            try writer.finish()
        } catch {
            try? FileManager.default.removeItem(at: url)
            if let archiveError = error as? ArchiveError {
                throw archiveError
            }
            throw ArchiveError.cannotWrite
        }
        return ExportResult(exported: chosen.count, skipped: stickers.count - chosen.count)
    }

    /// reads a file chosen by the person: its valid stickers are copied to a temporary folder. A fatal problem throws (and leaves no folder).
    static func inspect(_ url: URL) throws -> Inspection {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("isacloud-stickers-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return try read(url, into: folder)
        } catch let archiveError as ArchiveError {
            try? FileManager.default.removeItem(at: folder)
            throw archiveError
        } catch StickerZip.ZipError.malformed(let reason) {
            try? FileManager.default.removeItem(at: folder)
            throw ArchiveError.invalid(reason)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw ArchiveError.cannotRead
        }
    }

    // MARK: - Dates

    /// the date of a sticker in the file: whole milliseconds since 1970 (UTC), kept inside the range of the contract
    static func milliseconds(_ date: Date) -> Int {
        let value = (date.timeIntervalSince1970 * 1000).rounded()
        guard value.isFinite else {
            return Int(minMilliseconds)
        }
        return Int(min(max(value, minMilliseconds), maxMilliseconds))
    }

    /// nil when the number is outside the range of the contract
    private static func date(_ number: NSNumber) -> Date? {
        let value = number.doubleValue
        guard value.isFinite, value >= minMilliseconds, value <= maxMilliseconds else {
            return nil
        }
        return Date(timeIntervalSince1970: value / 1000)
    }

    // MARK: - Writing

    private struct Checked {
        let sha256: String
        let format: String
        let size: Int
    }

    /// the picture of a sticker, if it can be exported: a valid id, a file of a valid format and size, and a real SHA-256
    private static func checkedPicture(of sticker: Sticker) -> Checked? {
        guard isSafeID(sticker.id) else {
            return nil
        }
        let format = sticker.isAnimated ? "gif" : "png"
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: sticker.url.path),
              let size = (attributes[.size] as? NSNumber)?.intValue, size > 0, size <= maxImageBytes else {
            return nil
        }
        return autoreleasepool { () -> Checked? in
            guard let data = try? Data(contentsOf: sticker.url), data.count == size, imageIsAcceptable(data, format: format) else {
                return nil
            }
            return Checked(sha256: StickerLibrary.sha256Hex(data), format: format, size: size)
        }
    }

    private static func manifestData(for chosen: [(sticker: Sticker, sha256: String, format: String)], now: Date) throws -> Data {
        let stickers: [[String: Any]] = chosen.map { item in
            return [
                "id": item.sticker.id,
                "file": imageName(sha256: item.sha256, format: item.format),
                "sha256": item.sha256,
                "format": item.format,
                "created": milliseconds(item.sticker.created),
                "lastUsed": milliseconds(item.sticker.lastUsed),
                "favorite": item.sticker.favorite
            ]
        }
        let root: [String: Any] = [
            "format": formatName,
            "version": contractVersion,
            "exportedAt": milliseconds(now),
            "stickers": stickers
        ]
        let data = try JSONSerialization.data(withJSONObject: root, options: [])
        guard data.count <= maxManifestBytes else {
            throw ArchiveError.invalid("the manifest is too big")
        }
        return data
    }

    private static func imageName(sha256: String, format: String) -> String {
        return "\(imageFolder)\(sha256).\(format)"
    }

    // MARK: - Reading

    private static func read(_ url: URL, into folder: URL) throws -> Inspection {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let archiveSize = (attributes[.size] as? NSNumber)?.uint64Value else {
            throw ArchiveError.cannotRead
        }
        guard archiveSize <= UInt64(maxArchiveBytes) else {
            throw ArchiveError.invalid("the file is too big")
        }
        let reader = try StickerZip.Reader(url: url)
        let zipEntries = reader.entries
        guard zipEntries.count <= maxEntries else {
            throw ArchiveError.invalid("too many entries")
        }
        var names = Set<String>()
        var declaredTotal: UInt64 = 0
        for entry in zipEntries {
            try checkName(entry.name)
            guard names.insert(entry.name).inserted else {
                throw ArchiveError.invalid("an entry is repeated")
            }
            declaredTotal += entry.size
        }
        guard declaredTotal <= UInt64(maxTotalBytes) else {
            throw ArchiveError.invalid("the pictures are too big together")
        }
        let manifests = zipEntries.filter { $0.name == manifestName }
        guard manifests.count == 1, let manifest = manifests.first else {
            throw ArchiveError.invalid("the manifest is missing or repeated")
        }
        guard manifest.size <= UInt64(maxManifestBytes) else {
            throw ArchiveError.invalid("the manifest is too big")
        }
        var manifestBytes = Data()
        try reader.extract(manifest) { chunk in
            manifestBytes.append(chunk)
        }
        let items = try manifestItems(manifestBytes)
        // every file of the manifest is checked for safety first; a picture in the ZIP that the manifest does not cite is fatal
        var cited = Set<String>()
        for item in items {
            if let file = (item as? [String: Any])?["file"] as? String {
                try checkName(file)
                cited.insert(file)
            }
        }
        for entry in zipEntries where entry.name != manifestName && entry.name != imageFolder {
            guard cited.contains(entry.name) else {
                throw ArchiveError.invalid("a picture is not in the manifest")
            }
        }
        let byName = Dictionary(zipEntries.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let now = Date()
        var entries: [Entry] = []
        var invalid = 0
        var hashes = Set<String>()
        for item in items {
            guard let dictionary = item as? [String: Any],
                  let stickerID = dictionary["id"] as? String, isSafeID(stickerID),
                  let file = dictionary["file"] as? String,
                  let sha256 = dictionary["sha256"] as? String, isSHA256(sha256),
                  let format = dictionary["format"] as? String, format == "png" || format == "gif",
                  file == imageName(sha256: sha256, format: format),
                  let createdValue = number(dictionary["created"]),
                  let lastUsedValue = number(dictionary["lastUsed"]),
                  let favoriteValue = dictionary["favorite"], isBoolean(favoriteValue),
                  let favorite = favoriteValue as? Bool else {
                invalid += 1
                continue
            }
            guard !hashes.contains(sha256), let zipEntry = byName[file], zipEntry.size <= UInt64(maxImageBytes) else {
                invalid += 1
                continue
            }
            hashes.insert(sha256)
            let target = folder.appendingPathComponent("\(sha256).\(format)")
            try extractPicture(zipEntry, from: reader, to: target)
            guard pictureIsValid(at: target, sha256: sha256, format: format) else {
                try? FileManager.default.removeItem(at: target)
                invalid += 1
                continue
            }
            let created = date(createdValue) ?? now
            var lastUsed = date(lastUsedValue) ?? now
            if lastUsed < created {
                lastUsed = created
            }
            entries.append(Entry(stickerID: stickerID, sha256: sha256, format: format, created: created, lastUsed: lastUsed,
                                 favorite: favorite, url: target))
        }
        return Inspection(entries: entries, invalidCount: invalid, folder: folder)
    }

    /// the manifest, checked as the contract says: a fatal problem throws, and a sticker item is only counted later
    private static func manifestItems(_ data: Data) throws -> [Any] {
        guard nestingIsWithinLimit(data) else {
            throw ArchiveError.invalid("the manifest is nested too deep")
        }
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw ArchiveError.invalid("the manifest is not JSON")
        }
        guard let root = object as? [String: Any] else {
            throw ArchiveError.invalid("the manifest is not an object")
        }
        guard let format = root["format"] as? String, format == formatName else {
            throw ArchiveError.invalid("not a sticker file")
        }
        guard let version = number(root["version"]), version.doubleValue == 1 else {
            throw ArchiveError.invalid("unsupported version")
        }
        guard let exportedAt = number(root["exportedAt"]), exportedAt.doubleValue.isFinite, exportedAt.doubleValue >= 0 else {
            throw ArchiveError.invalid("the export date is wrong")
        }
        guard let items = root["stickers"] as? [Any], items.count <= maxStickers else {
            throw ArchiveError.invalid("the stickers are not a list of up to 2000 items")
        }
        return items
    }

    /// a name of the ZIP must be a plain relative path inside `images/`, or `manifest.json`, or the `images/` folder itself
    private static func checkName(_ name: String) throws {
        if name == imageFolder {
            return
        }
        guard !name.hasSuffix("/"), !name.hasPrefix("/"), !name.contains("\\"), !name.contains(":") else {
            throw ArchiveError.invalid("an unsafe name")
        }
        guard name.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F }) else {
            throw ArchiveError.invalid("an unsafe name")
        }
        let segments = name.split(separator: "/", omittingEmptySubsequences: false)
        for segment in segments where segment.isEmpty || segment == "." || segment == ".." {
            throw ArchiveError.invalid("an unsafe name")
        }
        if name == manifestName {
            return
        }
        guard segments.count == 2, segments[0] == "images" else {
            throw ArchiveError.invalid("an entry that is not allowed")
        }
    }

    /// a fatal problem throws; a bad picture is only left out (the caller counts it)
    private static func extractPicture(_ entry: StickerZip.Entry, from reader: StickerZip.Reader, to target: URL) throws {
        guard FileManager.default.createFile(atPath: target.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: target) else {
            throw ArchiveError.cannotRead
        }
        defer {
            try? handle.close()
        }
        try reader.extract(entry) { chunk in
            try handle.write(contentsOf: chunk)
        }
    }

    private static func pictureIsValid(at url: URL, sha256: String, format: String) -> Bool {
        return autoreleasepool { () -> Bool in
            guard let data = try? Data(contentsOf: url), !data.isEmpty, data.count <= maxImageBytes else {
                return false
            }
            return imageIsAcceptable(data, format: format) && StickerLibrary.sha256Hex(data) == sha256
        }
    }

    /// the bytes are the format the name says, ImageIO reads a size, and a PNG is at most 2048 x 2048
    private static func imageIsAcceptable(_ data: Data, format: String) -> Bool {
        guard StickerLibrary.format(of: data) == format, let size = imageSize(data) else {
            return false
        }
        if format == "png" && (size.width > maxPNGSide || size.height > maxPNGSide) {
            return false
        }
        return true
    }

    private static func imageSize(_ data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else {
            return nil
        }
        return (width, height)
    }

    // MARK: - Small checks

    /// a JSON number (never a boolean, which JSONSerialization also gives as an NSNumber)
    private static func number(_ value: Any?) -> NSNumber? {
        guard let value = value, !isBoolean(value), let number = value as? NSNumber else {
            return nil
        }
        return number
    }

    private static func isBoolean(_ value: Any) -> Bool {
        return CFGetTypeID(value as AnyObject) == CFBooleanGetTypeID()
    }

    /// 1 to 64 letters, digits, `_` or `-`, ASCII only
    static func isSafeID(_ id: String) -> Bool {
        let bytes = Array(id.utf8)
        guard !bytes.isEmpty, bytes.count <= 64 else {
            return false
        }
        return bytes.allSatisfy { byte in
            return (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A) || byte == 0x5F || byte == 0x2D
        }
    }

    /// 64 lowercase hexadecimal digits
    static func isSHA256(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        return bytes.count == 64 && bytes.allSatisfy { byte in
            return (byte >= 0x30 && byte <= 0x39) || (byte >= 0x61 && byte <= 0x66)
        }
    }

    /// false when the JSON is nested deeper than the contract needs (checked before the parser sees it)
    private static func nestingIsWithinLimit(_ data: Data) -> Bool {
        var depth = 0
        var inString = false
        var escaped = false
        for byte in data {
            if inString {
                if escaped {
                    escaped = false
                } else if byte == 0x5C {
                    escaped = true
                } else if byte == 0x22 {
                    inString = false
                }
                continue
            }
            switch byte {
            case 0x22:
                inString = true
            case 0x5B, 0x7B:
                depth += 1
                if depth > maxNesting {
                    return false
                }
            case 0x5D, 0x7D:
                depth -= 1
            default:
                break
            }
        }
        return true
    }
}
