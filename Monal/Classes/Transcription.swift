//
//  Transcription.swift
//  monalxmpp
//
//  isaCloud: local transcription of audio messages. This file has the fixed catalog of the models, the pure rules
//  (language, what is audio, duration text, threads) and the signal helpers (silence and speech) on 16 kHz mono samples.
//  No whisper.cpp here: the engine lives in the app.
//

import Foundation
import CryptoKit

// isaCloud: the models are immutable files, so the name, the size and the SHA-256 are fixed in the binary
public enum TranscriptionModel: String, CaseIterable, Sendable {
    case base
    case small

    public var fileName: String {
        switch self {
        case .base: return "ggml-base-q5_1.bin"
        case .small: return "ggml-small-q5_1.bin"
        }
    }

    public var byteCount: Int64 {
        switch self {
        case .base: return 59707625
        case .small: return 190085487
        }
    }

    public var sha256: String {
        switch self {
        case .base: return "422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898"
        case .small: return "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb"
        }
    }

    public func downloadURL(base: URL = TranscriptionModel.defaultBaseURL) -> URL {
        return base.appendingPathComponent(fileName)
    }

    public static let defaultBaseURL = URL(string: "https://isacloud.com.br/install/models/")!

    // isaCloud: https only, on the isaCloud host; plain http is accepted only for loopback (a development build)
    public static func isAllowedBaseURL(_ url: URL, allowLoopback: Bool) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else {
            return false
        }
        if scheme == "https" {
            return host == "isacloud.com.br"
        }
        if allowLoopback && scheme == "http" {
            return host == "localhost" || host == "127.0.0.1"
        }
        return false
    }
}

public enum TranscriptionError: Error, Equatable, Sendable {
    case failed
    case noSpeech
    case tooLong
    case unreadable
    case modelUnavailable
    case cancelled
}

public enum TranscriptionRules {
    public static let maxSeconds: Double = 600
    public static let sampleRate: Double = 16000

    // isaCloud: Portuguese of any region (pt, pt-BR, pt-PT) is "pt"; everything else lets Whisper detect the language
    public static func language(for locale: Locale) -> String {
        if locale.language.languageCode?.identifier == "pt" {
            return "pt"
        }
        return "auto"
    }

    private static let audioExtensions: Set<String> = ["m4a", "aac", "mp3", "oga", "ogg", "opus", "wav", "caf", "flac", "amr"]

    // isaCloud: audio/* is audio; a missing or generic type (some servers send octet-stream) is decided by the extension
    public static func isAudio(mimeType: String?, fileExtension: String?) -> Bool {
        let mime = mimeType?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        if mime.hasPrefix("audio/") {
            return true
        }
        if !mime.isEmpty && mime != "application/octet-stream" {
            return false
        }
        let ext = fileExtension?.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased() ?? ""
        return audioExtensions.contains(ext)
    }

    // isaCloud: "7,9 s" under a minute (separator of the locale), "1 min 05 s" from a minute on.
    // Rounding is done in tenths before the choice of the format, so 59,96 s never shows as "60,0 s".
    public static func formattedDuration(milliseconds: Int, locale: Locale) -> String? {
        if milliseconds <= 0 {
            return nil
        }
        if milliseconds < 59950 {
            let tenths = (milliseconds + 50) / 100
            let formatter = NumberFormatter()
            formatter.locale = locale
            formatter.numberStyle = .decimal
            formatter.minimumFractionDigits = 1
            formatter.maximumFractionDigits = 1
            let number = formatter.string(from: NSNumber(value: Double(tenths) / 10.0)) ?? "\(tenths / 10).\(tenths % 10)"
            return "\(number) s"
        }
        let seconds = (milliseconds + 500) / 1000
        return String(format: "%ld min %02ld s", seconds / 60, seconds % 60)
    }

    public static func threadCount(processors: Int) -> Int {
        return max(1, min(4, processors))
    }
}

// isaCloud: silence and speech on mono float samples at 16 kHz. Same thresholds as the PcmSignal of the Android app.
public enum PcmSignal {
    private static let sampleRate = 16000
    private static let frameMs = 20
    private static let frameSamples = sampleRate * frameMs / 1000
    private static let trimMarginMs = 200
    private static let trimMarginSamples = sampleRate * trimMarginMs / 1000
    private static let minSpeechMs = 300
    private static let minSpeechFrames = minSpeechMs / frameMs
    private static let speechRmsThreshold: Double = 0.008

    // isaCloud: keeps up to 200 ms before and after the speech; returns empty when there is no frame above the threshold
    public static func trimSilence(_ samples: [Float]) -> [Float] {
        if samples.isEmpty {
            return []
        }
        var firstFrame = -1
        var lastFrame = -1
        var frameIndex = 0
        var start = 0
        while start < samples.count {
            let length = min(frameSamples, samples.count - start)
            if rms(samples, from: start, toExclusive: start + length) >= speechRmsThreshold {
                if firstFrame < 0 {
                    firstFrame = frameIndex
                }
                lastFrame = frameIndex
            }
            start += frameSamples
            frameIndex += 1
        }
        if firstFrame < 0 {
            return []
        }
        let begin = max(0, firstFrame * frameSamples - trimMarginSamples)
        let end = min(samples.count, (lastFrame + 1) * frameSamples + trimMarginSamples)
        if end <= begin {
            return []
        }
        return Array(samples[begin..<end])
    }

    // isaCloud: true when at least 300 ms of frames are above the threshold
    public static func hasSpeech(_ samples: [Float]) -> Bool {
        if samples.isEmpty {
            return false
        }
        var speechFrames = 0
        var start = 0
        while start < samples.count {
            let length = min(frameSamples, samples.count - start)
            if rms(samples, from: start, toExclusive: start + length) >= speechRmsThreshold {
                speechFrames += 1
                if speechFrames >= minSpeechFrames {
                    return true
                }
            }
            start += frameSamples
        }
        return false
    }

    // isaCloud: RMS of [from, toExclusive); 0 for an invalid interval; non-finite samples count as silence
    private static func rms(_ samples: [Float], from: Int, toExclusive: Int) -> Double {
        if from < 0 || toExclusive > samples.count || toExclusive <= from {
            return 0
        }
        var sum: Double = 0
        for i in from..<toExclusive where samples[i].isFinite {
            sum += Double(samples[i]) * Double(samples[i])
        }
        return (sum / Double(toExclusive - from)).squareRoot()
    }
}

// isaCloud: checks a downloaded model file: exact size, then SHA-256 read in 1 MiB blocks (the file can be 190 MB)
public enum TranscriptionModelFile {
    private static let blockSize = 1024 * 1024

    public static func isValid(at url: URL, byteCount: Int64, sha256: String) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber,
              size.int64Value == byteCount,
              let handle = try? FileHandle(forReadingFrom: url) else {
            return false
        }
        defer {
            try? handle.close()
        }
        var hasher = SHA256()
        while true {
            // isaCloud: nil at the end of the file (not an error). A read that fails in the middle gives another hash, so it is refused too
            let block = (try? handle.read(upToCount: blockSize)) ?? Data()
            if block.isEmpty {
                break
            }
            hasher.update(data: block)
        }
        let hex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return hex == sha256.lowercased()
    }
}
