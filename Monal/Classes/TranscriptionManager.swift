//
//  TranscriptionManager.swift
//  Monal
//
//  isaCloud: runs one on-device transcription at a time and keeps its result in the database (DataLayer). The work runs on a
//  serial queue of its own; the state is read and changed on the main queue. When the app is frozen the engine is stopped and
//  the job waits: when the app is active again it starts again from the beginning. A result is never written while the app
//  is in the background.
//

import Foundation
import UIKit
import monalxmpp

final class TranscriptionManager {
    static let shared = TranscriptionManager()
    // isaCloud: posted on the main queue; userInfo["historyId"] is the NSNumber of the message
    static let changedNotification = Notification.Name("kIsaCloudTranscriptionChangedNotice")

    enum State: Equatable {
        case idle
        case running(Int)
        case failed(TranscriptionError)
        case done(text: String, durationMs: Int)
    }

    // isaCloud: flags of one run of the worker. Read from the engine thread, so they have their own lock
    private final class Run {
        let url: URL
        let mimeType: String?
        private let lock = NSLock()
        private var userCancelled = false
        private var frozen = false

        init(url: URL, mimeType: String?) {
            self.url = url
            self.mimeType = mimeType
        }

        var shouldStop: Bool {
            lock.lock()
            defer { lock.unlock() }
            return userCancelled || frozen
        }

        var isUserCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return userCancelled
        }

        var isFrozen: Bool {
            lock.lock()
            defer { lock.unlock() }
            return frozen
        }

        func cancelByUser() {
            lock.lock()
            userCancelled = true
            lock.unlock()
        }

        func freeze() {
            lock.lock()
            frozen = true
            lock.unlock()
        }
    }

    private final class Job {
        var historyId: NSNumber
        let url: URL
        let mimeType: String?
        let model: TranscriptionModel
        let modelURL: URL?
        var run: Run
        // isaCloud: the job waits for the app to become active again (the worker was stopped by a freeze)
        var isSuspended = false
        var lastPublish: Date? = nil

        init(historyId: NSNumber, url: URL, mimeType: String?, model: TranscriptionModel, modelURL: URL?) {
            self.historyId = historyId
            self.url = url
            self.mimeType = mimeType
            self.model = model
            self.modelURL = modelURL
            self.run = Run(url: url, mimeType: mimeType)
        }
    }

    private enum Outcome {
        case done(text: String, durationMs: Int)
        case failed(TranscriptionError)
        case cancelled
        case suspended
    }

    private struct PendingResult {
        var historyId: NSNumber
        let text: String
        let durationMs: Int
        let model: TranscriptionModel
    }

    private let worker = DispatchQueue(label: "br.com.isacloud.transcription", qos: .userInitiated)
    // isaCloud: the states of the messages, read from the database the first time (a message without transcription is kept as idle too)
    private var states: [NSNumber: State] = [:]
    private var job: Job? = nil
    private var pendingResult: PendingResult? = nil
    private var observers: [NSObjectProtocol] = []

    private init() {
        // isaCloud: the freeze notice comes on the main thread right before the suspension, so it is handled at once: a block queued for
        // later would only run after the app is back. The others can come from the receive queue, which must not wait for the main thread
        observe(kMonalWillBeFreezed) { manager, _ in manager.willFreeze() }
        observe(UIApplication.didBecomeActiveNotification.rawValue) { manager, _ in manager.didBecomeActive() }
        observe(kIsaCloudMessagesMovedNotice) { manager, notification in manager.messagesMoved(notification.userInfo) }
        // isaCloud: a deleted, retracted or cleared message is read again from the database (the cache is dropped, a running job stays)
        for name in [kMonalDeletedMessageNotice, kMonalUpdatedMessageNotice, kMonalContactHistoryCleared] {
            observe(name) { manager, _ in manager.dropCache() }
        }
    }

    // isaCloud: runs the action on the main thread: at once when the notice was posted there, queued otherwise
    private func observe(_ name: String, _ action: @escaping (TranscriptionManager, Notification) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: Notification.Name(name), object: nil, queue: nil) { [weak self] notification in
            if Thread.isMainThread {
                self.map { action($0, notification) }
            } else {
                DispatchQueue.main.async {
                    self.map { action($0, notification) }
                }
            }
        })
    }

    // MARK: queries

    func state(for historyId: NSNumber) -> State {
        if let known = states[historyId] {
            return known
        }
        var result: State = .idle
        if let row = DataLayer.sharedInstance().isaCloudTranscription(forHistoryId: historyId),
           let body = row["body"] as? String {
            let durationMs = (row["duration_ms"] as? NSNumber)?.intValue ?? 0
            result = .done(text: body, durationMs: durationMs)
        }
        states[historyId] = result
        return result
    }

    // isaCloud: true while any job is in progress (also when it waits for the app to become active)
    var isBusy: Bool {
        return job != nil
    }

    // MARK: actions

    // isaCloud: returns false when another transcription is already in progress
    @discardableResult
    func start(historyId: NSNumber, url: URL, mimeType: String?) -> Bool {
        if job != nil {
            return false
        }
        let model = TranscriptionModelManager.shared.activeModel
        let modelURL = model.flatMap { TranscriptionModelManager.shared.installedURL(for: $0) }
        guard let activeModel = model else {
            states[historyId] = .failed(.modelUnavailable)
            notify(historyId)
            return true
        }
        let started = Job(historyId: historyId, url: url, mimeType: mimeType, model: activeModel, modelURL: modelURL)
        job = started
        states[historyId] = .running(0)
        DDLogInfo("Transcription started for message \(historyId)")
        launch(started)
        notify(historyId)
        return true
    }

    // isaCloud: the user cancels: the job goes back to idle, without an error
    func cancel(historyId: NSNumber) {
        guard let current = job, current.historyId == historyId else {
            return
        }
        current.run.cancelByUser()
        if current.isSuspended {
            // isaCloud: a frozen job has no worker to report the cancel, so it ends here
            job = nil
            states[historyId] = .idle
            notify(historyId)
        }
    }

    // MARK: worker

    private func launch(_ started: Job) {
        let run = started.run
        let modelURL = started.modelURL
        let language = TranscriptionRules.language(for: Locale.current)
        let threads = TranscriptionRules.threadCount(processors: ProcessInfo.processInfo.activeProcessorCount)
        worker.async {
            let outcome = TranscriptionManager.work(run: run, modelURL: modelURL, language: language, threads: threads) { percent in
                DispatchQueue.main.async {
                    TranscriptionManager.shared.report(run: run, percent: percent)
                }
            }
            DispatchQueue.main.async {
                TranscriptionManager.shared.finish(run: run, outcome: outcome)
            }
        }
    }

    // isaCloud: runs off the main queue. Progress: 3% after the PCM, 6% after the model, then 6..100 from the engine
    private static func work(run: Run, modelURL: URL?, language: String, threads: Int, progress: @escaping (Int) -> Void) -> Outcome {
        return autoreleasepool { () -> Outcome in
            let started = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            do {
                let samples = try TranscriptionDecoder.decode(url: run.url, mimeType: run.mimeType)
                if run.shouldStop {
                    return run.isFrozen ? .suspended : .cancelled
                }
                progress(3)
                let speech = PcmSignal.trimSilence(samples)
                guard PcmSignal.hasSpeech(speech) else {
                    throw TranscriptionError.noSpeech
                }
                guard let modelURL = modelURL else {
                    throw TranscriptionError.modelUnavailable
                }
                let engine: WhisperEngine
                do {
                    engine = try WhisperEngine(modelPath: modelURL.path, threads: threads)
                } catch {
                    throw TranscriptionError.modelUnavailable
                }
                defer {
                    engine.close()
                }
                progress(6)
                let text = try engine.transcribeSamples(speech, count: speech.count, language: language, onProgress: { fraction in
                    progress(6 + Int(94 * max(0, min(1, fraction))))
                }, isCancelled: {
                    run.shouldStop
                })
                // isaCloud: the engine reports a nil result as an error (Swift imports the method as non-optional)
                let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !body.isEmpty else {
                    throw TranscriptionError.noSpeech
                }
                let elapsed = Int((clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - started) / 1_000_000)
                return .done(text: body, durationMs: elapsed)
            } catch {
                if run.isFrozen {
                    return .suspended
                }
                if run.isUserCancelled {
                    return .cancelled
                }
                if let known = error as? TranscriptionError {
                    return .failed(known)
                }
                // isaCloud: the engine reports its own domain: model missing (1), failed (2), cancelled (3)
                let nsError = error as NSError
                if nsError.domain == WhisperEngineErrorDomain {
                    switch nsError.code {
                    case WhisperEngineError.model.rawValue:
                        return .failed(.modelUnavailable)
                    case WhisperEngineError.cancelled.rawValue:
                        return run.isFrozen ? .suspended : .cancelled
                    default:
                        return .failed(.failed)
                    }
                }
                return .failed(.failed)
            }
        }
    }

    // MARK: results (main queue)

    private func report(run: Run, percent: Int) {
        guard let current = job, current.run === run, !current.isSuspended else {
            return
        }
        let id = current.historyId
        var shown = -1
        if case .running(let value)? = states[id] {
            shown = value
        }
        // isaCloud: monotonic, published only when the whole number changes and at most every 200 ms
        guard percent > shown else {
            return
        }
        let now = Date()
        if percent < 100, let last = current.lastPublish, now.timeIntervalSince(last) < 0.2 {
            return
        }
        current.lastPublish = now
        states[id] = .running(percent)
        notify(id)
    }

    private func finish(run: Run, outcome: Outcome) {
        guard let current = job, current.run === run else {
            return
        }
        let id = current.historyId
        switch outcome {
        case .suspended where !run.isUserCancelled:
            // isaCloud: stopped by the freeze; the job keeps running and starts again when the app is active
            current.isSuspended = true
            DDLogInfo("Transcription of message \(id) waits for the app to become active")
            // isaCloud: the app may be active again already (the worker took longer to stop than the user to come back): no other notice comes
            if UIApplication.shared.applicationState == .active {
                resume()
            }
            return
        case .cancelled, .suspended:
            job = nil
            states[id] = .idle
            DDLogInfo("Transcription of message \(id) cancelled")
        case .failed(let error):
            job = nil
            states[id] = .failed(error)
            DDLogInfo("Transcription of message \(id) failed: \(error)")
        case .done(let text, let durationMs):
            job = nil
            pendingResult = PendingResult(historyId: id, text: text, durationMs: durationMs, model: current.model)
            states[id] = .done(text: text, durationMs: durationMs)
            DDLogInfo("Transcription of message \(id) done in \(durationMs) ms")
            flushPending()
        }
        notify(id)
    }

    // isaCloud: the freeze stops the engine; the job is marked as suspended and keeps the running state
    private func willFreeze() {
        guard let current = job, !current.isSuspended else {
            return
        }
        current.run.freeze()
        DDLogInfo("Transcription of message \(current.historyId) stopped by the freeze")
    }

    private func didBecomeActive() {
        flushPending()
        resume()
    }

    private func resume() {
        guard let current = job, current.isSuspended else {
            return
        }
        // isaCloud: the same job, from the beginning
        current.isSuspended = false
        current.lastPublish = nil
        current.run = Run(url: current.url, mimeType: current.mimeType)
        states[current.historyId] = .running(0)
        launch(current)
        notify(current.historyId)
    }

    // isaCloud: a finished result is written only when the app is really in the foreground
    private func flushPending() {
        guard let pending = pendingResult else {
            return
        }
        guard UIApplication.shared.applicationState == .active, !HelperTools.isAppSuspended() else {
            return
        }
        pendingResult = nil
        let saved = DataLayer.sharedInstance().isaCloudSaveTranscription(pending.text, model: pending.model.rawValue, durationMs: NSNumber(value: pending.durationMs), forHistoryId: pending.historyId)
        if saved {
            states[pending.historyId] = .done(text: pending.text, durationMs: pending.durationMs)
        } else {
            // isaCloud: the message was deleted or retracted meanwhile: the result is discarded without an error
            states[pending.historyId] = .idle
        }
        notify(pending.historyId)
    }

    // isaCloud: the ids change when a gap fill moves the messages (same order in oldIds and newIds)
    private func messagesMoved(_ userInfo: [AnyHashable: Any]?) {
        guard let oldIds = userInfo?["oldIds"] as? [NSNumber], let newIds = userInfo?["newIds"] as? [NSNumber], oldIds.count == newIds.count else {
            return
        }
        var moved: [NSNumber: NSNumber] = [:]
        for (old, new) in zip(oldIds, newIds) {
            moved[old] = new
        }
        // isaCloud: in two steps, because a new id can be the old id of another message
        let known = moved.compactMap { old, new in states[old].map { (new, $0) } }
        for old in moved.keys {
            states[old] = nil
        }
        for (new, state) in known {
            states[new] = state
        }
        if var pending = pendingResult, let new = moved[pending.historyId] {
            pending.historyId = new
            pendingResult = pending
        }
        if let current = job, let new = moved[current.historyId] {
            current.historyId = new
            notify(new)
        }
    }

    // isaCloud: the states that come from the database are read again; what is only in memory stays (a running job, an error, a result not saved yet)
    private func dropCache() {
        states = states.filter { id, state in
            switch state {
            case .running, .failed:
                return true
            case .idle, .done:
                return id == pendingResult?.historyId
            }
        }
    }

    private func notify(_ historyId: NSNumber) {
        NotificationCenter.default.post(name: TranscriptionManager.changedNotification, object: nil, userInfo: ["historyId": historyId])
    }
}
