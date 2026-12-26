//
//  StickerLibraryTests.swift
//  MonalXMPPUnitTests
//
//  isaCloud: the index of the sticker library is never written over when it could not be read, and it is rebuilt from the pictures.
//

import Foundation
import Testing

struct StickerLibraryTests {

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("isacloud-sticker-tests-\(UUID().uuidString)", isDirectory: true)
    private var index: URL { folder.appendingPathComponent("index.json") }

    private func png(_ text: String) -> Data {
        return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(text.utf8)
    }

    private func gif(_ text: String) -> Data {
        return Data("GIF89a\(text)".utf8)
    }

    private func cleanUp() {
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: index.path)
        try? FileManager.default.removeItem(at: folder)
    }

    @Test("a new library is empty, and what it keeps is there the next time")
    func keepsStickers() throws {
        defer { cleanUp() }
        let library = StickerLibrary(folder: folder)
        #expect(library.all.isEmpty)
        let first = try #require(library.add(data: png("a")))
        let second = try #require(library.add(data: gif("b")))
        #expect(library.add(data: png("a"))?.id == first.id)
        library.toggleFavorite(second.id)
        let again = StickerLibrary(folder: folder)
        #expect(again.all.count == 2)
        #expect(again.favorites.map { $0.id } == [second.id])
        #expect(again.favorites.first?.isAnimated == true)
    }

    @Test("an index that cannot be read is not written over, and it is read again later")
    func unreadableIndex() throws {
        defer { cleanUp() }
        let before = try #require(StickerLibrary(folder: folder).add(data: png("a")))
        let saved = try Data(contentsOf: index)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: index.path)
        let library = StickerLibrary(folder: folder)
        #expect(library.all.isEmpty)
        #expect(library.loadIfNeeded() == false)
        #expect(library.add(data: png("b")) == nil)
        library.toggleFavorite(before.id)
        library.delete(before.id)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: index.path)
        #expect(try Data(contentsOf: index) == saved)
        #expect(library.loadIfNeeded())
        #expect(library.all.map { $0.id } == [before.id])
        #expect(library.add(data: png("b")) != nil)
        #expect(StickerLibrary(folder: folder).all.count == 2)
    }

    @Test("a damaged index is kept aside and the library comes back from the pictures")
    func damagedIndex() throws {
        defer { cleanUp() }
        let library = StickerLibrary(folder: folder)
        let ids = Set([library.add(data: png("a")), library.add(data: gif("b"))].compactMap { $0?.id })
        let broken = Data("[{\"id\":".utf8)
        try broken.write(to: index)
        let rebuilt = StickerLibrary(folder: folder)
        #expect(Set(rebuilt.all.map { $0.id }) == ids)
        #expect(rebuilt.all.filter { $0.isAnimated }.count == 1)
        #expect(try Data(contentsOf: folder.appendingPathComponent("index.json.corrupt")) == broken)
        #expect(StickerLibrary(folder: folder).all.count == 2)
    }

    @Test("pictures left out of a valid index come back once, and what is not a picture stays out")
    func picturesOutsideTheIndex() throws {
        defer { cleanUp() }
        let library = StickerLibrary(folder: folder)
        let kept = try #require(library.add(data: png("a")))
        library.toggleFavorite(kept.id)
        try png("lost").write(to: folder.appendingPathComponent("lost.png"))
        try gif("wrong name").write(to: folder.appendingPathComponent("wrong.png"))
        try png("a").write(to: folder.appendingPathComponent("copy.png"))
        try Data("text".utf8).write(to: folder.appendingPathComponent("text.png"))
        let again = StickerLibrary(folder: folder)
        #expect(Set(again.all.map { $0.id }) == [kept.id, "lost", "wrong"])
        #expect(again.favorites.map { $0.id } == [kept.id])
        #expect(again.all.first { $0.id == "wrong" }?.url.lastPathComponent == "wrong.gif")
        #expect(again.all.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) })
    }

    @Test("a deleted sticker does not come back, and a missing picture leaves the index")
    func deletedStickers() throws {
        defer { cleanUp() }
        let library = StickerLibrary(folder: folder)
        let first = try #require(library.add(data: png("a")))
        let second = try #require(library.add(data: png("b")))
        library.delete(first.id)
        try FileManager.default.removeItem(at: second.url)
        #expect(StickerLibrary(folder: folder).all.isEmpty)
    }
}
