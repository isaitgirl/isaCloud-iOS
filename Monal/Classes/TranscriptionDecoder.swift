//
//  TranscriptionDecoder.swift
//  Monal
//
//  isaCloud: decodes an audio file into 16 kHz mono Float32 PCM for the Whisper engine.
//  Reads in blocks, never loads the whole file in its original format. Does not activate
//  AVAudioSession and does not trim silence (that belongs to PcmSignal).
//

import AVFoundation
import Foundation
import monalxmpp

enum TranscriptionDecoder {
    /// isaCloud: input block size, in frames of the source file.
    private static let inputFrames: AVAudioFrameCount = 65_536
    /// isaCloud: output block size, in frames at 16 kHz.
    private static let outputFrames: AVAudioFrameCount = 16_384

    /// Decodes `url` to 16 kHz mono Float32 samples.
    /// - Parameter mimeType: optional MIME type, used only if AVAudioFile cannot open the file.
    /// - Throws: `TranscriptionError.tooLong` above the duration limit, `.unreadable` when the file
    ///   cannot be read, `.noSpeech` when nothing is decoded.
    static func decode(url: URL, mimeType: String? = nil) throws -> [Float] {
        let maxSamples = Int(TranscriptionRules.maxSeconds * TranscriptionRules.sampleRate)

        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            // isaCloud: AVAudioFile opens m4a and Ogg/Opus even with unknown extensions. The
            // asset path is only a fallback, and only when the caller tells us the MIME type.
            guard let mimeType, !mimeType.isEmpty else {
                throw TranscriptionError.unreadable
            }
            return try decodeWithAssetReader(url: url, mimeType: mimeType, maxSamples: maxSamples)
        }

        let sourceRate = file.processingFormat.sampleRate
        guard sourceRate > 0 else {
            throw TranscriptionError.unreadable
        }
        if file.length <= 0 {
            throw TranscriptionError.noSpeech
        }
        // isaCloud: refuse before decoding, so a long file costs nothing.
        if Double(file.length) / sourceRate > TranscriptionRules.maxSeconds {
            throw TranscriptionError.tooLong
        }

        guard let target = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: TranscriptionRules.sampleRate,
                channels: 1,
                interleaved: false),
              let converter = AVAudioConverter(from: file.processingFormat, to: target) else {
            throw TranscriptionError.unreadable
        }

        let samples = try convert(file: file, converter: converter, target: target, maxSamples: maxSamples)
        if samples.isEmpty {
            throw TranscriptionError.noSpeech
        }
        return samples
    }

    /// Streams the file through the converter. The input block feeds one source block at a time, and
    /// the converter's end-of-stream status flushes its tail, so the last samples are not lost.
    private static func convert(file: AVAudioFile,
                                converter: AVAudioConverter,
                                target: AVAudioFormat,
                                maxSamples: Int) throws -> [Float] {
        guard let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: inputFrames),
              let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: outputFrames) else {
            throw TranscriptionError.failed
        }

        var samples: [Float] = []
        var inputFinished = false
        var readFailed = false

        loop: while true {
            output.frameLength = 0
            var conversionError: NSError?
            let status = converter.convert(to: output, error: &conversionError) { _, outStatus in
                if inputFinished {
                    outStatus.pointee = .endOfStream
                    return nil
                }
                // isaCloud: AVAudioFile.read(into:) throws at end of file instead of returning zero
                // frames, so the end is checked by position first. A throw before the end is a real
                // read failure.
                if file.framePosition >= file.length {
                    inputFinished = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
                do {
                    try file.read(into: input)
                } catch {
                    readFailed = true
                    inputFinished = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
                if input.frameLength == 0 {
                    inputFinished = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
                outStatus.pointee = .haveData
                return input
            }

            let frames = Int(output.frameLength)
            if frames > 0, let channel = output.floatChannelData?[0] {
                samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: frames))
            }
            if samples.count > maxSamples {
                throw TranscriptionError.tooLong
            }

            switch status {
            case .haveData, .inputRanDry:
                continue loop
            case .endOfStream:
                break loop
            case .error:
                throw TranscriptionError.unreadable
            @unknown default:
                throw TranscriptionError.unreadable
            }
        }

        if readFailed {
            throw TranscriptionError.unreadable
        }
        return samples
    }

    /// Fallback for files AVAudioFile refuses: AVURLAsset with the caller's MIME type, read as
    /// 16 kHz mono Float32 through AVAssetReader.
    private static func decodeWithAssetReader(url: URL, mimeType: String, maxSamples: Int) throws -> [Float] {
        let asset = AVURLAsset(url: url, options: [AVURLAssetOverrideMIMETypeKey: mimeType])
        guard let track = asset.tracks(withMediaType: .audio).first else {
            throw TranscriptionError.unreadable
        }
        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw TranscriptionError.unreadable
        }

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: TranscriptionRules.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        guard reader.canAdd(output) else {
            throw TranscriptionError.unreadable
        }
        reader.add(output)
        guard reader.startReading() else {
            throw TranscriptionError.unreadable
        }

        var samples: [Float] = []
        while let sampleBuffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else {
                continue
            }
            var length = 0
            var pointer: UnsafeMutablePointer<CChar>?
            let status = CMBlockBufferGetDataPointer(block,
                                                     atOffset: 0,
                                                     lengthAtOffsetOut: nil,
                                                     totalLengthOut: &length,
                                                     dataPointerOut: &pointer)
            guard status == kCMBlockBufferNoErr, let bytes = pointer else {
                continue
            }
            let count = length / MemoryLayout<Float>.size
            let raw = UnsafeRawPointer(bytes)
            for index in 0..<count {
                samples.append(raw.loadUnaligned(fromByteOffset: index * MemoryLayout<Float>.size, as: Float.self))
            }
            if samples.count > maxSamples {
                reader.cancelReading()
                throw TranscriptionError.tooLong
            }
        }

        if reader.status == .failed {
            throw TranscriptionError.unreadable
        }
        if samples.isEmpty {
            throw TranscriptionError.noSpeech
        }
        return samples
    }
}
