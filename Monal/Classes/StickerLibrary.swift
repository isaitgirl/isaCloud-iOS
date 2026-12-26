//
//  StickerLibrary.swift
//  Monal
//
//  isaCloud: the library of stickers (figurinhas) of the device: the pictures and their index. The screens are in Stickers.swift.
//

import CryptoKit
import Foundation
import UIKit
import monalxmpp

/// isaCloud: one sticker of the library. `url` is its file: a PNG (512x512, transparent where there is no picture) or an animated GIF.
struct Sticker: Identifiable, Equatable {
    let id: String
    let created: Date
    let lastUsed: Date
    let favorite: Bool
    let sha256: String
    let url: URL
    /// true for an animated GIF sticker (see StickerLibrary.add(data:))
    let isAnimated: Bool
}

/// isaCloud: what index.json keeps for one sticker (its picture is `<id>.png`, or `<id>.gif` next to the index)
private struct StickerEntry: Codable {
    let id: String
    var created: Date
    var lastUsed: Date
    var favorite: Bool
    let sha256: String
    /// nil for a PNG, "gif" for an animated GIF. Indexes saved before GIF stickers have no field, so they are PNGs.
    var format: String? = nil
}

/// isaCloud: the stickers the person made, kept in `<app group>/stickers/`: one `<id>.png` or `<id>.gif` per sticker and an `index.json` with the
/// creation date, the last use, the favorite flag and the hash (so the same picture is not kept twice). The index is written atomically.
/// An entry whose picture is gone is dropped, and a picture that is not in the index comes back to the library.
/// An index that cannot be read now (the device was not unlocked yet) is never written over: it is read again later. A damaged one is
/// kept as `index.json.corrupt`, and the library is rebuilt from the pictures (without the favorites).
final class StickerLibrary: ObservableObject {
    static let shared = StickerLibrary()

    /// the stickers in no particular order (see `all`)
    @Published private var entries: [StickerEntry] = []
    private let folder: URL
    /// false while the index exists but could not be read: nothing may be saved then, or the stickers in it would be lost
    private var isLoaded = false
    private var unlockObserver: NSObjectProtocol?

    /// the same limit of the Android app
    static let maxFileBytes = 16 * 1024 * 1024

    private var indexURL: URL {
        return folder.appendingPathComponent("index.json")
    }

    private convenience init() {
        self.init(folder: HelperTools.getContainerURL(forPathComponents: ["stickers"]))
    }

    /// the tests use a temporary folder; the app uses `shared`
    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        load()
        unlockObserver = NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main) { [weak self] _ in
            self?.loadIfNeeded()
        }
    }

    deinit {
        if let unlockObserver {
            NotificationCenter.default.removeObserver(unlockObserver)
        }
    }

    /// reads the index again if it could not be read before; false when it still cannot be read
    @discardableResult
    func loadIfNeeded() -> Bool {
        if !isLoaded {
            load()
        }
        return isLoaded
    }

    /// all stickers, the last used first (then the newest)
    var all: [Sticker] {
        return entries
            .sorted { ($0.lastUsed, $0.created) > ($1.lastUsed, $1.created) }
            .map { sticker(for: $0) }
    }

    /// the favorite stickers, in the order of `all`
    var favorites: [Sticker] {
        return all.filter { $0.favorite }
    }

    /// keeps a PNG in the library (the sticker editor makes PNGs); see add(data:)
    @discardableResult
    func add(pngData: Data) -> Sticker? {
        return add(data: pngData)
    }

    /// keeps a PNG or an animated GIF in the library. The format is read from the bytes (GIF8 or the PNG signature), not from a name,
    /// so a GIF saved from a chat is kept as a GIF. nil for any other data. A picture already there (same hash) is not kept twice: its
    /// sticker comes back instead.
    @discardableResult
    func add(data: Data) -> Sticker? {
        guard let format = StickerLibrary.format(of: data) else {
            DDLogError("Stickers: the data is neither a PNG nor a GIF")
            return nil
        }
        guard loadIfNeeded() else {
            DDLogError("Stickers: the index cannot be read now, the picture was not kept")
            return nil
        }
        let hash = StickerLibrary.sha256Hex(data)
        if let existing = entries.first(where: { $0.sha256 == hash }) {
            return sticker(for: existing)
        }
        let id = UUID().uuidString
        // a PNG keeps no format (nil), so an index read by the builds before GIF stickers stays valid
        let stored: String? = format == "gif" ? "gif" : nil
        do {
            try data.write(to: fileURL(for: id, format: stored), options: .atomic)
        } catch {
            DDLogError("Stickers: could not write the picture: \(error)")
            return nil
        }
        let now = Date()
        let entry = StickerEntry(id: id, created: now, lastUsed: now, favorite: false, sha256: hash, format: stored)
        entries.append(entry)
        save()
        return sticker(for: entry)
    }

    static func sha256Hex(_ data: Data) -> String {
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// the format of a picture from its first bytes: "gif" for GIF8, "png" for the PNG signature, nil for anything else
    static func format(of data: Data) -> String? {
        if data.starts(with: [0x47, 0x49, 0x46, 0x38]) {
            return "gif"
        }
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            return "png"
        }
        return nil
    }

    func toggleFavorite(_ id: String) {
        mutate(id) { $0.favorite.toggle() }
    }

    /// a sticker that was sent goes to the top of `all`
    func markUsed(_ id: String) {
        mutate(id) { $0.lastUsed = Date() }
    }

    func delete(_ id: String) {
        guard let entry = entries.first(where: { $0.id == id }) else {
            return
        }
        try? FileManager.default.removeItem(at: fileURL(for: id, format: entry.format))
        entries.removeAll { $0.id == id }
        save()
    }

    func url(of sticker: Sticker) -> URL {
        return sticker.url
    }

    private func mutate(_ id: String, _ change: (inout StickerEntry) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            return
        }
        change(&entries[index])
        save()
    }

    private func sticker(for entry: StickerEntry) -> Sticker {
        return Sticker(id: entry.id, created: entry.created, lastUsed: entry.lastUsed, favorite: entry.favorite, sha256: entry.sha256,
                       url: fileURL(for: entry.id, format: entry.format), isAnimated: entry.format == "gif")
    }

    /// the file of a sticker: `<id>.gif` for an animated GIF, `<id>.png` otherwise (a nil format is a PNG)
    private func fileURL(for id: String, format: String?) -> URL {
        return folder.appendingPathComponent("\(id).\(format ?? "png")")
    }

    private func load() {
        var loaded: [StickerEntry] = []
        var changed = false
        do {
            let data = try Data(contentsOf: indexURL)
            do {
                loaded = try JSONDecoder().decode([StickerEntry].self, from: data)
            } catch {
                DDLogError("Stickers: the index is damaged, rebuilding it from the pictures: \(error)")
                guard keepDamagedIndex() else {
                    return
                }
                changed = true
            }
        } catch CocoaError.fileReadNoSuchFile {
            //no index: a new library, or one whose index was lost
        } catch {
            DDLogError("Stickers: the index cannot be read now, trying again later: \(error)")
            return
        }
        let count = loaded.count
        //a sticker whose picture is gone is dropped from the index
        loaded.removeAll { !FileManager.default.fileExists(atPath: fileURL(for: $0.id, format: $0.format).path) }
        let recovered = picturesOutsideIndex(loaded)
        if !recovered.isEmpty {
            DDLogWarn("Stickers: \(recovered.count) pictures were not in the index and came back to the library")
        }
        changed = changed || loaded.count != count || !recovered.isEmpty
        entries = loaded + recovered
        isLoaded = true
        if changed {
            save()
        }
    }

    /// moves a damaged index aside; false when that fails, and then nothing may be written over it
    private func keepDamagedIndex() -> Bool {
        let kept = folder.appendingPathComponent("index.json.corrupt")
        try? FileManager.default.removeItem(at: kept)
        do {
            try FileManager.default.moveItem(at: indexURL, to: kept)
            return true
        } catch {
            DDLogError("Stickers: could not keep the damaged index: \(error)")
            return false
        }
    }

    /// entries for the pictures of the folder that the index does not have (it was lost, or the app ended between the picture and the index).
    /// The dates come from the file, and the favorite is lost. The same picture is not taken twice.
    private func picturesOutsideIndex(_ known: [StickerEntry]) -> [StickerEntry] {
        let keys: [URLResourceKey] = [.creationDateKey, .contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else {
            return []
        }
        var ids = Set(known.map { $0.id })
        var hashes = Set(known.map { $0.sha256 })
        var found: [StickerEntry] = []
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where ["png", "gif"].contains(file.pathExtension) {
            let id = file.deletingPathExtension().lastPathComponent
            guard !ids.contains(id), id.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil,
                  let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                  let size = values.fileSize, size <= StickerLibrary.maxFileBytes,
                  let data = try? Data(contentsOf: file), let format = StickerLibrary.format(of: data) else {
                continue
            }
            let hash = StickerLibrary.sha256Hex(data)
            guard !hashes.contains(hash) else {
                continue
            }
            let stored: String? = format == "gif" ? "gif" : nil
            let target = fileURL(for: id, format: stored)
            //the bytes decide the name: a GIF once saved as .png would not be found
            if target.lastPathComponent != file.lastPathComponent {
                do {
                    try FileManager.default.moveItem(at: file, to: target)
                } catch {
                    DDLogError("Stickers: could not rename a picture: \(error)")
                    continue
                }
            }
            let modified = values.contentModificationDate ?? Date()
            let created = min(values.creationDate ?? modified, modified)
            ids.insert(id)
            hashes.insert(hash)
            found.append(StickerEntry(id: id, created: created, lastUsed: modified, favorite: false, sha256: hash, format: stored))
        }
        return found
    }

    /// false when the index could not be written (the library then still has the change in memory: see importEntries)
    @discardableResult
    private func save() -> Bool {
        do {
            let data = try JSONEncoder().encode(entries)
            try data.write(to: indexURL, options: .atomic)
            return true
        } catch {
            DDLogError("Stickers: could not write the index: \(error)")
            return false
        }
    }
}

/// isaCloud: one picture of a file to import, with the id it gets in the library (see StickerLibrary.importEntries)
fileprivate struct ImportJob: Sendable {
    let source: URL
    let sha256: String
    /// "png" or "gif", the extension of the picture in the library
    let format: String
    let id: String
    let created: Date
    let lastUsed: Date
    let favorite: Bool
}

extension StickerLibrary {

    /// isaCloud: adds the stickers of a file that was inspected (StickerArchive.inspect) and that are not in the library yet. A picture already
    /// there (same SHA-256) is not changed: its favorite and dates stay. The id of a sticker is kept when nothing uses it, otherwise a new one is
    /// made. The pictures are read and written off the main thread; the index is saved once. nil when the library cannot be read now or its index
    /// cannot be written, and then nothing is kept.
    @MainActor
    func importEntries(_ selected: [StickerArchive.Entry]) async -> StickerArchive.ImportResult? {
        guard loadIfNeeded() else {
            return nil
        }
        var result = StickerArchive.ImportResult(imported: 0, alreadyThere: 0, invalid: 0)
        var known = Set(entries.map { $0.sha256 })
        var reserved = Set<String>()
        var jobs: [ImportJob] = []
        for entry in selected {
            guard !known.contains(entry.sha256) else {
                result.alreadyThere += 1
                continue
            }
            known.insert(entry.sha256)
            let id = freeID(preferred: entry.stickerID, reserved: &reserved)
            jobs.append(ImportJob(source: entry.url, sha256: entry.sha256, format: entry.format, id: id, created: entry.created,
                                  lastUsed: entry.lastUsed, favorite: entry.favorite))
        }
        let folder = self.folder
        let copied: [Bool] = await Task.detached(priority: .userInitiated) { () -> [Bool] in
            return jobs.map { StickerLibrary.copyPicture($0, into: folder) }
        }.value
        var written: [URL] = []
        var added = Set<String>()
        for (job, ok) in zip(jobs, copied) {
            let target = folder.appendingPathComponent("\(job.id).\(job.format)")
            guard ok else {
                result.invalid += 1
                continue
            }
            //the same picture may have come into the library while the file was being copied
            guard !entries.contains(where: { $0.sha256 == job.sha256 }) else {
                try? FileManager.default.removeItem(at: target)
                result.alreadyThere += 1
                continue
            }
            let stored: String? = job.format == "gif" ? "gif" : nil
            entries.append(StickerEntry(id: job.id, created: job.created, lastUsed: job.lastUsed, favorite: job.favorite, sha256: job.sha256,
                                        format: stored))
            written.append(target)
            added.insert(job.id)
            result.imported += 1
        }
        guard save() else {
            //only what this import added: something else may have changed in the library while the pictures were copied
            entries.removeAll { added.contains($0.id) }
            for url in written {
                try? FileManager.default.removeItem(at: url)
            }
            return nil
        }
        return result
    }

    /// the id a sticker gets when it is imported: its own, when no sticker or picture file uses it (in any letter case) and no other sticker of
    /// the same import has it; otherwise a new UUID
    private func freeID(preferred: String, reserved: inout Set<String>) -> String {
        var candidate = preferred
        while !isFreeID(candidate, reserved: reserved) {
            candidate = UUID().uuidString
        }
        reserved.insert(candidate.lowercased())
        return candidate
    }

    private func isFreeID(_ id: String, reserved: Set<String>) -> Bool {
        let lowered = id.lowercased()
        guard !reserved.contains(lowered), !entries.contains(where: { $0.id.lowercased() == lowered }) else {
            return false
        }
        return !["png", "gif"].contains { ext in
            FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(id).\(ext)").path)
        }
    }

    /// reads the picture of a job, checks its size, format and SHA-256, and writes it into the library folder. False when anything is wrong.
    fileprivate static func copyPicture(_ job: ImportJob, into folder: URL) -> Bool {
        return autoreleasepool { () -> Bool in
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: job.source.path),
                  let size = (attributes[.size] as? NSNumber)?.intValue, size > 0, size <= maxFileBytes,
                  let data = try? Data(contentsOf: job.source), data.count == size,
                  format(of: data) == job.format, sha256Hex(data) == job.sha256 else {
                return false
            }
            do {
                try data.write(to: folder.appendingPathComponent("\(job.id).\(job.format)"), options: .atomic)
                return true
            } catch {
                DDLogError("Stickers: could not copy an imported picture: \(error)")
                return false
            }
        }
    }
}
