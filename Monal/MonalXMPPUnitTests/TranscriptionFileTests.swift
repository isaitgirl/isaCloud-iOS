//
//  TranscriptionFileTests.swift
//  MonalXMPPUnitTests
//
//  isaCloud: the checks of a downloaded model file (exact size and SHA-256) and the decoding of the audio files that go to
//  the engine (16 kHz mono). The WAV files are built at run time, so no audio is kept in the repository.
//

import CryptoKit
import Foundation
import Testing
import monalxmpp

struct TranscriptionFileTests {

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("isacloud-transcription-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func sha256Hex(_ data: Data) -> String {
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // isaCloud: a PCM WAV: 44-byte header, 16-bit signed samples, the given rate and channels
    private func wav(frames: Int, sampleRate: Int, channels: Int, amplitude: Double) -> Data {
        var samples = Data()
        for frame in 0..<frames {
            let value = Int16(amplitude * 32767 * sin(2 * Double.pi * 440 * Double(frame) / Double(sampleRate)))
            for _ in 0..<channels {
                withUnsafeBytes(of: value.littleEndian) { samples.append(contentsOf: $0) }
            }
        }
        var header = Data()
        func append32(_ value: UInt32) { withUnsafeBytes(of: value.littleEndian) { header.append(contentsOf: $0) } }
        func append16(_ value: UInt16) { withUnsafeBytes(of: value.littleEndian) { header.append(contentsOf: $0) } }
        header.append(contentsOf: Array("RIFF".utf8))
        append32(UInt32(36 + samples.count))
        header.append(contentsOf: Array("WAVE".utf8))
        header.append(contentsOf: Array("fmt ".utf8))
        append32(16)
        append16(1)
        append16(UInt16(channels))
        append32(UInt32(sampleRate))
        append32(UInt32(sampleRate * channels * 2))
        append16(UInt16(channels * 2))
        append16(16)
        header.append(contentsOf: Array("data".utf8))
        append32(UInt32(samples.count))
        return header + samples
    }

    // MARK: the model file

    @Test("a model file is valid only with its exact size and its hash")
    func modelFileChecks() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let content = Data("isaCloud model file for the tests".utf8)
        let url = folder.appendingPathComponent("model.bin")
        try content.write(to: url)
        let hash = sha256Hex(content)

        #expect(TranscriptionModelFile.isValid(at: url, byteCount: Int64(content.count), sha256: hash))
        // the hash is compared in any letter case
        #expect(TranscriptionModelFile.isValid(at: url, byteCount: Int64(content.count), sha256: hash.uppercased()))
        // a file of another size is not the model, even with the same hash
        #expect(!TranscriptionModelFile.isValid(at: url, byteCount: Int64(content.count) + 1, sha256: hash))
        // the right size with other content is not the model
        #expect(!TranscriptionModelFile.isValid(at: url, byteCount: Int64(content.count), sha256: sha256Hex(Data("other".utf8))))
        // a file that does not exist is not valid
        #expect(!TranscriptionModelFile.isValid(at: folder.appendingPathComponent("missing.bin"), byteCount: 1, sha256: hash))
    }

    @Test("the catalog hashes are 64 hexadecimal characters")
    func catalogHashFormat() {
        for model in TranscriptionModel.allCases {
            #expect(model.sha256.count == 64)
            #expect(model.sha256.allSatisfy { $0.isHexDigit })
        }
    }

    // MARK: the decoder

    @Test("a stereo 44.1 kHz WAV of one second comes out as about 16000 mono samples")
    func decodesStereoWav() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("tone.wav")
        try wav(frames: 44_100, sampleRate: 44_100, channels: 2, amplitude: 0.5).write(to: url)

        let samples = try TranscriptionDecoder.decode(url: url, mimeType: "audio/wav")
        #expect(abs(samples.count - 16_000) < 320)
        #expect(samples.allSatisfy { $0.isFinite })
    }

    @Test("a file that is not audio is unreadable")
    func garbageIsUnreadable() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("garbage.wav")
        try Data("this is not audio at all".utf8).write(to: url)

        #expect(throws: TranscriptionError.unreadable) {
            _ = try TranscriptionDecoder.decode(url: url, mimeType: nil)
        }
    }

    @Test("an empty file has no speech")
    func emptyFileHasNoSpeech() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("empty.wav")
        try Data().write(to: url)

        #expect(throws: TranscriptionError.self) {
            _ = try TranscriptionDecoder.decode(url: url, mimeType: nil)
        }
    }
}
