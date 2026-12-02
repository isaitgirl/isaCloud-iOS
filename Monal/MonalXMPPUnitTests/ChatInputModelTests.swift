//
//  ChatInputModelTests.swift
//  MonalXMPPUnitTests
//
//  Rules of the chat input bar: what is sent, the trailing button, replies, edits and attachments.
//

import Testing
import Foundation

struct ChatInputModelTests {

    @Test("empty input shows the microphone and cannot send")
    func emptyInput() {
        let model = ChatInputModel()
        #expect(model.canSend == false)
        #expect(model.trailingAction == .microphone)
        #expect(model.send() == nil)
    }

    @Test("whitespace only is not sendable")
    func whitespaceOnly() {
        let model = ChatInputModel()
        model.setText("  \n\t ")
        #expect(model.canSend == false)
        #expect(model.trailingAction == .microphone)
        #expect(model.send() == nil)
    }

    @Test("typed text shows the send button and sending trims it and clears the input")
    func typedTextSends() {
        let model = ChatInputModel()
        model.setText("  hello there \n")
        #expect(model.trailingAction == .send)

        let draft = model.send()
        #expect(draft == ChatInputDraft(text: "hello there", attachments: []))
        #expect(model.text == "")
        #expect(model.trailingAction == .microphone)
    }

    @Test("a draft text restores the input and shows the send button")
    func draftRestored() {
        let model = ChatInputModel(draftText: "saved draft")
        #expect(model.text == "saved draft")
        #expect(model.trailingAction == .send)
    }

    @Test("attachments alone are sendable and are part of the draft")
    func attachmentsOnly() {
        let model = ChatInputModel()
        let gif = ChatInputAttachment(kind: .animatedGif, url: URL(fileURLWithPath: "/tmp/cat.gif"))
        model.addAttachment(gif)
        #expect(model.canSend)
        #expect(model.trailingAction == .send)

        let draft = model.send()
        #expect(draft == ChatInputDraft(text: "", attachments: [gif]))
        #expect(model.attachments.isEmpty)
    }

    @Test("removing an attachment by index keeps the others and ignores invalid indexes")
    func removeAttachment() {
        let model = ChatInputModel()
        let first = ChatInputAttachment(kind: .image, url: URL(fileURLWithPath: "/tmp/a.jpg"))
        let second = ChatInputAttachment(kind: .file, url: URL(fileURLWithPath: "/tmp/b.pdf"))
        model.addAttachment(first)
        model.addAttachment(second)
        model.removeAttachment(at: 9)
        model.removeAttachment(at: 0)
        #expect(model.attachments == [second])
    }

    @Test("a reply chip is sent with the answer and is then cleared")
    func replyIsSent() {
        let model = ChatInputModel()
        model.quote(author: "Lu", text: "original", quotedMessageId: "msg-1")
        model.setText("answer")

        let draft = model.send()
        #expect(draft?.text == "> Lu: original\nanswer")
        #expect(draft?.quotedMessageId == "msg-1")
        #expect(model.quote == nil)
        #expect(model.text == "")
    }

    @Test("a reply can be cancelled before sending, and the answer stays")
    func replyCancelled() {
        let model = ChatInputModel()
        model.quote(author: "Lu", text: "original", quotedMessageId: "msg-1")
        model.setText("plain")
        model.cancelQuote()
        #expect(model.quote == nil)
        #expect(model.send()?.text == "plain")
    }

    @Test("a reply chip without an answer does not send")
    func replyChipAloneDoesNotSend() {
        let model = ChatInputModel()
        model.quote(author: "Lu", text: "original", quotedMessageId: "msg-1")
        #expect(model.canSend == false)
        #expect(model.send() == nil)
        #expect(model.quote != nil)
    }

    @Test("replying again replaces the chip and keeps the answer")
    func replyReplaced() {
        let model = ChatInputModel()
        model.quote(author: "Lu", text: "first", quotedMessageId: "msg-1")
        model.setText("answer")
        model.quote(author: "Bia", text: "second", quotedMessageId: "msg-2")
        #expect(model.text == "answer")
        #expect(model.send() == ChatInputDraft(text: "> Bia: second\nanswer", attachments: [], quotedMessageId: "msg-2"))
    }

    @Test("a reply does not change the text of the field")
    func replyLeavesTextAlone() {
        let model = ChatInputModel()
        model.setText("typed")
        model.quote(author: "Lu", text: "oi tudo bem")
        #expect(model.text == "typed")
        #expect(model.composedText == "> Lu: oi tudo bem\ntyped")
    }

    @Test("a reply without a known id sends the quote alone, as text")
    func replyWithoutIdSendsNoId() {
        let model = ChatInputModel()
        model.quote(author: nil, text: "texto")
        model.setText("ok")
        let draft = model.send()
        #expect(draft?.text == "> texto\nok")
        #expect(draft?.quotedMessageId == nil)
    }

    @Test("the quote of a reply is cut to one line for the chip, and keeps its author")
    func chipTextIsOneLine() {
        let model = ChatInputModel()
        model.quote(author: "Lu", text: "primeira\n\n  segunda  ")
        #expect(model.quote?.author == "Lu")
        #expect(model.quote?.text == "primeira segunda")
    }

    @Test("editing loads the text, shows save, and saving returns the trimmed text")
    func editSaves() {
        let model = ChatInputModel()
        model.startEdit(of: "msg-2", text: "old text")
        #expect(model.text == "old text")
        #expect(model.trailingAction == .saveEdit)

        model.setText("  new text  ")
        let saved = model.saveEdit()
        #expect(saved?.messageId == "msg-2")
        #expect(saved?.text == "new text")
        #expect(model.text == "")
        #expect(model.trailingAction == .microphone)
    }

    @Test("while editing nothing is sent as a new message")
    func editingBlocksSend() {
        let model = ChatInputModel()
        model.startEdit(of: "msg-2", text: "old text")
        #expect(model.send() == nil)
        #expect(model.text == "old text")
    }

    @Test("an empty edit cannot be saved")
    func emptyEditNotSaved() {
        let model = ChatInputModel()
        model.startEdit(of: "msg-2", text: "old text")
        model.setText("   ")
        #expect(model.saveEdit() == nil)
        #expect(model.trailingAction == .saveEdit)
    }

    @Test("cancelling an edit clears the input and goes back to normal")
    func editCancelled() {
        let model = ChatInputModel()
        model.startEdit(of: "msg-2", text: "old text")
        model.cancelEdit()
        #expect(model.text == "")
        #expect(model.trailingAction == .microphone)
    }

    @Test("starting an edit drops the reply chip and the attachments")
    func editDropsReplyAndAttachments() {
        let model = ChatInputModel()
        model.quote(author: "Lu", text: "original", quotedMessageId: "msg-1")
        model.addAttachment(ChatInputAttachment(kind: .image, url: URL(fileURLWithPath: "/tmp/a.jpg")))
        model.startEdit(of: "msg-2", text: "old text")
        #expect(model.quote == nil)
        #expect(model.attachments.isEmpty)
    }

    @Test("replies and attachments cannot be added while editing")
    func editBlocksReplyAndAttachments() {
        let model = ChatInputModel()
        model.startEdit(of: "msg-2", text: "old text")
        model.quote(author: "Lu", text: "original", quotedMessageId: "msg-1")
        model.addAttachment(ChatInputAttachment(kind: .image, url: URL(fileURLWithPath: "/tmp/a.jpg")))
        #expect(model.quote == nil)
        #expect(model.attachments.isEmpty)
    }

    @Test("editing a message that starts with a quote shows the quote as a fixed chip and the answer in the field")
    func editSplitsQuote() {
        let model = ChatInputModel()
        model.startEdit(of: "msg-3", text: "> Lu: oi tudo bem\n> sim\nminha resposta")
        #expect(model.quote == ChatInputQuote(author: "Lu", text: "oi tudo bem sim", block: "> Lu: oi tudo bem\n> sim", quotedMessageId: nil, removable: false))
        #expect(model.text == "minha resposta")
        model.cancelQuote()
        #expect(model.quote != nil)
    }

    @Test("saving an edit puts the fixed quote back in front of the edited answer")
    func editSaveKeepsQuote() {
        let model = ChatInputModel()
        model.startEdit(of: "msg-3", text: "> Lu: oi tudo bem\nminha resposta")
        model.setText("resposta nova")
        let saved = model.saveEdit()
        #expect(saved?.text == "> Lu: oi tudo bem\nresposta nova")
        #expect(model.quote == nil)
    }

    @Test("editing a message without a quote shows its text as it is")
    func editWithoutQuote() {
        let model = ChatInputModel()
        model.startEdit(of: "msg-4", text: "so texto\ncom duas linhas")
        #expect(model.quote == nil)
        #expect(model.text == "so texto\ncom duas linhas")
        #expect(model.saveEdit()?.text == "so texto\ncom duas linhas")
    }
}

/// Records nothing: keeps the calls and writes an empty file where the model asks for one.
private final class FakeAudioRecorder: ChatAudioRecording {
    var startedURL: URL?
    var isPaused = false
    var isStopped = false
    var failsToStart = false
    var elapsed: TimeInterval = 4

    func start(into url: URL) throws {
        if failsToStart {
            throw CocoaError(.fileWriteUnknown)
        }
        startedURL = url
        FileManager.default.createFile(atPath: url.path, contents: Data())
    }

    func pause() {
        isPaused = true
    }

    func resume() {
        isPaused = false
    }

    func stop() {
        isStopped = true
    }
}

struct ChatInputRecordingTests {

    private func makeModel(_ recorder: FakeAudioRecorder) -> ChatInputModel {
        return ChatInputModel(makeRecorder: { recorder })
    }

    @Test("a tap on the microphone starts a locked recording")
    func tapStartsLocked() {
        let recorder = FakeAudioRecorder()
        let model = makeModel(recorder)
        #expect(model.startRecording(holding: false))
        #expect(model.recording == .locked)
        #expect(recorder.startedURL != nil)
    }

    @Test("a long press sends the recording when the finger is released")
    func longPressSends() throws {
        let recorder = FakeAudioRecorder()
        let model = makeModel(recorder)
        #expect(model.startRecording(holding: true))
        let url = try #require(model.releaseMicrophone(afterLongPress: true))
        #expect(url == recorder.startedURL)
        #expect(model.recording == nil)
        #expect(recorder.isStopped)
    }

    @Test("a short tap keeps the recording going after the finger is released")
    func shortTapKeepsRecording() {
        let recorder = FakeAudioRecorder()
        let model = makeModel(recorder)
        #expect(model.startRecording(holding: true))
        #expect(model.releaseMicrophone(afterLongPress: false) == nil)
        #expect(model.recording == .locked)
        #expect(recorder.isStopped == false)
    }

    @Test("releasing the microphone when not holding changes nothing")
    func releaseWithoutHoldIsIgnored() {
        let model = makeModel(FakeAudioRecorder())
        #expect(model.releaseMicrophone(afterLongPress: true) == nil)
        #expect(model.recording == nil)
    }

    @Test("pause and resume switch between locked and paused")
    func pauseAndResume() {
        let recorder = FakeAudioRecorder()
        let model = makeModel(recorder)
        #expect(model.startRecording(holding: false))
        model.togglePauseRecording()
        #expect(model.recording == .paused)
        #expect(recorder.isPaused)
        model.togglePauseRecording()
        #expect(model.recording == .locked)
        #expect(recorder.isPaused == false)
    }

    @Test("pause does nothing while the finger is still on the microphone")
    func pauseIgnoredWhileHolding() {
        let model = makeModel(FakeAudioRecorder())
        #expect(model.startRecording(holding: true))
        model.togglePauseRecording()
        #expect(model.recording == .holding)
    }

    @Test("finishing returns the file and ends the recording")
    func finishReturnsFile() throws {
        let recorder = FakeAudioRecorder()
        let model = makeModel(recorder)
        #expect(model.startRecording(holding: false))
        let url = try #require(model.finishRecording())
        #expect(url == recorder.startedURL)
        #expect(model.recording == nil)
        #expect(recorder.isStopped)
        #expect(model.finishRecording() == nil)
    }

    @Test("discarding deletes the file and ends the recording")
    func discardDeletesFile() throws {
        let recorder = FakeAudioRecorder()
        let model = makeModel(recorder)
        #expect(model.startRecording(holding: false))
        let url = try #require(recorder.startedURL)
        #expect(FileManager.default.fileExists(atPath: url.path))
        model.discardRecording()
        #expect(FileManager.default.fileExists(atPath: url.path) == false)
        #expect(model.recording == nil)
        #expect(model.finishRecording() == nil)
    }

    @Test("only one recording at a time")
    func onlyOneRecording() {
        let model = makeModel(FakeAudioRecorder())
        #expect(model.startRecording(holding: false))
        #expect(model.startRecording(holding: true) == false)
        #expect(model.recording == .locked)
    }

    @Test("no recording while editing a message")
    func noRecordingWhileEditing() {
        let model = makeModel(FakeAudioRecorder())
        model.startEdit(of: "m1", text: "texto")
        #expect(model.startRecording(holding: false) == false)
        #expect(model.recording == nil)
    }

    @Test("a microphone that cannot start leaves no recording behind")
    func failedStartLeavesNothing() {
        let recorder = FakeAudioRecorder()
        recorder.failsToStart = true
        let model = makeModel(recorder)
        #expect(model.startRecording(holding: false) == false)
        #expect(model.recording == nil)
        #expect(model.trailingAction == .microphone)
    }

    @Test("while recording the trailing button stays the microphone")
    func trailingButtonWhileRecording() {
        let model = makeModel(FakeAudioRecorder())
        #expect(model.startRecording(holding: false))
        #expect(model.trailingAction == .microphone)
        #expect(model.recordingElapsed == 4)
    }
}

struct MentionAutocompleteTests {

    @Test("the query is the name after the @ that starts the last word")
    func queryOfLastWord() {
        #expect(MentionAutocomplete.query(in: "oi @li") == "li")
        #expect(MentionAutocomplete.query(in: "@") == "")
        #expect(MentionAutocomplete.query(in: "oi @li ") == nil)
        #expect(MentionAutocomplete.query(in: "oi lu") == nil)
        #expect(MentionAutocomplete.query(in: "") == nil)
    }

    @Test("suggestions ignore accent and case, names starting with the term come first, our own nick is left out")
    func suggestions() {
        let nicks = ["Lucas", "Júlia", "Cláudio", "Ana Lu", "poli"]
        #expect(MentionAutocomplete.suggestions(for: "lu", nicks: nicks, ownNick: nil) == ["Lucas", "Ana Lu"])
        #expect(MentionAutocomplete.suggestions(for: "JULIA", nicks: nicks, ownNick: nil) == ["Júlia"])
        #expect(MentionAutocomplete.suggestions(for: "lu", nicks: nicks, ownNick: "Lucas") == ["Ana Lu"])
        #expect(MentionAutocomplete.suggestions(for: "zz", nicks: nicks, ownNick: nil).isEmpty)
        #expect(MentionAutocomplete.suggestions(for: "", nicks: nicks, ownNick: "poli") == ["Ana Lu", "Cláudio", "Júlia", "Lucas"])
    }

    @Test("the typed name is replaced by the nick and a space")
    func replacing() {
        #expect(MentionAutocomplete.replacing(query: "li", with: "Lucas", in: "oi @li") == "oi Lucas, ")
        #expect(MentionAutocomplete.replacing(query: "", with: "Lucas", in: "@") == "Lucas, ")
    }

    @Test("a quote of a photo sends its id with the answer, and forgets it after sending")
    func quotedIdIsSentWithAnswer() {
        let model = ChatInputModel()
        model.quote(author: nil, text: "foto", quotedMessageId: "abc")
        model.setText("resposta")
        let draft = model.send()
        #expect(draft?.quotedMessageId == "abc")
        #expect(model.quote == nil)
        #expect(model.send() == nil)
    }

    @Test("a quote of text sends no id")
    func textQuoteHasNoId() {
        let model = ChatInputModel()
        model.quote(author: nil, text: "texto")
        model.setText("ok")
        #expect(model.send()?.quotedMessageId == nil)
    }

    @Test("a voice message takes the reply chip with it and clears the field")
    func clearCompositionForRecording() {
        let model = ChatInputModel()
        model.quote(author: "Lu", text: "foto", quotedMessageId: "abc")
        model.setText("texto")
        #expect(model.composedText == "> Lu: foto\ntexto")
        model.clearComposition()
        #expect(model.quote == nil)
        #expect(model.text == "")
    }

    @Test("restoring a draft with its saved chip gives the chip back and the answer in the field")
    func restoreDraftWithChip() {
        let model = ChatInputModel()
        let saved = ChatInputQuote(author: "Lu", text: "foto", block: "> Lu: foto", quotedMessageId: "abc", removable: true)
        model.restore("> Lu: foto\nresposta", savedQuote: saved)
        #expect(model.quote == saved)
        #expect(model.text == "resposta")
        #expect(model.send() == ChatInputDraft(text: "> Lu: foto\nresposta", attachments: [], quotedMessageId: "abc"))
    }

    @Test("restoring a draft whose body does not start with the saved block gives the text back as it is")
    func restoreDraftWithoutMatchingChip() {
        let model = ChatInputModel()
        let saved = ChatInputQuote(author: "Lu", text: "foto", block: "> Lu: foto", quotedMessageId: "abc", removable: true)
        model.restore("> Bia: outra\nresposta", savedQuote: saved)
        #expect(model.quote == nil)
        #expect(model.text == "> Bia: outra\nresposta")
    }

    @Test("restoring a draft without a saved chip keeps a typed quote as text")
    func restoreDraftWithoutSavedChip() {
        let model = ChatInputModel()
        model.restore("> digitada\nresposta")
        #expect(model.quote == nil)
        #expect(model.text == "> digitada\nresposta")
    }

    @Test("a message that could not be saved comes back with its quote as a chip, without id")
    func restoreFailedMessageSplitsQuote() {
        let model = ChatInputModel()
        model.restore("> Lu: foto\nresposta", splitsQuote: true)
        #expect(model.quote == ChatInputQuote(author: "Lu", text: "foto", block: "> Lu: foto", quotedMessageId: nil, removable: true))
        #expect(model.text == "resposta")
    }

    @Test("a restored chip whose body is only the quote has an empty field")
    func restoreChipWithoutAnswer() {
        let model = ChatInputModel()
        let saved = ChatInputQuote(author: nil, text: "texto", block: "> texto", quotedMessageId: nil, removable: true)
        model.restore("> texto", savedQuote: saved)
        #expect(model.quote == saved)
        #expect(model.text == "")
    }
}
