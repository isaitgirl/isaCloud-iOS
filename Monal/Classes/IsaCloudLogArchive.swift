//
//  IsaCloudLogArchive.swift
//  monalxmpp
//
//  isaCloud: the logs of the debug screen. Short names of the rawlog files (origin and local date), safe names inside an
//  archive, and one .tar.gz with the selected logs. The tar is written here in blocks of 1 MB (a log file is never read
//  whole into memory); the gzip is HelperTools compressFileAtPath. No UI here (see DebugView.swift), no network.
//

import Foundation

public enum IsaCloudLogArchive {

    public enum ArchiveError: Error {
        //the free space is smaller than the logs times 1.3
        case noSpace
        //a log file could not be read
        case cannotRead
        //the tar or the gzip could not be written
        case cannotWrite
    }

    //one file of the archive: its address and its name inside the archive
    public struct Entry {
        public let url: URL
        public let name: String

        public init(url: URL, name: String) {
            self.url = url
            self.name = name
        }
    }

    //the tar block size and the copy block size (a log file is copied in pieces of this size)
    private static let blockSize = 512
    private static let copyChunkSize = 1024 * 1024

    //MARK: names shown in the list

    //"App" for the app, "Notifications" and "Sharing" for the extensions, the process name for any other
    public static func originLabel(forFileName fileName: String) -> String {
        if fileName.hasPrefix("Monal ") {
            return NSLocalizedString("App", comment: "debug screen: origin of a log file, the app itself")
        }
        if fileName.hasPrefix("Monal-") {
            let process = processName(ofFileName: fileName)
            if process.localizedCaseInsensitiveContains("Notification") {
                return NSLocalizedString("Notifications", comment: "debug screen: origin of a log file, the notification extension")
            }
            if process.localizedCaseInsensitiveContains("share") {
                return NSLocalizedString("Sharing", comment: "debug screen: origin of a log file, the share extension")
            }
            return process
        }
        return fileName
    }

    //the name of the process of a file "Monal-<process> <date>.rawlog"
    private static func processName(ofFileName fileName: String) -> String {
        let withoutPrefix = fileName.dropFirst("Monal-".count)
        return String(withoutPrefix.prefix(while: { $0 != " " }))
    }

    //the date written in the name of a rawlog file ("yyyy-MM-dd--HH-mm-ss-SSS", UTC), nil when there is none
    public static func rawlogDate(fromFileName fileName: String) -> Date? {
        guard let range = fileName.range(of: #"\d{4}-\d{2}-\d{2}--\d{2}-\d{2}-\d{2}-\d{3}"#, options: .regularExpression) else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd--HH-mm-ss-SSS"
        return formatter.date(from: String(fileName[range]))
    }

    //the short name of a log in the list, on one line: "App · 24/12 10:17" (the date in the local time and language)
    public static func shortTitle(forFileName fileName: String) -> String {
        let origin = originLabel(forFileName: fileName)
        guard let date = dateTitle(forFileName: fileName) else {
            return origin
        }
        return "\(origin) · \(date)"
    }

    //only the date of a log ("24/12 10:17"), for a list already grouped by origin; nil when the name has no date
    public static func dateTitle(forFileName fileName: String) -> String? {
        guard let date = rawlogDate(fromFileName: fileName) else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.setLocalizedDateFormatFromTemplate("ddMMHHmm")
        return formatter.string(from: date)
    }

    //the files of one origin, as positions in the list given to groups(forFileNames:)
    public struct Group: Equatable {
        public let label: String
        public let indexes: [Int]
    }

    //the logs grouped by origin: the app first, then the notifications, then the others by name. The order inside a group stays
    public static func groups(forFileNames fileNames: [String]) -> [Group] {
        func rank(_ fileName: String) -> Int {
            if fileName.hasPrefix("Monal ") {
                return 0
            }
            return fileName.hasPrefix("Monal-") && processName(ofFileName: fileName).localizedCaseInsensitiveContains("Notification") ? 1 : 2
        }
        var ranks: [String: Int] = [:]
        var indexes: [String: [Int]] = [:]
        for (index, fileName) in fileNames.enumerated() {
            let label = originLabel(forFileName: fileName)
            ranks[label] = min(ranks[label] ?? 2, rank(fileName))
            indexes[label, default: []].append(index)
        }
        return indexes.keys
            .sorted { (ranks[$0] ?? 2, $0) < (ranks[$1] ?? 2, $1) }
            .map { Group(label: $0, indexes: indexes[$0] ?? []) }
    }

    //MARK: names inside the archive

    //short, safe and unique names inside the archive, one per file: "app-20261224-1017.rawlog" (UTC date of the file),
    //"notifications-…" for the extensions. A name that repeats gets "-2", "-3"… The file names of the app do not change.
    public static func archiveEntryNames(forFileNames fileNames: [String]) -> [String] {
        var used = Set<String>()
        var names: [String] = []
        for fileName in fileNames {
            let tag: String
            if fileName.hasPrefix("Monal ") {
                tag = "app"
            } else if fileName.hasPrefix("Monal-") {
                tag = safePart(processName(ofFileName: fileName)).lowercased()
            } else {
                tag = "log"
            }
            let stamp: String
            if let date = rawlogDate(fromFileName: fileName) {
                stamp = utcStamp(date, format: "yyyyMMdd-HHmm")
            } else {
                stamp = safePart(String(fileName.prefix(30)))
            }
            let base = [tag, stamp].filter { !$0.isEmpty }.joined(separator: "-")
            var candidate = "\(base).rawlog"
            var counter = 2
            while used.contains(candidate) {
                candidate = "\(base)-\(counter).rawlog"
                counter += 1
            }
            used.insert(candidate)
            names.append(candidate)
        }
        return names
    }

    //keeps the letters and digits of ASCII only, so the name is safe in the tar header and in the file system
    private static func safePart(_ text: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return String(text.filter { allowed.contains($0) })
    }

    //the name of the archive: "isacloud-logs-b<build>-<yyyyMMdd-HHmmss>Z.tar.gz" (UTC)
    public static func archiveFileName(build: String, date: Date) -> String {
        return "isacloud-logs-b\(safePart(build))-\(utcStamp(date, format: "yyyyMMdd-HHmmss"))Z.tar.gz"
    }

    private static func utcStamp(_ date: Date, format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    //MARK: tar (ustar) writer

    //the 512-byte header of one file: name (at most 100 ASCII characters), mode 0644, size and time in octal, checksum,
    //type "0" (regular file) and the ustar magic
    public static func tarHeader(name: String, size: Int64, modificationTime: Int64) -> Data {
        var header = [UInt8](repeating: 0, count: blockSize)
        for (index, byte) in name.utf8.prefix(100).enumerated() {
            header[index] = byte
        }
        writeOctal(&header, offset: 100, count: 8, value: 0o644)
        writeOctal(&header, offset: 108, count: 8, value: 0)
        writeOctal(&header, offset: 116, count: 8, value: 0)
        writeOctal(&header, offset: 124, count: 12, value: size)
        writeOctal(&header, offset: 136, count: 12, value: modificationTime)
        //the checksum field counts as spaces while the sum is made
        for index in 148..<156 {
            header[index] = 0x20
        }
        header[156] = UInt8(ascii: "0")
        for (index, byte) in "ustar".utf8.enumerated() {
            header[257 + index] = byte
        }
        header[263] = UInt8(ascii: "0")
        header[264] = UInt8(ascii: "0")
        let sum = header.reduce(0) { $0 + Int($1) }
        let digits = String(sum, radix: 8)
        let padded = String(repeating: "0", count: max(0, 6 - digits.count)) + digits
        for (index, byte) in padded.utf8.prefix(6).enumerated() {
            header[148 + index] = byte
        }
        header[154] = 0
        header[155] = 0x20
        return Data(header)
    }

    //an octal number of count bytes: count-1 digits and a NUL
    private static func writeOctal(_ bytes: inout [UInt8], offset: Int, count: Int, value: Int64) {
        let digits = String(value, radix: 8)
        let padded = String(repeating: "0", count: max(0, count - 1 - digits.count)) + digits
        for (index, byte) in padded.utf8.prefix(count - 1).enumerated() {
            bytes[offset + index] = byte
        }
        bytes[offset + count - 1] = 0
    }

    //writes the entries into a tar file, then gzips it (level 6) and deletes the tar. Returns the .tar.gz, in the temporary
    //folder, named archiveName. Throws noSpace when the free space is below the logs times 1.3.
    public static func makeArchive(entries: [Entry], archiveName: String) throws -> URL {
        let fileManager = FileManager.default
        let temporary = NSTemporaryDirectory()
        let total = try entries.reduce(Int64(0)) { $0 + (try size(of: $1.url)) }
        if let free = freeSpace(atPath: temporary), Double(free) < Double(total) * 1.3 {
            throw ArchiveError.noSpace
        }

        let tarName = String(archiveName.dropLast(3))
        let tarPath = (temporary as NSString).appendingPathComponent(tarName)
        try writeTar(entries: entries, toPath: tarPath)
        guard let gzipped = HelperTools.compressFile(atPath: tarPath, withLevel: 6) else {
            fileManager.removeItemIfExists(atPath: tarPath)
            throw ArchiveError.cannotWrite
        }
        fileManager.removeItemIfExists(atPath: tarPath)
        return gzipped
    }

    //the tar (not compressed) of the entries at tarPath. The size of each file is read once, at the start, and exactly that
    //many bytes are copied (zeros are written if a file gets smaller meanwhile). The file at tarPath is removed on a failure.
    public static func writeTar(entries: [Entry], toPath tarPath: String) throws {
        let fileManager = FileManager.default
        var sizes: [Int64] = []
        for entry in entries {
            guard entry.name.utf8.count <= 100 else {
                throw ArchiveError.cannotWrite
            }
            sizes.append(try size(of: entry.url))
        }
        fileManager.removeItemIfExists(atPath: tarPath)
        guard fileManager.createFile(atPath: tarPath, contents: nil) else {
            throw ArchiveError.cannotWrite
        }
        do {
            let output = try FileHandle(forWritingTo: URL(fileURLWithPath: tarPath))
            defer { try? output.close() }
            let now = Int64(Date().timeIntervalSince1970)
            for (index, entry) in entries.enumerated() {
                try output.write(contentsOf: tarHeader(name: entry.name, size: sizes[index], modificationTime: now))
                try copy(entry.url, size: sizes[index], to: output)
                let padding = (blockSize - Int(sizes[index] % Int64(blockSize))) % blockSize
                try writeZeros(count: padding, to: output)
            }
            //the end of the archive: two empty blocks
            try writeZeros(count: 2 * blockSize, to: output)
        } catch {
            fileManager.removeItemIfExists(atPath: tarPath)
            throw ArchiveError.cannotWrite
        }
    }

    //the size of a file in bytes; cannotRead when it can not be read
    private static func size(of url: URL) throws -> Int64 {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attributes[.size] as? NSNumber)?.int64Value else {
            throw ArchiveError.cannotRead
        }
        return size
    }

    //copies exactly size bytes of the file, in chunks; zeros when the file ends first
    private static func copy(_ url: URL, size: Int64, to output: FileHandle) throws {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var remaining = size
        while remaining > 0 {
            let wanted = Int(min(remaining, Int64(copyChunkSize)))
            let chunk = try input.read(upToCount: wanted) ?? Data()
            if chunk.isEmpty {
                try writeZeros(count: Int(remaining), to: output)
                return
            }
            try output.write(contentsOf: chunk)
            remaining -= Int64(chunk.count)
        }
    }

    private static func writeZeros(count: Int, to output: FileHandle) throws {
        var remaining = count
        let zeros = Data(count: min(remaining, copyChunkSize))
        while remaining > 0 {
            let piece = min(remaining, zeros.count)
            try output.write(contentsOf: zeros.prefix(piece))
            remaining -= piece
        }
    }

    //the free space of the volume of a path, nil when unknown
    private static func freeSpace(atPath path: String) -> Int64? {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let capacity = values.volumeAvailableCapacityForImportantUsage else {
            return nil
        }
        return capacity
    }
}

private extension FileManager {
    //removes the file when it exists; a failure is not an error here (the caller reports the real one)
    func removeItemIfExists(atPath path: String) {
        if fileExists(atPath: path) {
            try? removeItem(atPath: path)
        }
    }
}
