//
//  ChatInputModel.swift
//  Monal
//
//  isaCloud: state of the chat input bar (text, reply, edit, attachments) without any UI,
//  so the rules can be tested. The input bar itself only renders this model.
//

import Foundation
import SwiftUI

/// A voice message being recorded. Holding: the finger is still on the microphone. Locked: recording continues
/// without the finger, with the controls. Paused: locked and paused.
enum ChatRecordingState: Equatable {
    case holding
    case locked
    case paused
}

/// isaCloud: the reply chip above the field. `block` is the quote exactly as it goes in the body ("> Name: text" lines); the field
/// holds only the answer, and the block is put in front of it when the message is sent (see ChatInputModel.composedText).
struct ChatInputQuote: Equatable, Codable {
    /// the name shown in bold, nil for a quote without one
    let author: String?
    /// the quoted text on one line, without the quote markers (what the chip shows after the name)
    let text: String
    let block: String
    /// the id sent with the reply, nil when the id of the quoted message is not known
    let quotedMessageId: String?
    /// false for the quote of a message being edited: the chip stays in the message and has no X
    let removable: Bool

    /// the lines of a text without their quote markers, joined by spaces
    static func oneLine(_ body: String) -> String {
        return body.components(separatedBy: .newlines)
            .map { QuoteFormatting.parse($0).text.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// the chip of a quote block that is already in a body: the name is the one before ": " on the first line quoted once
    /// (the line quoteLine puts the author on)
    static func fromBlock(_ block: String, quotedMessageId: String?, removable: Bool) -> ChatInputQuote {
        var lines = block.components(separatedBy: "\n").map { QuoteFormatting.parse($0) }
        var author: String? = nil
        if let index = lines.firstIndex(where: { $0.depth == 1 }), let colon = lines[index].text.range(of: ": ") {
            let name = String(lines[index].text[..<colon.lowerBound])
            if !name.isEmpty {
                author = name
                lines[index] = (depth: 1, text: String(lines[index].text[colon.upperBound...]))
            }
        }
        let text = lines.map { $0.text }.joined(separator: "\n")
        return ChatInputQuote(author: author, text: oneLine(text), block: block, quotedMessageId: quotedMessageId, removable: removable)
    }

    /// splits a body that starts with quote lines into its block and the rest (after the line break that ends the block); nil when
    /// the body does not start with a quote
    static func split(_ body: String) -> (block: String, rest: String)? {
        let lines = body.components(separatedBy: "\n")
        let count = lines.prefix(while: QuoteFormatting.isQuoteLine).count
        guard count > 0 else {
            return nil
        }
        return (lines.prefix(count).joined(separator: "\n"), lines.dropFirst(count).joined(separator: "\n"))
    }

    /// what follows `block` in `body`, when the body starts with the block and a line break (or nothing); nil otherwise
    static func rest(of body: String, after block: String) -> String? {
        guard body.hasPrefix(block) else {
            return nil
        }
        let after = body.dropFirst(block.count)
        if after.isEmpty {
            return ""
        }
        guard after.first == "\n" else {
            return nil
        }
        return String(after.dropFirst())
    }
}

/// isaCloud: the reply chip of a draft is kept apart from the draft. The draft in the database is the whole body (the chat list shows it),
/// the chip (author, text, block, id) is kept in UserDefaults, one per account and chat. Losing it only means the chip comes back as text.
enum ChatInputQuoteStore {
    static func key(accountID: NSNumber, jid: String) -> String {
        return "isaCloudReplyDraft.\(accountID).\(jid)"
    }

    static func load(accountID: NSNumber, jid: String) -> ChatInputQuote? {
        guard let data = UserDefaults.standard.data(forKey: key(accountID: accountID, jid: jid)) else {
            return nil
        }
        return try? JSONDecoder().decode(ChatInputQuote.self, from: data)
    }

    /// keeps the chip of the draft; nil removes the kept chip. The fixed chip of an edit is not kept: the edit itself does not
    /// survive leaving the chat, so its quote comes back as text, as before
    static func save(_ quote: ChatInputQuote?, accountID: NSNumber, jid: String) {
        let key = key(accountID: accountID, jid: jid)
        guard let quote, quote.removable, let data = try? JSONEncoder().encode(quote) else {
            UserDefaults.standard.removeObject(forKey: key)
            return
        }
        UserDefaults.standard.set(data, forKey: key)
    }
}

struct ChatInputEdit: Equatable {
    let messageId: String
}

struct ChatInputAttachment: Equatable {
    enum Kind: Equatable {
        case image
        case animatedGif
        case file
    }
    let kind: Kind
    let url: URL
    /// isaCloud: a video picked from the gallery or recorded by the camera is converted before its upload (see MLFiletransfer)
    var convertsVideo: Bool = false
}

/// isaCloud: which photo of a batch is being resized before its upload, out of how many photos the batch has
/// (isVideo: a video is being converted before its upload, shown as "Preparing video...")
struct ChatInputPreparing: Equatable {
    let current: Int
    let total: Int
    var isVideo: Bool = false
}

/// What the trailing button of the input bar does right now.
enum ChatInputTrailingAction: Equatable {
    case microphone
    case send
    case saveEdit
}

/// The content handed to the chat when the user sends.
struct ChatInputDraft: Equatable {
    let text: String
    let attachments: [ChatInputAttachment]
    /// isaCloud: the id of the message the text quotes, of any type (sent as urn:xmpp:reply:0; a photo, GIF or sticker also as urn:isacloud:quote:0), nil when it quotes none
    var quotedMessageId: String? = nil
}

final class ChatInputModel: ObservableObject {
    @Published private(set) var text: String
    /// isaCloud: how many files of the chat are being uploaded to be sent; the input shows a hint while it is more than 0.
    /// A counter, not a flag: with two uploads at once, the first to finish used to hide the hint while the other was still going.
    @Published private(set) var uploadCount = 0
    /// isaCloud: a file of the share sheet outbox is being uploaded (kept apart from uploadCount, so the outbox does not interfere with the chat uploads)
    @Published private(set) var outboxUploading = false
    /// isaCloud: a file is being uploaded to be sent; the input shows a hint while it is
    var isUploading: Bool {
        uploadCount > 0 || outboxUploading
    }
    /// isaCloud: the photo being resized before its upload ("Preparing photo" in the hint, in place of "Sending"); nil when none is
    @Published private(set) var preparing: ChatInputPreparing?
    /// isaCloud: a short notice floating above the input (e.g. "Sticker saved"), in place of an alert; it goes away by itself
    @Published private(set) var notice: String?
    /// isaCloud: the notice is an error (shown in red with an exclamation mark)
    @Published private(set) var noticeIsError = false
    /// isaCloud: the title of a button at the end of the notice (nil when it has none), and what the button does
    @Published private(set) var noticeActionTitle: String?
    private(set) var noticeAction: (() -> Void)?
    private var noticeToken = 0
    /// isaCloud: the reply chip above the field (see quote); nil when the person is not replying
    @Published private(set) var quote: ChatInputQuote?
    /// isaCloud: goes up each time a reply starts, so the field takes the focus and the keyboard comes up (see ChatTextInput.focusToken)
    @Published private(set) var focusRequest = 0
    @Published private(set) var edit: ChatInputEdit?
    @Published private(set) var attachments: [ChatInputAttachment] = []
    @Published private(set) var recording: ChatRecordingState?

    private let makeRecorder: () -> ChatAudioRecording
    private var recorder: ChatAudioRecording?
    private var recordingURL: URL?

    init(draftText: String = "", makeRecorder: @escaping () -> ChatAudioRecording = { ChatAudioRecorder() }) {
        self.text = draftText
        self.makeRecorder = makeRecorder
    }

    /// Text is trimmed only to decide whether there is something to send; the sent text is trimmed too.
    private var hasText: Bool {
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var canSend: Bool {
        return hasText || !attachments.isEmpty
    }

    var trailingAction: ChatInputTrailingAction {
        if edit != nil {
            return .saveEdit
        }
        // while recording the microphone stays under the finger that started it
        if recording != nil {
            return .microphone
        }
        return canSend ? .send : .microphone
    }

    /// seconds of the voice message being recorded
    var recordingElapsed: TimeInterval {
        return recorder?.elapsed ?? 0
    }

    /// Starts a voice message. Returns false when one is already running, while editing, or when the microphone cannot start.
    func startRecording(holding: Bool) -> Bool {
        guard recording == nil, edit == nil else {
            return false
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
        let newRecorder = makeRecorder()
        do {
            try newRecorder.start(into: url)
        } catch {
            return false
        }
        recorder = newRecorder
        recordingURL = url
        recording = holding ? .holding : .locked
        return true
    }

    /// Called when the finger leaves the microphone. After a long press the message is sent; after a short tap it keeps recording.
    /// Returns the file to send when the recording ends here.
    func releaseMicrophone(afterLongPress: Bool) -> URL? {
        guard recording == .holding else {
            return nil
        }
        if afterLongPress {
            return finishRecording()
        }
        recording = .locked
        return nil
    }

    /// Pauses a locked recording, or resumes a paused one.
    func togglePauseRecording() {
        switch recording {
        case .locked:
            recorder?.pause()
            recording = .paused
        case .paused:
            recorder?.resume()
            recording = .locked
        case .holding, nil:
            break
        }
    }

    /// Stops the recording and returns its file, to be sent. Nil when nothing is being recorded.
    func finishRecording() -> URL? {
        guard recording != nil, let url = recordingURL else {
            return nil
        }
        //isaCloud: a recording that barely started (a stray touch, or a gesture that ended by accident) would become an empty
        //voice message; throw the file away instead of sending it (a real "ok" takes more than that)
        let elapsed = recorder?.elapsed ?? 0
        recorder?.stop()
        resetRecording()
        if elapsed < 0.35 {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return url
    }

    /// Stops the recording and deletes its file.
    func discardRecording() {
        guard recording != nil else {
            return
        }
        recorder?.stop()
        if let url = recordingURL {
            try? FileManager.default.removeItem(at: url)
        }
        resetRecording()
    }

    private func resetRecording() {
        recorder = nil
        recordingURL = nil
        recording = nil
    }

    func setText(_ newText: String) {
        text = newText
    }

    /// isaCloud: a file upload started (every beginUpload is matched by one endUpload)
    func beginUpload() {
        uploadCount += 1
    }

    /// isaCloud: a file upload finished, with success or failure
    func endUpload() {
        uploadCount = max(0, uploadCount - 1)
    }

    /// isaCloud: sets the photo being resized before its upload, or nil when none is being resized
    func setPreparing(_ value: ChatInputPreparing?) {
        preparing = value
    }

    /// isaCloud: the share sheet outbox says whether one of its files is being uploaded
    func setOutboxUploading(_ uploading: Bool) {
        outboxUploading = uploading
    }

    /// isaCloud: shows `text` above the input for `duration` seconds (a newer notice replaces an older one and gets its full time);
    /// `isError` shows it in red as a failure
    /// isaCloud: `actionTitle` and `action` add a button at the end of the notice (runNoticeAction runs it and hides the notice)
    func showNotice(_ text: String, duration: TimeInterval = 2, isError: Bool = false, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        noticeToken += 1
        let token = noticeToken
        withAnimation(.easeIn(duration: 0.15)) {
            notice = text
            noticeIsError = isError
            noticeActionTitle = actionTitle
            noticeAction = action
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            guard let self, self.noticeToken == token else {
                return
            }
            withAnimation(.easeOut(duration: 0.2)) {
                self.notice = nil
                self.noticeIsError = false
                self.noticeActionTitle = nil
                self.noticeAction = nil
            }
        }
    }

    /// isaCloud: the button of the notice: the notice goes away at once, then the action runs
    func runNoticeAction() {
        let action = noticeAction
        noticeToken += 1
        withAnimation(.easeOut(duration: 0.2)) {
            notice = nil
            noticeIsError = false
            noticeActionTitle = nil
            noticeAction = nil
        }
        action?()
    }

    /// isaCloud: starts a reply to a message: the reply chip shows it, and the field keeps what the person has written. The quote
    /// is not put in the text; it goes in front of the answer when the message is sent (see composedText). Replying again replaces
    /// the chip. Replying while editing is not allowed: editing wins.
    /// `quotedMessageId` is the id of the quoted message, of any type (nil when its id is unknown): the reply then carries it
    /// (urn:xmpp:reply:0, see ISACloudReply)
    func quote(author: String?, text: String, quotedMessageId: String? = nil) {
        //isaCloud: not while recording either: the chip hides the microphone, which is under the finger
        guard edit == nil, recording == nil else {
            return
        }
        let name = (author?.isEmpty == false) ? author : nil
        quote = ChatInputQuote(
            author: name,
            text: ChatInputQuote.oneLine(text),
            block: QuoteFormatting.quoteLine(author: name, text: text),
            quotedMessageId: quotedMessageId,
            removable: true
        )
        focusRequest += 1
    }

    /// isaCloud: the X of the chip: the reply is dropped, the answer written so far stays in the field
    func cancelQuote() {
        guard quote?.removable == true else {
            return
        }
        quote = nil
    }

    /// isaCloud: what the field says to send: the quote block (when replying) in front of the answer, on its own when there is no answer
    var composedText: String {
        guard let quote else {
            return text
        }
        let answer = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return answer.isEmpty ? quote.block : quote.block + "\n" + answer
    }

    /// isaCloud: puts back a body that was not sent: the draft of the chat, or the text of a message that could not be saved.
    /// The chip comes back when the body starts with the block saved with it (`savedQuote`). With `splitsQuote` (a message that
    /// failed to save), a body that starts with quote lines gets its chip back too, as a quote without id. Otherwise the body is text.
    func restore(_ body: String, savedQuote: ChatInputQuote? = nil, splitsQuote: Bool = false) {
        if let savedQuote, let rest = ChatInputQuote.rest(of: body, after: savedQuote.block) {
            quote = savedQuote
            text = rest
        } else if splitsQuote, let split = ChatInputQuote.split(body) {
            quote = ChatInputQuote.fromBlock(split.block, quotedMessageId: nil, removable: true)
            text = split.rest
        } else {
            text = body
        }
    }

    /// isaCloud: forgets the chip and the text, for a voice message that is sent with them
    func clearComposition() {
        text = ""
        quote = nil
    }

    func startEdit(of messageId: String, text: String) {
        edit = ChatInputEdit(messageId: messageId)
        attachments = []
        quote = nil
        //isaCloud: the quote lines the message starts with are shown as a fixed chip; the field gets the answer only
        if let split = ChatInputQuote.split(text) {
            quote = ChatInputQuote.fromBlock(split.block, quotedMessageId: nil, removable: false)
            self.text = split.rest
        } else {
            self.text = text
        }
    }

    func cancelEdit() {
        edit = nil
        text = ""
        quote = nil
    }

    func addAttachment(_ attachment: ChatInputAttachment) {
        // attachments cannot be added while editing a text message
        guard edit == nil else {
            return
        }
        attachments.append(attachment)
    }

    func removeAttachment(at index: Int) {
        guard attachments.indices.contains(index) else {
            return
        }
        attachments.remove(at: index)
    }

    /// Returns what has to be sent, or nil when there is nothing to send. Clears the input on success.
    func send() -> ChatInputDraft? {
        guard canSend, edit == nil else {
            return nil
        }
        //isaCloud: the body is the quote block and the answer (see composedText); a reply carries the id of the quoted message
        let draft = ChatInputDraft(
            text: composedText.trimmingCharacters(in: .whitespacesAndNewlines),
            attachments: attachments,
            quotedMessageId: quote?.quotedMessageId
        )
        text = ""
        quote = nil
        attachments = []
        return draft
    }

    /// Returns the edited text for the message being edited, or nil when not editing. Ends the edit.
    /// isaCloud: a fixed quote of the message stays in front of the edited text, as it was in the message
    func saveEdit() -> (messageId: String, text: String)? {
        guard let edit, hasText else {
            return nil
        }
        let result = (messageId: edit.messageId, text: composedText.trimmingCharacters(in: .whitespacesAndNewlines))
        self.edit = nil
        text = ""
        quote = nil
        return result
    }
}

/// isaCloud: "@" suggestions while a mention is typed in a group or channel. The mention is plain text ("nick "),
/// so the other clients read it as before; no protocol change.
enum MentionAutocomplete {
    static let maxSuggestions = 8

    /// the name typed after the "@" that starts the last word, nil when the last word is not a mention being typed
    static func query(in text: String) -> String? {
        guard let word = text.components(separatedBy: .whitespacesAndNewlines).last, word.hasPrefix("@") else {
            return nil
        }
        return String(word.dropFirst())
    }

    /// the nicks containing the typed name (no accent or case difference), names starting with it first, without our own nick;
    /// a bare "@" offers everyone
    static func suggestions(for query: String, nicks: [String], ownNick: String?) -> [String] {
        let term = fold(query)
        let matching = Set(nicks.filter { $0 != ownNick && (term.isEmpty || fold($0).contains(term)) })
        return matching
            .sorted { lhs, rhs in
                let lhsStarts = fold(lhs).hasPrefix(term)
                let rhsStarts = fold(rhs).hasPrefix(term)
                if lhsStarts != rhsStarts {
                    return lhsStarts
                }
                return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
            }
            .prefix(maxSuggestions)
            .map { $0 }
    }

    /// the text with the "@name" at its end replaced by the nick and a comma, as the tap on an avatar does
    static func replacing(query: String, with nick: String, in text: String) -> String {
        return String(text.dropLast(query.count + 1)) + nick + ", "
    }

    private static func fold(_ string: String) -> String {
        return string.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
