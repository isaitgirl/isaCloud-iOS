//
//  ChatInputBar.swift
//  Monal
//
//  isaCloud: the chat input bar, rendered from ChatInputModel. The ChatView owns the actions (send, upload, edit).
//

import AVFoundation
import SwiftUI

struct ChatInputBar: View {
    @ObservedObject var model: ChatInputModel
    var onSend: () -> Void
    var onSaveEdit: () -> Void
    var onCancelEdit: () -> Void
    var onAttachPhotos: () -> Void
    /// isaCloud: opens the camera; the item is only offered on devices with a camera
    var onAttachCamera: () -> Void
    var onAttachFile: () -> Void
    /// isaCloud: attaches the image on the clipboard; the item is only offered while the clipboard has one
    var onPasteImage: () -> Void = {}
    var onSearchGif: () -> Void
    /// isaCloud: opens the sticker sheet (favorites, all, create); see Stickers.swift
    var onPickSticker: () -> Void = {}
    var onShareLocation: () -> Void
    /// isaCloud: opens the sheet that creates a poll (PollViews.swift); the item is only offered in a group or channel with occupant-id
    var onCreatePoll: () -> Void = {}
    var showsPollItem: Bool = false
    //isaCloud supervision: the chat is of a supervised account; GIF, location and conference are not offered (see docs/plano-restricoes-conta-supervisionada-ios.md, section 3)
    var isaCloudSupervised: Bool = false
    /// isaCloud: creates a video conference (IsaCloudConference.swift) and puts its link in the field
    var onCreateConference: () -> Void
    var onRemoveAttachment: (Int) -> Void
    var onSendRecording: (URL) -> Void
    /// isaCloud: the nicks offered for "@" in a group or channel (none in a 1:1 chat)
    var mentionCandidates: () -> [String] = { [] }
    /// isaCloud: the text size of the chat (see ChatTextSize), used by the floating "sending" capsule; the field keeps the system size
    var sendingHintTypeSize: DynamicTypeSize = .large
    /// isaCloud: scheduled messages (ScheduledMessages.swift): the menu of the send button and the strip above the field. Only in a 1:1 chat
    /// whose server has the feature, and only while connected (the answer of the server is needed)
    var scheduleAvailable: Bool = false
    /// isaCloud: schedules the text of the field for a time (the chat clears the field when the server has it)
    var onSchedule: (Date) -> Void = { _ in }
    /// isaCloud: the messages of this chat still waiting on the server (the strip and its list)
    var scheduledRows: [ScheduledMessageRow] = []
    var onCancelScheduled: (ScheduledMessageRow) -> Void = { _ in }
    @State private var pressStart: Date?
    @State private var showNoClipboardImage = false
    @State private var showMicrophoneDenied = false
    @State private var showScheduledList = false
    @State private var showScheduleDatePicker = false

    private var textBinding: Binding<String> {
        Binding(get: { model.text }, set: { model.setText($0) })
    }

    var body: some View {
        VStack(spacing: 6) {
            if model.edit != nil {
                editBanner
            }
            if !model.attachments.isEmpty {
                attachmentsRow
            }
            if model.recording == nil {
                mentionSuggestions
            }
            if model.recording == nil && !scheduledRows.isEmpty {
                scheduledStrip
            }
            HStack(alignment: .bottom, spacing: 8) {
                //isaCloud: no clip while replying: a reply with media is not supported yet, and the field gets the room
                if model.edit == nil && model.recording == nil && model.quote == nil {
                    attachMenu
                }
                if model.recording != nil {
                    recordingStrip
                } else {
                    inputField
                }
                trailingButton
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.bar)
        .sheet(isPresented: $showScheduledList) {
            ScheduledMessagesSheet(rows: scheduledRows, onCancel: onCancelScheduled)
        }
        .sheet(isPresented: $showScheduleDatePicker) {
            ScheduleDatePickerSheet(onSchedule: onSchedule)
        }
        //isaCloud: the "sending" hint floats above the bar, so the chat does not move up and down while a file goes out
        .overlay(alignment: .top) {
            //isaCloud: a video being checked (before any attachment exists) shows the hint too
            if model.isUploading || model.preparing != nil {
                SendingHint(preparing: model.preparing).dynamicTypeSize(sendingHintTypeSize)
            } else if let notice = model.notice {
                SendingHint(notice: notice, isError: model.noticeIsError, actionTitle: model.noticeActionTitle, onAction: { model.runNoticeAction() })
                    .dynamicTypeSize(sendingHintTypeSize)
                    .transition(.opacity)
            }
        }
    }

    /// isaCloud: while a "@" word is typed, the matching people of the group or channel; tapping one puts the nick in its place
    @ViewBuilder
    private var mentionSuggestions: some View {
        if let query = MentionAutocomplete.query(in: model.text) {
            let names = MentionAutocomplete.suggestions(for: query, nicks: mentionCandidates(), ownNick: nil)
            if !names.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(names, id: \.self) { nick in
                            Button {
                                model.setText(MentionAutocomplete.replacing(query: query, with: nick, in: model.text))
                            } label: {
                                Text(nick)
                                    .font(.subheadline)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
        }
    }

    private var attachMenu: some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    onAttachCamera()
                } label: {
                    Label("Camera", systemImage: "camera")
                }
            }
            Button {
                onAttachPhotos()
            } label: {
                Label("Photos and videos", systemImage: "photo.on.rectangle")
            }
            //isaCloud: always offered; without an image on the clipboard it explains why nothing is attached
            Button {
                if UIPasteboard.general.hasImages {
                    onPasteImage()
                } else {
                    showNoClipboardImage = true
                }
            } label: {
                Label("Paste from clipboard", systemImage: "photo.on.rectangle")
            }
            Button {
                onAttachFile()
            } label: {
                Label("File", systemImage: "doc")
            }
            //isaCloud supervision: no GIF and no location in a supervised chat
            if !isaCloudSupervised {
                Button {
                    onSearchGif()
                } label: {
                    Label("GIF", systemImage: "play.rectangle")
                }
                Button {
                    onShareLocation()
                } label: {
                    Label("Location", systemImage: "location")
                }
            }
            //isaCloud: a poll, in a group or channel only (see PollViews.swift)
            if showsPollItem {
                Button {
                    onCreatePoll()
                } label: {
                    Label("Poll", systemImage: "chart.bar")
                }
            }
            //isaCloud supervision: the conference room is public, so a supervised chat does not create one
            if !isaCloudSupervised {
                Button {
                    onCreateConference()
                } label: {
                    Label("Create conference", systemImage: "video.badge.plus")
                }
            }
        } label: {
            Image(systemName: "paperclip")
                .font(.system(size: 20))
                .foregroundStyle(Color("isaCloudPink"))
                .frame(width: 36, height: 36)
                .accessibilityLabel("attach")
        }
        .alert("No image on the clipboard", isPresented: $showNoClipboardImage) {
            Button("OK", role: .cancel) {}
        }
    }

    private var inputField: some View {
        //isaCloud: the reply chip sits at the top of the same rounded box, above the answer
        VStack(alignment: .leading, spacing: 0) {
            if let quote = model.quote {
                quoteChip(quote)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            HStack(alignment: model.text.isEmpty ? .center : .bottom, spacing: 0) {
                //isaCloud: a UITextView (ChatTextInput): up to 6 lines, then it scrolls to the cursor. TextField(axis: .vertical) left the cursor
                //out of view past its line limit.
                ChatTextInput(text: textBinding, placeholder: NSLocalizedString("Type a message...", comment: "placeholder of the chat input"), maxLines: 6, focusToken: model.focusRequest)
                    .padding(.vertical, 10)
                    .padding(.leading, 12)
                //isaCloud: with text, the X clears it; with an empty field, the sticker shortcut takes its place (never both)
                if !model.text.isEmpty {
                    clearTextButton
                        .padding(.trailing, 8)
                        .padding(.bottom, 8)
                        .transition(.opacity)
                } else if model.edit == nil && model.attachments.isEmpty && model.quote == nil {
                    stickerShortcutButton
                        .padding(.trailing, 4)
                        .transition(.opacity)
                }
            }
        }
        .animation(.easeInOut(duration: 0.15), value: model.text.isEmpty)
        .animation(.easeInOut(duration: 0.15), value: model.quote)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
    }

    /// isaCloud: the reply chip: the arrow, the quoted author in bold and the start of the quoted text (two lines at most), and the X
    /// that cancels the reply (not on a fixed quote of a message being edited)
    private func quoteChip(_ quote: ChatInputQuote) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .font(.subheadline)
                .foregroundStyle(Color("isaCloudPink"))
                .accessibilityHidden(true)
            quoteText(quote)
                .font(.subheadline)
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(quoteAccessibilityLabel(quote))
            if quote.removable {
                Button {
                    model.cancelQuote()
                } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel reply")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14))
        .padding(6)
    }

    /// the author in bold, then the quoted text, in one Text (so it wraps and truncates as one line of text)
    private func quoteText(_ quote: ChatInputQuote) -> Text {
        if let author = quote.author {
            return Text(verbatim: author).bold() + Text(verbatim: ": " + quote.text)
        }
        return Text(verbatim: quote.text)
    }

    private func quoteAccessibilityLabel(_ quote: ChatInputQuote) -> String {
        if let author = quote.author {
            return String(format: NSLocalizedString("Replying to %@: %@", comment: "label of the reply chip above the field, with the author and the start of the quoted text"), author, quote.text)
        }
        return String(format: NSLocalizedString("Replying: %@", comment: "label of the reply chip above the field, without an author: the start of the quoted text"), quote.text)
    }

    /// shown in place of the text field while a voice message is recorded
    private var recordingStrip: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(.red)
                .frame(width: 10, height: 10)
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                Text(Self.formatted(model.recordingElapsed))
                    .font(.body.monospacedDigit())
            }
            Spacer()
            if model.recording == .holding {
                Text("Release to send")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Button {
                    model.discardRecording()
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(.red)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("Delete recording")
                .accessibilityIdentifier("deleteRecording")
                Button {
                    model.togglePauseRecording()
                } label: {
                    Image(systemName: model.recording == .paused ? "play.fill" : "pause.fill")
                        .foregroundStyle(Color("isaCloudPink"))
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel(model.recording == .paused ? "Resume recording" : "Pause recording")
                Button {
                    if let url = model.finishRecording() {
                        onSendRecording(url)
                    }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(IsaCloudBubbleColors.mine)
                }
                .accessibilityLabel("Send recording")
                .accessibilityIdentifier("sendRecording")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 40)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
    }

    private static func formatted(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// the microphone starts a voice message on touch down; a long press sends it on release, a short tap keeps it recording
    private var micGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard pressStart == nil else {
                    return
                }
                pressStart = Date()
                beginRecording(holding: true)
            }
            .onEnded { _ in
                let longPress = pressStart.map { Date().timeIntervalSince($0) >= 0.3 } ?? false
                pressStart = nil
                if let url = model.releaseMicrophone(afterLongPress: longPress) {
                    onSendRecording(url)
                }
            }
    }

    private func beginRecording(holding: Bool) {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            _ = model.startRecording(holding: holding)
        case .denied:
            showMicrophoneDenied = true
        default:
            // asked for the first time; the recording starts locked, because the finger may already be up
            AVAudioApplication.requestRecordPermission { granted in
                DispatchQueue.main.async {
                    if granted {
                        _ = model.startRecording(holding: false)
                    } else {
                        showMicrophoneDenied = true
                    }
                }
            }
        }
    }

    private var micButton: some View {
        Image(systemName: "mic.fill")
            .font(.system(size: 18))
            .foregroundStyle(IsaCloudBubbleColors.mineText)
            .frame(width: 40, height: 40)
            .background(IsaCloudBubbleColors.mine, in: Circle())
            .contentShape(Circle())
            .accessibilityLabel("microphone")
            .accessibilityAddTraits(.isButton)
            .gesture(micGesture)
            .alert("Microphone access is off", isPresented: $showMicrophoneDenied) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Allow isaCloud to use the microphone in Settings to send voice messages.")
            }
    }

    @ViewBuilder
    private var trailingButton: some View {
        //isaCloud: the microphone is ALWAYS the first child of this HStack, in the same position, and only the button after it
        //changes. The first version swapped the whole branch when the recording started (trailingAction goes from .send to
        //.microphone), which tore down the view under the finger: the drag ended at once and the app sent an empty audio before
        //the person could record (seen on 28/10/2026). Keep the microphone's identity stable; changing its branch again breaks it.
        HStack(spacing: 8) {
            //isaCloud: no microphone while replying (a reply with media is not supported yet); the send button takes its place.
            //Like the Android, the microphone shows only while there is nothing to send: once the person types (or adds a file),
            //the send button takes its place, so a text and an audio never go out together. During a recording trailingAction stays
            //.microphone (the field is hidden, nothing can be typed), so the microphone under the finger keeps its identity.
            if model.edit == nil && model.quote == nil && model.trailingAction == .microphone {
                micButton
            }
            switch model.trailingAction {
            case .send:
                sendButton
            case .saveEdit:
                Button(action: onSaveEdit) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(IsaCloudBubbleColors.mineText)
                        .frame(width: 40, height: 40)
                        .background(IsaCloudBubbleColors.mine, in: Circle())
                }
                .accessibilityIdentifier("checkmark")
            case .microphone:
                //isaCloud: replying with nothing written yet: the send button shows, dimmed, until there is an answer
                if model.quote != nil && model.recording == nil {
                    sendButton
                        .disabled(true)
                        .opacity(0.4)
                }
            }
        }
    }

    /// isaCloud: the send button. Long press opens the schedule menu, only when the text can be scheduled (see canSchedule); the button is the same either way.
    /// A Menu with primaryAction, not .contextMenu: the context menu lifted the button as a preview and moved it (and the menu) to the top third of
    /// the chat (seen on the .dev, 27/11/2026). The Menu opens anchored at the button and a tap still sends
    @ViewBuilder
    private var sendButton: some View {
        if canSchedule {
            Menu {
                Button {
                    onSchedule(Date().addingTimeInterval(5 * 60))
                } label: {
                    Label("In 5 minutes", systemImage: "clock")
                }
                Button {
                    onSchedule(Date().addingTimeInterval(30 * 60))
                } label: {
                    Label("In 30 minutes", systemImage: "clock")
                }
                Button {
                    onSchedule(Date().addingTimeInterval(60 * 60))
                } label: {
                    Label("In 1 hour", systemImage: "clock")
                }
                Button {
                    showScheduleDatePicker = true
                } label: {
                    Label("Choose date and time…", systemImage: "calendar")
                }
            } label: {
                sendButtonImage
            } primaryAction: {
                onSend()
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel("arrowSend")
        } else {
            Button(action: onSend) {
                sendButtonImage
            }
            .accessibilityLabel("arrowSend")
        }
    }

    private var sendButtonImage: some View {
        Image(systemName: "arrow.up")
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(IsaCloudBubbleColors.mineText)
            .frame(width: 40, height: 40)
            .background(IsaCloudBubbleColors.mine, in: Circle())
    }

    /// isaCloud: a text can be scheduled: the chat allows it, the field has text and nothing else is going out with it (no attachment or edit).
    /// A reply can be scheduled: its quote goes in the scheduled text (see composedText)
    private var canSchedule: Bool {
        scheduleAvailable && model.edit == nil && model.attachments.isEmpty
            && !model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// isaCloud: "N scheduled messages · HH:MM" above the field (the earliest time); a tap opens the list
    private var scheduledStrip: some View {
        let earliest = scheduledRows.map(\.scheduledAt).min() ?? Date()
        let time = ScheduledMessages.timeText(earliest)
        let text = scheduledRows.count == 1
            ? String(format: NSLocalizedString("%d scheduled message · %@", comment: "strip above the field when one message is scheduled in this chat: the count and the time of the earliest"), scheduledRows.count, time)
            : String(format: NSLocalizedString("%d scheduled messages · %@", comment: "strip above the field when more messages are scheduled in this chat: the count and the time of the earliest"), scheduledRows.count, time)
        return Button {
            showScheduledList = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "clock")
                Text(text)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
        }
        .buttonStyle(.plain)
    }

    private var clearTextButton: some View {
        Button {
            model.setText("")
        } label: {
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.secondary)
        }
        .accessibilityLabel("Clear text")
        .accessibilityIdentifier("clearTextButton")
    }

    /// isaCloud: shown in the empty field, at the place of the clear button: a shortcut to the sticker sheet (the only way in: the paperclip menu has no Stickers item since build 123)
    private var stickerShortcutButton: some View {
        Button {
            onPickSticker()
        } label: {
            //isaCloud: our own drawing (Images.xcassets/StickerIcon, a template SVG): SF Symbols has no sticker
            Image("StickerIcon")
                .resizable()
                .frame(width: 26, height: 26)
                .foregroundStyle(Color("isaCloudPink"))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Stickers")
        .accessibilityIdentifier("stickerShortcutButton")
    }

    private var editBanner: some View {
        HStack {
            Image(systemName: "pencil")
                .foregroundStyle(Color("isaCloudPink"))
            Text("Editing message")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            Button(action: onCancelEdit) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("Cancel edit")
        }
        .padding(.horizontal, 12)
    }

    private var attachmentsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(model.attachments.enumerated()), id: \.offset) { index, attachment in
                    ZStack(alignment: .topTrailing) {
                        attachmentPreview(attachment)
                        Button {
                            onRemoveAttachment(index)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.6))
                        }
                        .accessibilityLabel("Remove attachment")
                        .offset(x: 6, y: -6)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
        }
    }

    @ViewBuilder
    private func attachmentPreview(_ attachment: ChatInputAttachment) -> some View {
        if attachment.kind == .file {
            VStack(spacing: 4) {
                Image(systemName: "doc.fill")
                    .font(.title2)
                Text(attachment.url.lastPathComponent)
                    .font(.caption2)
                    .lineLimit(1)
                    .frame(maxWidth: 80)
            }
            .frame(width: 80, height: 64)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
        } else {
            Image(uiImage: thumbnail(for: attachment.url))
                .resizable()
                .scaledToFill()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private func thumbnail(for url: URL) -> UIImage {
        return UIImage(contentsOfFile: url.path) ?? UIImage(systemName: "photo") ?? UIImage()
    }
}

/// isaCloud: while a file is uploaded to be sent, a capsule floating above the input says so (the top spinner alone is easy to miss).
/// It is filled with the chat background color (white, black in dark mode), with a soft shadow, and takes no room in the layout.
/// Its text follows the text size of the chat, which the caller sets with `dynamicTypeSize`.
private struct SendingHint: View {
    /// how far above the top of the bar the capsule floats (its height plus a gap), scaled with the text size
    @ScaledMetric private var lift: CGFloat = 38
    /// isaCloud: the gap between the bottom of the notice with a button and the top of the bar (that notice may take more lines,
    /// so it is placed by its bottom and grows upwards, never over the input)
    @ScaledMetric private var actionGap: CGFloat = 10
    /// isaCloud: a short notice (ChatInputModel.showNotice) instead of "Sending...": a check mark in place of the spinner
    var notice: String? = nil
    /// isaCloud: the notice is a failure: an exclamation mark and red text, and it may take two lines on a narrow screen
    var isError: Bool = false
    /// isaCloud: a button at the end of the notice (its title), and what it does; the notice then takes taps
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil
    /// isaCloud: a photo is being resized before the upload: "Preparing photo" (or "Preparing N of M") in place of "Sending..."
    var preparing: ChatInputPreparing? = nil

    private var hasAction: Bool { notice != nil && !isError && actionTitle != nil }

    /// isaCloud: a capsule; the notice with a button may take two lines, so it is a rounded rectangle
    private var shape: AnyShape {
        hasAction ? AnyShape(RoundedRectangle(cornerRadius: 18, style: .continuous)) : AnyShape(Capsule())
    }

    var body: some View {
        HStack(spacing: 8) {
            if let notice {
                if isError {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(Color(uiColor: .systemRed))
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(Color(uiColor: .systemRed))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    //isaCloud: a notice with a button is bigger (a larger font, darker text, more padding) so it is easy to read and to tap
                    Image(systemName: "checkmark.circle.fill")
                        .font(hasAction ? .body : .footnote)
                        .foregroundStyle(hasAction ? Color("isaCloudPink") : .secondary)
                    Text(notice)
                        .font(hasAction ? .subheadline : .footnote)
                        .foregroundStyle(hasAction ? .primary : .secondary)
                        //isaCloud: the notice with a button wraps to more lines instead of being cut with "..."
                        .fixedSize(horizontal: false, vertical: hasAction)
                        .multilineTextAlignment(.leading)
                    if let actionTitle {
                        Button(action: { onAction?() }) {
                            Text(actionTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color("isaCloudPink"))
                                .fixedSize()    //isaCloud: "Ver" never shrinks; the notice text wraps instead
                                .padding(.vertical, 4)
                                .padding(.leading, 8)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                ProgressView()
                    .controlSize(.small)
                if let preparing {
                    Text(preparing.isVideo
                         ? NSLocalizedString("Preparing video...", comment: "hint above the input while a video is converted before the upload")
                         : preparing.total > 1
                         ? String(format: NSLocalizedString("Preparing %d of %d...", comment: "hint above the input while photos are resized before the upload: photo number and count of photos"), preparing.current, preparing.total)
                         : NSLocalizedString("Preparing photo...", comment: "hint above the input while a photo is resized before the upload"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Sending...")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, hasAction ? 18 : 12)
        .padding(.vertical, hasAction ? 10 : 6)
        .background(Color(uiColor: .systemBackground), in: shape)
        .overlay(shape.stroke(Color(uiColor: .separator), lineWidth: 0.5))
        .shadow(color: .black.opacity(hasAction ? 0.18 : 0.12), radius: hasAction ? 10 : 6, y: 2)
        //isaCloud: the notice with a button keeps a margin from the screen edges, and its bottom sits above the bar
        .padding(.horizontal, hasAction ? 16 : 0)
        .alignmentGuide(.top) { d in hasAction ? d[.bottom] + actionGap : d[.top] }
        .offset(y: hasAction ? 0 : -lift)
        //isaCloud: a notice with a button takes taps; the others let the taps go through to the chat as before
        .allowsHitTesting(actionTitle != nil)
    }
}
