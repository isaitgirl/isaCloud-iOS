//
//  TranscriptionUI.swift
//  Monal
//
//  isaCloud: the screens and texts of the on-device transcription of audio messages: what the bubble shows, which menu items
//  an audio message has, the hint when no model is installed, and the section of the attachment settings.
//  The work itself is in TranscriptionManager and TranscriptionModelManager.
//

import ExyteChat
import Foundation
import SwiftUI
import UIKit
import monalxmpp

enum TranscriptionUI {
    // isaCloud: an audio message that has its file on the device (see guide 1.3): not retracted, not deleted, not on its way
    static func isEligible(_ message: ChatViewMessage) -> Bool {
        guard message.pendingUpload == nil, !message.isPending, message.historyId != nil, message.recording != nil else {
            return false
        }
        let mlMessage = message.innerMessage.obj
        guard !mlMessage.retracted, !mlMessage.deletedLocally, let fileInfo = message.fileInfo else {
            return false
        }
        guard (fileInfo.downloadState as DownloadState.RawValue) == DownloadState.complete.rawValue,
              let url = fileInfo.fileURL as URL? else {
            return false
        }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber,
              size.int64Value > 0 else {
            return false
        }
        return TranscriptionRules.isAudio(mimeType: fileInfo.mimeType as String?, fileExtension: url.pathExtension)
    }

    // isaCloud: the items of the menu of an audio message. Transcribe when it can start again, copy when there is a saved text, cancel while it runs
    static func menuActions(for message: ChatViewMessage) -> [ChatView.MessageAction] {
        guard let historyId = message.historyId else {
            return []
        }
        let mlMessage = message.innerMessage.obj
        switch TranscriptionManager.shared.state(for: historyId) {
        case .idle, .failed:
            return isEligible(message) ? [.transcribe] : []
        case .running:
            return [.cancelTranscription]
        case .done:
            return mlMessage.retracted || mlMessage.deletedLocally ? [] : [.copyTranscription]
        }
    }

    // isaCloud: what the bubble of a message shows under its player: nothing for a message that is not an audio of this device.
    // A saved text stays visible until the message is retracted or deleted; the button shows only when the audio can be transcribed
    static func bubbleTranscription(for message: ChatViewMessage) -> AudioTranscription? {
        guard message.pendingUpload == nil, !message.isPending, message.recording != nil, let historyId = message.historyId else {
            return nil
        }
        let state = TranscriptionManager.shared.state(for: historyId)
        let mlMessage = message.innerMessage.obj
        switch state {
        case .done:
            return mlMessage.retracted || mlMessage.deletedLocally ? nil : transcription(for: state)
        case .running:
            return transcription(for: state)
        case .idle, .failed:
            return isEligible(message) ? transcription(for: state) : nil
        }
    }

    // isaCloud: the content of the transcription under the player of the bubble (the fork draws it)
    static func transcription(for state: TranscriptionManager.State) -> AudioTranscription? {
        switch state {
        case .idle:
            return AudioTranscription(actionTitle: NSLocalizedString("Transcribe", comment: "button under an audio message: transcribes it on the device"))
        case .running(let percent):
            return AudioTranscription(
                text: String(format: NSLocalizedString("Transcribing… %d%%", comment: "under an audio message while it is transcribed, with the percentage"), percent),
                actionTitle: NSLocalizedString("Cancel", comment: "button under an audio message: cancels its transcription"))
        case .failed(let error):
            return AudioTranscription(text: errorText(error), actionTitle: NSLocalizedString("Transcribe", comment: "button under an audio message: transcribes it on the device"))
        case .done(let text, let durationMs):
            var shown = String(format: NSLocalizedString("“%@”", comment: "the text of a transcription between quotes"), text)
            if let time = TranscriptionRules.formattedDuration(milliseconds: durationMs, locale: Locale.current) {
                shown = String(format: NSLocalizedString("“%@” (%@)", comment: "the text of a transcription between quotes, then the time it took"), text, time)
            }
            return AudioTranscription(
                label: NSLocalizedString("On-device transcription", comment: "small label above the text of a transcription of an audio message"),
                text: shown,
                isTranscript: true,
                actionTitle: nil)
        }
    }

    static func errorText(_ error: TranscriptionError) -> String {
        switch error {
        case .failed:
            return NSLocalizedString("Could not transcribe this audio.", comment: "transcription failed for an unknown reason")
        case .noSpeech:
            return NSLocalizedString("No speech could be detected in this audio.", comment: "transcription: the audio has no speech")
        case .tooLong:
            return NSLocalizedString("Audio too long to transcribe.", comment: "transcription: the audio is longer than the limit")
        case .unreadable:
            return NSLocalizedString("Could not read this audio.", comment: "transcription: the audio file could not be decoded")
        case .modelUnavailable:
            return NSLocalizedString("Could not load the model.", comment: "transcription: the model is missing or damaged")
        case .cancelled:
            return NSLocalizedString("Transcription cancelled.", comment: "transcription: the user cancelled it")
        }
    }

    // isaCloud: the size as the settings show it, without decimals (57 MB, 181 MB, the same numbers as on Android)
    static func sizeText(_ model: TranscriptionModel) -> String {
        return "\(Int((Double(model.byteCount) / 1_048_576).rounded())) MB"
    }

    static func name(_ model: TranscriptionModel) -> String {
        switch model {
        case .base:
            return NSLocalizedString("Light", comment: "name of the light transcription model")
        case .small:
            return NSLocalizedString("Accurate", comment: "name of the accurate transcription model")
        }
    }

    static func modelRowTitle(_ model: TranscriptionModel) -> String {
        switch model {
        case .base:
            return NSLocalizedString("Light model", comment: "settings: the light transcription model")
        case .small:
            return NSLocalizedString("Accurate model", comment: "settings: the accurate transcription model")
        }
    }
}

// MARK: chat

extension ChatView {
    // isaCloud: the menu item or the button under the bubble. Without an installed model a dialog says where to download one (after the delay the menus use)
    func transcribeAudio(_ message: ChatViewMessage) {
        guard let historyId = message.historyId, let fileInfo = message.fileInfo, let url = fileInfo.fileURL as URL? else {
            return
        }
        if TranscriptionModelManager.shared.activeModel == nil {
            if let progress = TranscriptionModelManager.shared.states.values.compactMap({ state -> Int? in
                if case .downloading(let percent) = state { return percent }
                return nil
            }).first {
                inputModel.showNotice(String(format: NSLocalizedString("Downloading… %d%%", comment: "notice above the input while a transcription model downloads"), progress))
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                alertPrompt = AlertPrompt(
                    title: Text("On-device transcription"),
                    message: Text("To turn on this feature, go to the main menu → General Settings → Attachments and download a model. The audio is processed only on this device."),
                    dismissLabel: Text("OK"))
            }
            return
        }
        if TranscriptionManager.shared.isBusy {
            inputModel.showNotice(NSLocalizedString("There is already a transcription in progress. Wait for it to finish.", comment: "notice when an audio is transcribed while another transcription runs"))
            return
        }
        TranscriptionManager.shared.start(historyId: historyId, url: url, mimeType: fileInfo.mimeType as String?)
    }

    func cancelTranscription(_ message: ChatViewMessage) {
        guard let historyId = message.historyId else {
            return
        }
        TranscriptionManager.shared.cancel(historyId: historyId)
    }

    // isaCloud: copies only the text (no quotes and no time), with a notice
    func copyTranscription(_ message: ChatViewMessage) {
        guard let historyId = message.historyId else {
            return
        }
        if case .done(let text, _) = TranscriptionManager.shared.state(for: historyId) {
            UIPasteboard.general.string = text
            inputModel.showNotice(NSLocalizedString("Transcription copied", comment: "notice after the transcription of an audio was copied"))
        }
    }

    // isaCloud: the button under the bubble of a running transcription cancels it; any other state starts the same flow as the menu
    func handleAudioTranscriptionAction(_ message: ExyteChat.Message) {
        guard let audio = message as? ChatViewMessage else {
            return
        }
        guard let historyId = audio.historyId else {
            return
        }
        if case .running = TranscriptionManager.shared.state(for: historyId) {
            cancelTranscription(audio)
        } else {
            transcribeAudio(audio)
        }
    }
}

// MARK: settings

// isaCloud: the section of Attachments. One alert for the whole section (an enum says which one)
struct TranscriptionSettingsSection: View {
    @ObservedObject private var models = TranscriptionModelManager.shared
    @State private var pending: PendingAlert? = nil

    enum PendingAlert: Identifiable {
        case download(TranscriptionModel)
        case cancelDownload(TranscriptionModel)
        case removeAll
        case noSpace

        var id: String {
            switch self {
            case .download(let model): return "download-\(model.rawValue)"
            case .cancelDownload(let model): return "cancel-\(model.rawValue)"
            case .removeAll: return "remove-all"
            case .noSpace: return "no-space"
            }
        }
    }

    private var hasModelsOnDevice: Bool {
        return models.states.values.contains { state in
            switch state {
            case .downloaded, .active, .downloading:
                return true
            default:
                return false
            }
        }
    }

    var body: some View {
        Section(header: Text("On-device audio transcription"), footer: Text("Audio is transcribed on this device and is not sent to any server. Whisper models (MIT).")) {
            ForEach(TranscriptionModel.allCases, id: \.rawValue) { model in
                Button {
                    tap(model)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(TranscriptionUI.modelRowTitle(model))
                        Text(detail(for: model))
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
            }
            if hasModelsOnDevice {
                Button(role: .destructive) {
                    pending = .removeAll
                } label: {
                    Text("Remove downloaded models")
                }
            }
            NavigationLink(destination: LazyClosureView(TranscriptionLicenseView())) {
                Text("Whisper license (MIT)")
            }
        }
        .alert(item: $pending) { alert in
            alertContent(alert)
        }
    }

    private func detail(for model: TranscriptionModel) -> String {
        switch models.states[model] ?? .notDownloaded {
        case .notDownloaded:
            return String(format: NSLocalizedString("Tap to download (%@)", comment: "settings: a transcription model is not downloaded, with its size"), TranscriptionUI.sizeText(model))
        case .downloading(let percent):
            return String(format: NSLocalizedString("Downloading… %d%%", comment: "settings: a transcription model is downloading"), percent)
        case .downloaded:
            return NSLocalizedString("Downloaded — tap to use", comment: "settings: a transcription model is downloaded and not in use")
        case .active:
            return NSLocalizedString("In use", comment: "settings: the transcription model in use")
        case .failed:
            return NSLocalizedString("Download failed — tap to try again", comment: "settings: a transcription model download failed")
        }
    }

    private func tap(_ model: TranscriptionModel) {
        switch models.states[model] ?? .notDownloaded {
        case .notDownloaded, .failed:
            pending = .download(model)
        case .downloading:
            pending = .cancelDownload(model)
        case .downloaded:
            models.setActive(model)
        case .active:
            break
        }
    }

    private func alertContent(_ alert: PendingAlert) -> Alert {
        switch alert {
        case .download(let model):
            return Alert(
                title: Text(String(format: NSLocalizedString("Download %@ model?", comment: "confirmation before a transcription model download, with the model name"), TranscriptionUI.name(model))),
                message: Text(String(format: NSLocalizedString("The download is about %@ and is stored only on this device. Mobile data may be used.", comment: "confirmation before a transcription model download, with the size"), TranscriptionUI.sizeText(model))),
                primaryButton: .default(Text("Download")) {
                    if !models.download(model) {
                        // isaCloud: after this alert is gone, because closing it clears `pending`
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            pending = .noSpace
                        }
                    }
                },
                secondaryButton: .cancel(Text("Cancel")))
        case .cancelDownload(let model):
            return Alert(
                title: Text("Cancel download?"),
                message: Text("The partial download will be discarded."),
                primaryButton: .destructive(Text("Cancel download")) {
                    models.cancelDownload(model)
                },
                secondaryButton: .cancel(Text("Keep downloading")))
        case .removeAll:
            return Alert(
                title: Text("Remove downloaded models?"),
                message: Text("Transcriptions already saved stay on this device, but you will need to download a model again to transcribe other audios."),
                primaryButton: .destructive(Text("Remove downloaded models")) {
                    models.removeAll()
                },
                secondaryButton: .cancel(Text("Cancel")))
        case .noSpace:
            return Alert(
                title: Text("Not enough free space for the model."),
                dismissButton: .default(Text("OK")))
        }
    }
}

// isaCloud: the text of the Whisper license, shipped with the app (see isaCloud/licenses)
struct TranscriptionLicenseView: View {
    private var text: String {
        guard let url = Bundle.main.url(forResource: "whisper-LICENSE", withExtension: "txt"),
              let content = try? String(contentsOf: url, encoding: .utf8) else {
            return ""
        }
        return content
    }

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(.footnote, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(Text("Whisper license (MIT)"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
