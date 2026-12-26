//
//  StickerZip.swift
//  Monal
//
//  isaCloud: a small ZIP reader and writer for the sticker files (StickerArchive.swift). The writer stores every entry without compression.
//  The reader takes the file as hostile: it reads the central directory only, never trusts an offset or a size before checking it against
//  the file, never keeps the whole file in memory and stops an entry as soon as its output passes the size it declares.
//

import Foundation
import zlib

enum StickerZip {

    /// isaCloud: `malformed` for anything the sticker contract does not allow, `io` when a file cannot be opened, read or written
    enum ZipError: Error {
        case malformed(String)
        case io
    }

    /// isaCloud: one entry of the central directory. `dataOffset` is where its compressed bytes start, already checked against the file.
    struct Entry: Equatable {
        let name: String
        /// 0 (stored) or 8 (deflate)
        let method: UInt16
        let crc: UInt32
        let compressedSize: UInt64
        let size: UInt64
        let localOffset: UInt64
        let dataOffset: UInt64
    }

    fileprivate static let chunkSize = 64 * 1024
    fileprivate static let maxCentralDirectoryBytes: UInt64 = 4 * 1024 * 1024
    fileprivate static let maxEndRecordSearch = 65557
    /// 1980-01-01 in MS-DOS format: the date of every entry the writer makes
    fileprivate static let dosDate: UInt64 = 0x21

    /// isaCloud: little-endian integer from bytes; a read outside the array gives 0 (every caller checks the length first)
    fileprivate static func readLE(_ bytes: [UInt8], _ offset: Int, _ count: Int) -> UInt64 {
        guard offset >= 0, count >= 0, offset <= bytes.count, count <= bytes.count - offset else {
            return 0
        }
        var value: UInt64 = 0
        for index in 0..<count {
            value |= UInt64(bytes[offset + index]) << (8 * UInt64(index))
        }
        return value
    }

    fileprivate static func putLE(_ value: UInt64, _ count: Int, _ bytes: inout [UInt8]) {
        for index in 0..<count {
            bytes.append(UInt8(truncatingIfNeeded: value >> (8 * UInt64(index))))
        }
    }

    /// isaCloud: CRC-32 of the bytes, continuing `running` (zlib's crc32)
    static func checksum(_ data: Data, running: UInt32 = 0) -> UInt32 {
        return data.withUnsafeBytes { raw -> UInt32 in
            guard let base = raw.baseAddress, raw.count > 0 else {
                return running
            }
            return UInt32(truncatingIfNeeded: crc32(uLong(running), base.assumingMemoryBound(to: Bytef.self), uInt(raw.count)))
        }
    }

    /// isaCloud: reads the central directory of a ZIP file and checks every entry against the file (see the file comment)
    final class Reader {
        let entries: [Entry]
        private let handle: FileHandle
        private let size: UInt64

        init(url: URL) throws {
            let opened: FileHandle
            do {
                opened = try FileHandle(forReadingFrom: url)
            } catch {
                throw ZipError.io
            }
            let fileSize: UInt64
            let parsed: [Entry]
            do {
                fileSize = try opened.seekToEnd()
                parsed = try Reader.readDirectory(opened, fileSize)
            } catch {
                try? opened.close()
                throw error
            }
            handle = opened
            size = fileSize
            entries = parsed
        }

        deinit {
            try? handle.close()
        }

        /// the bytes of an entry, written to `sink` in blocks, once the entry is checked: the output is never longer than the declared size,
        /// and the CRC and the length must match at the end. Throws ZipError.malformed on any mismatch.
        func extract(_ entry: Entry, to sink: (Data) throws -> Void) throws {
            if entry.method == 0 {
                try copyStored(entry, sink)
            } else {
                try inflateEntry(entry, sink)
            }
        }

        private func bytes(at offset: UInt64, count: Int) throws -> [UInt8] {
            return try Reader.readBytes(handle, size, offset, count)
        }

        private func copyStored(_ entry: Entry, _ sink: (Data) throws -> Void) throws {
            guard entry.compressedSize == entry.size else {
                throw ZipError.malformed("stored entry with different sizes")
            }
            var position = entry.dataOffset
            var remaining = entry.size
            var running: UInt32 = 0
            while remaining > 0 {
                let count = Int(min(remaining, UInt64(StickerZip.chunkSize)))
                let chunk = Data(try bytes(at: position, count: count))
                running = StickerZip.checksum(chunk, running: running)
                try sink(chunk)
                position += UInt64(count)
                remaining -= UInt64(count)
            }
            guard running == entry.crc else {
                throw ZipError.malformed("CRC of a stored entry does not match")
            }
        }

        private func inflateEntry(_ entry: Entry, _ sink: (Data) throws -> Void) throws {
            var stream = z_stream()
            guard inflateInit2_(&stream, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
                throw ZipError.malformed("could not start the inflater")
            }
            defer {
                _ = inflateEnd(&stream)
            }
            var inBytes: [UInt8] = []
            var inOffset = 0
            var remainingIn = entry.compressedSize
            var position = entry.dataOffset
            var produced: UInt64 = 0
            var running: UInt32 = 0
            var stalls = 0
            var outBuffer = [UInt8](repeating: 0, count: StickerZip.chunkSize)
            var streamEnded = false
            while !streamEnded {
                if inOffset == inBytes.count && remainingIn > 0 {
                    let count = Int(min(remainingIn, UInt64(StickerZip.chunkSize)))
                    inBytes = try bytes(at: position, count: count)
                    inOffset = 0
                    position += UInt64(count)
                    remainingIn -= UInt64(count)
                }
                let start = inOffset
                let outcome: (status: Int32, consumed: Int, written: Int) = inBytes.withUnsafeMutableBufferPointer { input in
                    outBuffer.withUnsafeMutableBufferPointer { output in
                        stream.next_in = input.baseAddress.map { $0 + start }
                        stream.avail_in = uInt(input.count - start)
                        stream.next_out = output.baseAddress
                        stream.avail_out = uInt(output.count)
                        let status = inflate(&stream, Z_NO_FLUSH)
                        let consumed = (input.count - start) - Int(stream.avail_in)
                        let written = output.count - Int(stream.avail_out)
                        return (status, consumed, written)
                    }
                }
                inOffset += outcome.consumed
                let written = outcome.written
                if written > 0 {
                    produced += UInt64(written)
                    guard produced <= entry.size else {
                        throw ZipError.malformed("deflated entry is longer than its declared size")
                    }
                    let chunk = Data(outBuffer[0..<written])
                    running = StickerZip.checksum(chunk, running: running)
                    try sink(chunk)
                }
                if outcome.status == Z_STREAM_END {
                    streamEnded = true
                } else if outcome.status == Z_OK || outcome.status == Z_BUF_ERROR {
                    if outcome.consumed == 0 && written == 0 {
                        stalls += 1
                        if stalls > 2 {
                            throw ZipError.malformed("deflated entry is truncated")
                        }
                    } else {
                        stalls = 0
                    }
                } else {
                    throw ZipError.malformed("deflated entry is damaged")
                }
            }
            guard remainingIn == 0, inOffset == inBytes.count, stream.avail_in == 0 else {
                throw ZipError.malformed("deflated entry has bytes after its end")
            }
            guard produced == entry.size else {
                throw ZipError.malformed("deflated entry has another size than declared")
            }
            guard running == entry.crc else {
                throw ZipError.malformed("CRC of a deflated entry does not match")
            }
        }

        private static func readBytes(_ handle: FileHandle, _ size: UInt64, _ offset: UInt64, _ count: Int) throws -> [UInt8] {
            guard count >= 0, offset <= size, UInt64(count) <= size - offset else {
                throw ZipError.malformed("data outside the file")
            }
            do {
                try handle.seek(toOffset: offset)
                let data = try handle.read(upToCount: count) ?? Data()
                guard data.count == count else {
                    throw ZipError.malformed("short read")
                }
                return [UInt8](data)
            } catch let error as ZipError {
                throw error
            } catch {
                throw ZipError.io
            }
        }

        private static func readDirectory(_ handle: FileHandle, _ size: UInt64) throws -> [Entry] {
            guard size >= 22 else {
                throw ZipError.malformed("too short for a ZIP file")
            }
            let tailLength = min(size, UInt64(maxEndRecordSearch))
            let tailStart = size - tailLength
            let tail = try readBytes(handle, size, tailStart, Int(tailLength))
            // the end record is the last one whose comment reaches exactly the end of the file
            var found: Int?
            var position = tail.count - 22
            while position >= 0 {
                if readLE(tail, position, 4) == 0x06054b50,
                   position + 22 + Int(readLE(tail, position + 20, 2)) == tail.count {
                    found = position
                    break
                }
                position -= 1
            }
            guard let end = found else {
                throw ZipError.malformed("no end record")
            }
            let diskNumber = readLE(tail, end + 4, 2)
            let centralDisk = readLE(tail, end + 6, 2)
            let diskEntries = readLE(tail, end + 8, 2)
            let totalEntries = readLE(tail, end + 10, 2)
            let directorySize = readLE(tail, end + 12, 4)
            let directoryOffset = readLE(tail, end + 16, 4)
            guard diskNumber == 0, centralDisk == 0, diskEntries == totalEntries else {
                throw ZipError.malformed("several disks")
            }
            guard totalEntries != 0xFFFF, directorySize != 0xFFFFFFFF, directoryOffset != 0xFFFFFFFF else {
                throw ZipError.malformed("zip64 is not accepted")
            }
            let endRecordOffset = tailStart + UInt64(end)
            guard directorySize <= maxCentralDirectoryBytes, directoryOffset + directorySize <= endRecordOffset else {
                throw ZipError.malformed("central directory outside the limits")
            }
            let directory = try readBytes(handle, size, directoryOffset, Int(directorySize))
            var records: [(entry: Entry, nameBytes: [UInt8])] = []
            var cursor = 0
            for _ in 0..<Int(totalEntries) {
                guard cursor + 46 <= directory.count, readLE(directory, cursor, 4) == 0x02014b50 else {
                    throw ZipError.malformed("central directory record")
                }
                let flags = readLE(directory, cursor + 8, 2)
                let method = readLE(directory, cursor + 10, 2)
                let crc = readLE(directory, cursor + 16, 4)
                let compressed = readLE(directory, cursor + 20, 4)
                let uncompressed = readLE(directory, cursor + 24, 4)
                let nameLength = Int(readLE(directory, cursor + 28, 2))
                let extraLength = Int(readLE(directory, cursor + 30, 2))
                let commentLength = Int(readLE(directory, cursor + 32, 2))
                let diskStart = readLE(directory, cursor + 34, 2)
                let localOffset = readLE(directory, cursor + 42, 4)
                let recordEnd = cursor + 46 + nameLength + extraLength + commentLength
                guard recordEnd <= directory.count, nameLength > 0 else {
                    throw ZipError.malformed("central directory name")
                }
                guard flags & 0x0001 == 0, flags & 0x0040 == 0, flags & 0x2000 == 0 else {
                    throw ZipError.malformed("encrypted entry")
                }
                guard method == 0 || method == 8 else {
                    throw ZipError.malformed("compression method not accepted")
                }
                guard diskStart == 0 else {
                    throw ZipError.malformed("several disks")
                }
                guard compressed != 0xFFFFFFFF, uncompressed != 0xFFFFFFFF, localOffset != 0xFFFFFFFF else {
                    throw ZipError.malformed("zip64 is not accepted")
                }
                let nameBytes = Array(directory[(cursor + 46)..<(cursor + 46 + nameLength)])
                guard let name = String(bytes: nameBytes, encoding: .utf8), !name.isEmpty, Array(name.utf8) == nameBytes else {
                    throw ZipError.malformed("entry name is not UTF-8")
                }
                if method == 0 && compressed != uncompressed {
                    throw ZipError.malformed("stored entry with different sizes")
                }
                let entry = Entry(name: name, method: UInt16(method), crc: UInt32(crc), compressedSize: compressed, size: uncompressed,
                                  localOffset: localOffset, dataOffset: 0)
                records.append((entry, nameBytes))
                cursor = recordEnd
            }
            guard cursor == directory.count else {
                throw ZipError.malformed("central directory has another size than declared")
            }
            var entries: [Entry] = []
            var ranges: [(start: UInt64, end: UInt64)] = []
            for record in records {
                let local = try readBytes(handle, size, record.entry.localOffset, 30)
                guard readLE(local, 0, 4) == 0x04034b50 else {
                    throw ZipError.malformed("local header")
                }
                let localNameLength = Int(readLE(local, 26, 2))
                let localExtraLength = Int(readLE(local, 28, 2))
                let localName = try readBytes(handle, size, record.entry.localOffset + 30, localNameLength)
                guard localName == record.nameBytes else {
                    throw ZipError.malformed("local name differs from the central directory")
                }
                let dataOffset = record.entry.localOffset + 30 + UInt64(localNameLength) + UInt64(localExtraLength)
                let dataEnd = dataOffset + record.entry.compressedSize
                guard dataEnd <= directoryOffset else {
                    throw ZipError.malformed("entry data outside the file or inside the central directory")
                }
                ranges.append((record.entry.localOffset, dataEnd))
                let entry = Entry(name: record.entry.name, method: record.entry.method, crc: record.entry.crc,
                                  compressedSize: record.entry.compressedSize, size: record.entry.size,
                                  localOffset: record.entry.localOffset, dataOffset: dataOffset)
                entries.append(entry)
            }
            let sorted = ranges.sorted { $0.start < $1.start }
            for index in 1..<max(sorted.count, 1) where sorted[index].start < sorted[index - 1].end {
                throw ZipError.malformed("overlapping entries")
            }
            return entries
        }
    }

    /// isaCloud: writes a ZIP file with stored (uncompressed) entries, one at a time, so the whole file is never in memory
    final class Writer {
        private let handle: FileHandle
        private var offset: UInt64 = 0
        private var records: [(name: [UInt8], crc: UInt32, size: UInt64, offset: UInt64)] = []
        private var finished = false

        init(url: URL) throws {
            guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
                throw ZipError.io
            }
            let opened: FileHandle
            do {
                opened = try FileHandle(forWritingTo: url)
            } catch {
                throw ZipError.io
            }
            handle = opened
        }

        deinit {
            try? handle.close()
        }

        /// adds an entry; the data is written at once, so `add` takes what the caller has in memory (an image is at most 16 MiB)
        func add(_ name: String, _ data: Data) throws {
            let nameBytes = Array(name.utf8)
            guard !finished, !nameBytes.isEmpty, nameBytes.count <= 0xFFFF, data.count <= 0xFFFFFFFF, records.count < 0xFFFF,
                  offset < 0xFFFFFFFF else {
                throw ZipError.malformed("entry does not fit the ZIP file")
            }
            let crc = StickerZip.checksum(data)
            let size = UInt64(data.count)
            var header: [UInt8] = []
            StickerZip.putLE(0x04034b50, 4, &header)
            StickerZip.putLE(20, 2, &header)
            StickerZip.putLE(0x0800, 2, &header)
            StickerZip.putLE(0, 2, &header)
            StickerZip.putLE(0, 2, &header)
            StickerZip.putLE(StickerZip.dosDate, 2, &header)
            StickerZip.putLE(UInt64(crc), 4, &header)
            StickerZip.putLE(size, 4, &header)
            StickerZip.putLE(size, 4, &header)
            StickerZip.putLE(UInt64(nameBytes.count), 2, &header)
            StickerZip.putLE(0, 2, &header)
            header.append(contentsOf: nameBytes)
            let start = offset
            try write(Data(header))
            try write(data)
            records.append((nameBytes, crc, size, start))
        }

        /// writes the central directory and the end record, and closes the file
        func finish() throws {
            guard !finished, records.count <= 0xFFFF, offset <= 0xFFFFFFFF else {
                throw ZipError.malformed("ZIP file does not fit")
            }
            let directoryStart = offset
            var directory: [UInt8] = []
            for record in records {
                StickerZip.putLE(0x02014b50, 4, &directory)
                StickerZip.putLE(20, 2, &directory)
                StickerZip.putLE(20, 2, &directory)
                StickerZip.putLE(0x0800, 2, &directory)
                StickerZip.putLE(0, 2, &directory)
                StickerZip.putLE(0, 2, &directory)
                StickerZip.putLE(StickerZip.dosDate, 2, &directory)
                StickerZip.putLE(UInt64(record.crc), 4, &directory)
                StickerZip.putLE(record.size, 4, &directory)
                StickerZip.putLE(record.size, 4, &directory)
                StickerZip.putLE(UInt64(record.name.count), 2, &directory)
                StickerZip.putLE(0, 2, &directory)
                StickerZip.putLE(0, 2, &directory)
                StickerZip.putLE(0, 2, &directory)
                StickerZip.putLE(0, 2, &directory)
                StickerZip.putLE(0, 4, &directory)
                StickerZip.putLE(record.offset, 4, &directory)
                directory.append(contentsOf: record.name)
            }
            guard directory.count <= 0xFFFFFFFF else {
                throw ZipError.malformed("central directory does not fit")
            }
            try write(Data(directory))
            var end: [UInt8] = []
            StickerZip.putLE(0x06054b50, 4, &end)
            StickerZip.putLE(0, 2, &end)
            StickerZip.putLE(0, 2, &end)
            StickerZip.putLE(UInt64(records.count), 2, &end)
            StickerZip.putLE(UInt64(records.count), 2, &end)
            StickerZip.putLE(UInt64(directory.count), 4, &end)
            StickerZip.putLE(directoryStart, 4, &end)
            StickerZip.putLE(0, 2, &end)
            try write(Data(end))
            finished = true
            do {
                try handle.synchronize()
                try handle.close()
            } catch {
                throw ZipError.io
            }
        }

        private func write(_ data: Data) throws {
            do {
                try handle.write(contentsOf: data)
            } catch {
                throw ZipError.io
            }
            offset += UInt64(data.count)
        }
    }
}
