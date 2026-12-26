//
//  TranscriptionModelManager.swift
//  Monal
//
//  isaCloud: downloads and keeps the Whisper models of the on-device transcription. The files live in the app group
//  (out of the backups). A model is usable only with its exact size and SHA-256 (checked when it is downloaded). The download
//  runs in a background URLSession of its own (kIsaCloudTranscriptionURLSessionIdentifier), so it goes on while the app is
//  suspended. The state is published on the main queue; the file work runs on the queue of the session delegate.
//

import Combine
import Foundation
import monalxmpp

@objc public final class TranscriptionModelManager: NSObject, ObservableObject {
    @objc public static let shared = TranscriptionModelManager()

    enum ModelState: Equatable {
        case notDownloaded
        case downloading(Int)
        case downloaded
        case active
        case failed
    }

    // isaCloud: published on the main queue only
    @Published private(set) var states: [TranscriptionModel: ModelState] = [:]
    @Published private(set) var activeModel: TranscriptionModel? = nil

    private static let folderName = "whisper-models"
    private static let preferenceKey = "isaCloudTranscriptionModel"

    // isaCloud: the same app group as the file transfers (kAppGroup is a macro with an expression, so Swift reads the same Info.plist key)
    private static var appGroupIdentifier: String {
        return (Bundle.main.object(forInfoDictionaryKey: "IsaCloudAppGroup") as? String) ?? "group.br.com.isacloud.messenger"
    }

    private let delegateQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "br.com.isacloud.transcription-models"
        return queue
    }()
    private var session: URLSession!
    // isaCloud: main queue only. The task of each model that is downloading now
    private var tasks: [TranscriptionModel: URLSessionDownloadTask] = [:]
    // isaCloud: main queue only. Kept apart from the completion handler of the file transfers
    private var backgroundCompletionHandler: (() -> Void)? = nil
    // isaCloud: main queue only. The tasks the user cancelled: a file that arrives late from one of them is not kept
    private var cancelledTasks: Set<Int> = []

    private override init() {
        super.init()
        let configuration = URLSessionConfiguration.background(withIdentifier: kIsaCloudTranscriptionURLSessionIdentifier)
        if HelperTools.defaultsDB().bool(forKey: "useDnssecForAllConnections") {
            configuration.requiresDNSSECValidation = true
        }
        configuration.httpAdditionalHeaders = ["User-Agent": HelperTools.appBuildVersionInfo(for: MLVersionType.userAgent)]
        configuration.sessionSendsLaunchEvents = true
        configuration.sharedContainerIdentifier = Self.appGroupIdentifier
        configuration.isDiscretionary = false
        // isaCloud: before the session exists: a download that finished while the app was closed is delivered as soon as it does, and the
        // cleaning must not take its file
        prepareFolder()
        removeLeftovers()
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
        activeModel = resolveActiveModel()
        refreshStates()
        // isaCloud: a download that went on while the app was not running comes back as downloading (never two downloads of one model)
        session.getAllTasks { [weak self] running in
            DispatchQueue.main.async {
                self?.reattach(running)
            }
        }
    }

    // MARK: files

    // isaCloud: the folder is created out of the backups and with the file protection before anything is written in it
    @discardableResult
    private func prepareFolder() -> URL? {
        // isaCloud: the app group container can be missing (the .dev build without app groups uses its own folder, see HelperTools)
        let container: URL? = HelperTools.getContainerURL(forPathComponents: [Self.folderName])
        guard var folder = container else {
            return nil
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            DDLogError("Transcription models: could not create the folder: \(error.localizedDescription)")
            return nil
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: folder.path)
        return folder
    }

    private func finalURL(_ model: TranscriptionModel) -> URL? {
        return HelperTools.getContainerURL(forPathComponents: [Self.folderName, model.fileName])
    }

    private func partURL(_ model: TranscriptionModel) -> URL? {
        return HelperTools.getContainerURL(forPathComponents: [Self.folderName, model.fileName + ".part"])
    }

    // isaCloud: the model is installed only with its exact size (the hash was checked when it was downloaded)
    func installedURL(for model: TranscriptionModel) -> URL? {
        guard let url = finalURL(model),
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber,
              size.int64Value == model.byteCount else {
            return nil
        }
        return url
    }

    func isInstalled(_ model: TranscriptionModel) -> Bool {
        return installedURL(for: model) != nil
    }

    // isaCloud: at startup the partial downloads and the files of the wrong size go away (the hash is not read here)
    private func removeLeftovers() {
        for model in TranscriptionModel.allCases {
            if let part = partURL(model) {
                try? FileManager.default.removeItem(at: part)
            }
            if let file = finalURL(model), FileManager.default.fileExists(atPath: file.path), installedURL(for: model) == nil {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    // MARK: preference and state

    private func resolveActiveModel() -> TranscriptionModel? {
        if let raw = HelperTools.defaultsDB().string(forKey: Self.preferenceKey),
           let model = TranscriptionModel(rawValue: raw),
           isInstalled(model) {
            return model
        }
        return TranscriptionModel.allCases.first { isInstalled($0) }
    }

    // isaCloud: main queue only. The download state is kept as it is, the rest follows the files and the active model
    private func refreshStates() {
        if let active = activeModel, !isInstalled(active) {
            activeModel = resolveActiveModel()
        }
        var result: [TranscriptionModel: ModelState] = [:]
        for model in TranscriptionModel.allCases {
            if tasks[model] != nil {
                if case .downloading(let shown)? = states[model] {
                    result[model] = .downloading(shown)
                } else {
                    result[model] = .downloading(0)
                }
            } else if isInstalled(model) {
                result[model] = activeModel == model ? .active : .downloaded
            } else {
                result[model] = states[model] == .failed ? .failed : .notDownloaded
            }
        }
        states = result
    }

    // MARK: actions (main queue)

    func setActive(_ model: TranscriptionModel) {
        guard isInstalled(model) else {
            return
        }
        activeModel = model
        HelperTools.defaultsDB().set(model.rawValue, forKey: Self.preferenceKey)
        refreshStates()
    }

    // isaCloud: returns false when there is not enough free space (twice the model) and nothing starts
    @discardableResult
    func download(_ model: TranscriptionModel) -> Bool {
        if tasks[model] != nil || isInstalled(model) {
            return true
        }
        guard let folder = prepareFolder() else {
            states[model] = .failed
            return false
        }
        // isaCloud: an unknown free space does not stop the download (it fails by itself when the disk is full)
        let free = (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
        if let free = free, free < 2 * model.byteCount {
            DDLogWarn("Transcription model \(model.rawValue): not enough free space")
            states[model] = .failed
            return false
        }
        let task = session.downloadTask(with: model.downloadURL())
        task.taskDescription = model.rawValue
        tasks[model] = task
        states[model] = .downloading(0)
        task.resume()
        return true
    }

    // isaCloud: a cancel by the user goes back to not downloaded (not failed). The late events of the cancelled task change nothing
    func cancelDownload(_ model: TranscriptionModel) {
        guard let task = tasks.removeValue(forKey: model) else {
            return
        }
        cancelledTasks.insert(task.taskIdentifier)
        task.cancel()
        refreshStates()
        delegateQueue.addOperation { [weak self] in
            if let part = self?.partURL(model) {
                try? FileManager.default.removeItem(at: part)
            }
        }
    }

    // isaCloud: removes the downloaded models and the active one. The transcriptions already saved stay (see DataLayer)
    func removeAll() {
        for (_, task) in tasks {
            cancelledTasks.insert(task.taskIdentifier)
            task.cancel()
        }
        tasks.removeAll()
        for model in TranscriptionModel.allCases {
            if let file = finalURL(model) {
                try? FileManager.default.removeItem(at: file)
            }
            if let part = partURL(model) {
                try? FileManager.default.removeItem(at: part)
            }
            states[model] = nil
        }
        activeModel = nil
        HelperTools.defaultsDB().removeObject(forKey: Self.preferenceKey)
        refreshStates()
    }

    // MARK: background session

    // isaCloud: called by the app delegate for the transcription session only; the handler is called once the events of the session are done
    @objc public func handleEventsForBackgroundURLSession(identifier: String, completionHandler: @escaping () -> Void) {
        guard identifier == kIsaCloudTranscriptionURLSessionIdentifier else {
            completionHandler()
            return
        }
        backgroundCompletionHandler = completionHandler
    }

    // isaCloud: main queue. Downloads that were still running when the app was closed are shown as downloading again
    private func reattach(_ running: [URLSessionTask]) {
        for task in running {
            guard let downloadTask = task as? URLSessionDownloadTask, let model = Self.model(of: task) else {
                continue
            }
            // isaCloud: the list is a snapshot: a download that ended meanwhile was handled by finish() already
            guard task.state == .running || task.state == .suspended, !isInstalled(model), !cancelledTasks.contains(task.taskIdentifier),
                  tasks[model]?.taskIdentifier != task.taskIdentifier else {
                continue
            }
            if tasks[model] != nil {
                cancelledTasks.insert(task.taskIdentifier)
                task.cancel()
                continue
            }
            tasks[model] = downloadTask
        }
        refreshStates()
    }

    private func finish(_ task: URLSessionTask, _ model: TranscriptionModel, success: Bool) {
        // isaCloud: a download that ended while the app was closed is not in `tasks`, and it is as good as any other
        let isCurrent = tasks[model] == nil || tasks[model]?.taskIdentifier == task.taskIdentifier
        guard cancelledTasks.remove(task.taskIdentifier) == nil, isCurrent, !(tasks[model] == nil && isInstalled(model)) else {
            // isaCloud: a cancelled or replaced download: its file is not kept and the state does not change
            delegateQueue.addOperation { [weak self] in
                if let part = self?.partURL(model) {
                    try? FileManager.default.removeItem(at: part)
                }
            }
            return
        }
        tasks[model] = nil
        if success, let part = partURL(model), let file = finalURL(model) {
            do {
                try? FileManager.default.removeItem(at: file)
                try FileManager.default.moveItem(at: part, to: file)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                var url = file
                try? url.setResourceValues(values)
                try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: file.path)
                DDLogInfo("Transcription model \(model.rawValue) downloaded")
                activeModel = model
                HelperTools.defaultsDB().set(model.rawValue, forKey: Self.preferenceKey)
            } catch {
                try? FileManager.default.removeItem(at: part)
                DDLogError("Transcription model \(model.rawValue): could not install the file: \(error.localizedDescription)")
                states[model] = .failed
            }
        } else {
            DDLogWarn("Transcription model \(model.rawValue): download failed")
            states[model] = .failed
        }
        refreshStates()
    }

    private static func model(of task: URLSessionTask) -> TranscriptionModel? {
        return TranscriptionModel(rawValue: task.taskDescription ?? "")
    }
}

// MARK: delegate of the background session (its queue, not the main one)

extension TranscriptionModelManager: URLSessionDownloadDelegate {
    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0, let model = Self.model(of: downloadTask) else {
            return
        }
        // isaCloud: 100% only once the file is checked
        let percent = min(99, Int(totalBytesWritten * 100 / totalBytesExpectedToWrite))
        DispatchQueue.main.async {
            guard self.tasks[model]?.taskIdentifier == downloadTask.taskIdentifier else {
                return
            }
            if case .downloading(let shown)? = self.states[model], percent > shown {
                self.states[model] = .downloading(percent)
            }
        }
    }

    // isaCloud: the file is checked here (HTTP 200, exact size, SHA-256 in 1 MiB blocks) while the temporary file still exists;
    // the rename to the final name happens on the main queue, if the download is still wanted
    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let model = Self.model(of: downloadTask) else {
            return
        }
        var valid = false
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 200, let part = partURL(model) {
            try? FileManager.default.removeItem(at: part)
            if (try? FileManager.default.moveItem(at: location, to: part)) != nil {
                valid = TranscriptionModelFile.isValid(at: part, byteCount: model.byteCount, sha256: model.sha256)
            }
            if !valid {
                try? FileManager.default.removeItem(at: part)
            }
        }
        DispatchQueue.main.async {
            self.finish(downloadTask, model, success: valid)
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // isaCloud: without an error the file was handled in didFinishDownloadingTo already
        guard error != nil, let model = Self.model(of: task) else {
            return
        }
        DispatchQueue.main.async {
            self.finish(task, model, success: false)
        }
    }

    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        // isaCloud: the main queue runs after the finish calls queued before it, so the files are checked when the handler is called
        DispatchQueue.main.async {
            let handler = self.backgroundCompletionHandler
            self.backgroundCompletionHandler = nil
            handler?()
        }
    }
}
