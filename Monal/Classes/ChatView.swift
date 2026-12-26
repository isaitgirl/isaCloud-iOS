//
//  ChatView.swift
//  Monal
//
//  Created by Thilo Molitor on 05.09.24.
//  Copyright © 2024 monal-im.org. All rights reserved.
//

import FrameUp
import ExyteChat
import ExyteMediaPicker
import CoreLocation
import AVFoundation
import UniformTypeIdentifiers
typealias ExyteChatView = ExyteChat.ChatView


/*
struct MonalViewDefaults: ViewModifier {
    @Binding public var alertPrompt: AlertPrompt?
    
    public func body(content: Content) -> some View {
        content
            //TODO: modernize alert prompt usage in all other swiftui files to be in line with this implementation here
            //TODO: e.g. non-hardcoded dismiss button text and usage of optionalMappedToBool and dismissCallback
            .alert(isPresented: $alertPrompt.optionalMappedToBool()) {
                let callback = alertPrompt!.dismissCallback
                return Alert(title: alertPrompt!.title, message: alertPrompt!.message, dismissButton:.default(alertPrompt!.dismissLabel, action: {
                    if let callback = callback {
                        callback()
                    }
                }))
            }
    }
}

private struct AssociatedMonalViewKeys {
    static var AlertPromptKey = "ml_alertPromptKey"
}

extension View {
    func addMonalViewDefaults() -> some View {
        //see https://medium.com/@marcosantadev/stored-properties-in-swift-extensions-615d4c5a9a58
        modifier(MonalViewDefaults(alertPrompt:Binding(
            get: {
                print("Getter called...")
                return AlertPrompt(
                    title: Text("No OMEMO keys found"),
                    message: Text("This contact may not support OMEMO encrypted messages. Please try to enable encryption again in a few seconds, if you think this is wrong."),
                    dismissLabel: Text("Disable Encryption")
                )
//                 guard let value = objc_getAssociatedObject(self, &AssociatedMonalViewKeys.AlertPromptKey) as? AlertPrompt else {
//                     return nil
//                 }
//                 return value
            },
            set: {
                print("Setting: \(String(describing:$0))")
                if let value = $0 {
                    objc_setAssociatedObject(self, &AssociatedMonalViewKeys.AlertPromptKey, value, objc_AssociationPolicy.OBJC_ASSOCIATION_RETAIN_NONATOMIC)
                } else {
                    objc_setAssociatedObject(self, &AssociatedMonalViewKeys.AlertPromptKey, nil, objc_AssociationPolicy.OBJC_ASSOCIATION_RETAIN_NONATOMIC)
                }
            }
        )))
    }
}

protocol MonalView: View {
    associatedtype Content: View
    @ViewBuilder var content: Self.Content { get }
}

extension MonalView {
    var body: some View {
        content
            .addMonalViewDefaults()
    }
    
    func showAlert(_ prompt: AlertPrompt) {
        objc_setAssociatedObject(self, &AssociatedMonalViewKeys.AlertPromptKey, prompt, objc_AssociationPolicy.OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        content.id(UUID())
    }
}
*/

class ChatViewDefaultsDB: ObservableObject {
    @defaultsDB("SendLastChatState")
    var sendLastChatState: Bool

    @defaultsDB("showKeyboardOnChatOpen")
    var showKeyboardOnChatOpen: Bool

    @defaultsDB("ShowURLPreview")
    var showURLPreview: Bool

    @defaultsDB("ShowGeoLocation")
    var showGeoLocation: Bool

    //isaCloud: reactions as round bubbles over the top corner of the message bubble instead of capsules in its footer
    //(Settings > User Interface > Appearance)
    @defaultsDB("reactionsAboveMessages")
    var reactionsAboveMessages: Bool

    //isaCloud: text size inside the chats, a step relative to the system text size (see ChatTextSize)
    @defaultsDB("chatTextSizeStep")
    var chatTextSizeStep: Int

    //isaCloud: colours of the messages the user sends, "#RRGGBB" (empty = the isaCloud default, see IsaCloudBubbleColors)
    @defaultsDB("ownBubbleColorHex")
    var ownBubbleColorHex: String

    @defaultsDB("ownBubbleTextColorHex")
    var ownBubbleTextColorHex: String
}

/// isaCloud: the text size inside the chats (bubbles, names, quotes, reactions, time, input bar), as a step relative to the
/// system text size: 0 ("Padrão") is the size the system has, -1 one category smaller, 3 three categories bigger.
/// The steps stop at the smallest and the biggest category the system has.
enum ChatTextSize {
    /// the steps offered in Settings > User Interface > Appearance, in order
    static let steps = [-1, 0, 1, 2, 3]

    static func dynamicTypeSize(system: DynamicTypeSize, step: Int) -> DynamicTypeSize {
        let all = DynamicTypeSize.allCases
        let index = (all.firstIndex(of: system) ?? 3) + step
        return all[min(max(index, 0), all.count - 1)]
    }

    /// the font of the text of a message (15 pt at the system size, like the library's default)
    static func messageFont(system: DynamicTypeSize, step: Int) -> UIFont {
        scaledFont(15, system: system, step: step)
    }

    /// the font of the time under a message (10 pt at the system size, like the library's default)
    static func timeFont(system: DynamicTypeSize, step: Int) -> UIFont {
        scaledFont(10, system: system, step: step)
    }

    private static func scaledFont(_ size: CGFloat, system: DynamicTypeSize, step: Int) -> UIFont {
        let category = contentSizeCategory(dynamicTypeSize(system: system, step: step))
        return UIFontMetrics.default.scaledFont(for: UIFont.systemFont(ofSize: size), compatibleWith: UITraitCollection(preferredContentSizeCategory: category))
    }

    private static func contentSizeCategory(_ size: DynamicTypeSize) -> UIContentSizeCategory {
        switch size {
        case .xSmall: return .extraSmall
        case .small: return .small
        case .medium: return .medium
        case .large: return .large
        case .xLarge: return .extraLarge
        case .xxLarge: return .extraExtraLarge
        case .xxxLarge: return .extraExtraExtraLarge
        case .accessibility1: return .accessibilityMedium
        case .accessibility2: return .accessibilityLarge
        case .accessibility3: return .accessibilityExtraLarge
        case .accessibility4: return .accessibilityExtraExtraLarge
        case .accessibility5: return .accessibilityExtraExtraExtraLarge
        @unknown default: return .large
        }
    }
}

struct ChatView: View {
    @Environment(\.presentationMode) private var presentationMode
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize      //isaCloud: the system text size, see ChatTextSize
    @ObservedObject var chatViewDefaultsDB = ChatViewDefaultsDB()
    
    private var account: xmpp
    @StateObject var voipProcessor: ObservableKVOWrapper<MLVoIPProcessor>
    @StateObject var contact: ObservableKVOWrapper<MLContact>
    @State private var selectedContactForContactDetails: ObservableKVOWrapper<MLContact>?
    @State var alertPrompt: AlertPrompt?      //isaCloud: not private, TranscriptionUI.swift shows its hint with it
    @State private var confirmationPrompt: ConfirmationPrompt?
    @State private var plainSendPrompt = false      //isaCloud: the "send without encryption this time" alert (see askToSendWithoutEncryption)
    @State private var plainSendAction: (() -> Void)? = nil
    @State private var plainSendDestinationPending = false      //isaCloud: the destination of that alert has not accepted yet (its title and text)
    @State private var plainSendCancelAction: (() -> Void)? = nil
    @State private var showDisableEncryptionDialog = false        //isaCloud: anchored to the lock button, see the toolbar
    @State private var waitingForAcceptance = false      //isaCloud: a 1:1 contact that has not accepted yet and has no keys: the line above the input says so
    @StateObject private var overlay = LoadingOverlayState()
    @State private var moderationReason = "Spam"
    @State private var isEditingReason = false
    @State private var blockOnModeration = true
    @State private var messageToModerate: MLMessage?
    // The initial value must not be nil. Otherwise background image rendering won't work correctly.
    // The actual initialization happens in onAppear. It can safely be nil then.
    @State private var backgroundImage: UIImage? = UIImage(systemName: "circle")
    @State var messages: [ChatViewMessage] = []
    /// isaCloud: a voice message, after the quote in the field (if any). Asks first when the contact has not accepted yet (see askToSendWithoutEncryption)
    private func sendRecording(_ url: URL, plain: Bool = false) {
        if !plain && needsPlainSendPrompt() {
            askToSendWithoutEncryption { sendRecording(url, plain: true) }
            return
        }
        Task {
            //isaCloud: the quote in the field is the reply the person was writing, and the audio is that reply: the quote goes
            //first, marked with the microphone so the reader knows an audio follows, and the audio right after, in order (the
            //server delivers and archives them in the order they arrive). The audio itself can not carry the quote: its body is
            //the file address, and the database has no caption field (see docs/decisoes.md).
            //isaCloud: the reply chip goes with the audio too: its block is the start of the body, and its id goes with the message
            let draftText = inputModel.composedText.trimmingCharacters(in: .whitespacesAndNewlines)
            let draftQuotedMessageId = inputModel.quote?.quotedMessageId
            if !draftText.isEmpty {
                let body = draftText.hasPrefix(">") ? draftText + "\n🎤" : draftText
                inputModel.clearComposition()
                sendTextAtOnce(body, quotedMessageId: draftQuotedMessageId, plain: plain)
                //the quote left the field: the stored draft has to go with it, or it comes back the next time the chat opens
                //read on the main actor first: the closure below runs on another thread (and the wrapper needs explicit types)
                let draftContactJid: String = self.contact.contactJid
                let draftAccountID: NSNumber = self.account.accountID
                ChatInputQuoteStore.save(nil, accountID: draftAccountID, jid: draftContactJid)
                DispatchQueue.global(qos: .userInitiated).async {
                    DataLayer.sharedInstance().saveMessageDraft(draftContactJid, forAccount: draftAccountID, withComment: "")
                }
            }
            //isaCloud: the audio is on the screen at once and goes up in the background (see PendingUploadQueue)
            enqueueUpload(url, plain: plain)
        }
    }

    /// isaCloud: saves and sends the text messages one after the other, in the order they were sent (see sendTextAtOnce)
    private static let sendQueue = DispatchQueue(label: "im.monal.chatview.send", qos: .userInitiated)
    @State var queuedNewMessages: [ChatViewMessage] = []
    @State private var mucPersonCount = 0      //isaCloud: members of a group / participants of a channel, shown under the name
    @State private var voiceRequests: [[String: AnyObject]] = []
    @State private var isLoadingMamHistory = false
    @State private var messageInsertionTimer: Timer?
    @State private var ownRole = kMucRoleNone
    @StateObject var inputModel = ChatInputModel()
    @State private var showMediaPicker = false
    @State private var showCamera = false
    @State private var showCameraPermissionAlert = false
    //isaCloud: the alert for a gallery video that the server limit does not allow (the text is the alert title)
    @State private var serverLimitAlertMessage: String? = nil
    //isaCloud: the messages of this chat waiting on the server (ScheduledMessages.swift) and the alert of a scheduling or cancel the server refused
    @State private var scheduledRows: [ScheduledMessageRow] = []
    @State private var scheduledAlertMessage: String? = nil
    //isaCloud: the GIF picker is an item sheet: the mode (plain GIF, or "With GIF" from the sticker sheet with the Sticker switch on) travels with the
    //presentation itself. A separate flag read only inside the sheet content was not tracked by the chat's body, so the first opening saw the old value.
    private enum GifPickerMode: Int, Identifiable {
        case gif
        case sticker
        var id: Int { rawValue }
    }
    @State private var gifPickerMode: GifPickerMode? = nil
    //isaCloud: the sticker sheet (Stickers.swift): a tap there sends the sticker at once
    @State private var showStickerPicker = false
    @State private var showLocationPicker = false
    //isaCloud supervision: the account of this chat is supervised (no GIF, location, conference or link previews); recalculated when the circles change
    @State private var isaCloudSupervised = false
    //isaCloud: the sheet that creates a poll (PollViews.swift), and the poll of the message whose closing the user is asked to confirm
    @State private var showCreatePoll = false
    @State private var pollToClose: MLMessage? = nil
    @State private var showClosePollDialog = false
    @State private var creatingConference = false      //isaCloud: a room is being created; a second tap is ignored until it answers
    //isaCloud: the public link of a conference whose host note was written here; once it is sent, a notice offers the notes to self
    @State private var conferenceLinkAwaitingSend: String? = nil
    @State private var showFileImporter = false
    @State private var editSaveClosure: ((String) -> Void)?
    @State private var isTyping = false
    @State private var typingTimer: Timer?

    /// isaCloud: what the picker of destinations forwards: a text, or a file (its message, read again from the database before it is sent)
    private enum ForwardedItem {
        case text(String)
        case file(messageDBId: NSNumber, message: MLMessage)
    }
    @State private var messageToForward: ForwardedItem?       //isaCloud: what is being forwarded (the picker of destinations is shown while it is set)
    /// isaCloud: a copy of a file (audio, document) that the share sheet is showing; the copy is in its own temporary folder
    private struct SharedFileCopy: Identifiable {
        let id = UUID()
        let url: URL
    }
    @State private var fileToShare: SharedFileCopy?
    //isaCloud: the temporary folder of the last copy shared, removed when the share sheet closes (the item is cleared before onDismiss runs)
    @State private var sharedCopyFolder: URL?
    //isaCloud: opened from the search in the messages: the chat shows this message in the middle of the screen (nil: the newest ones as always)
    @State private var jumpToHistoryId: NSNumber?
    @State private var jumpScrollParams: ScrollToParams?
    //isaCloud: true from the moment a jump is known to come until it has settled (the previews are fetched and the list scrolls there)
    @State private var isSettlingJump = false
    //isaCloud: the jump of a tap on a quote keeps the list in view (it only scrolls): hiding it there showed a blank chat for about a second
    @State private var jumpKeepsListVisible = false
    //isaCloud: the message a jump goes to glows for a moment once the list stops there (a tap on a quote or a search result; not the opening at the
    //first unread message, which has its own line). Set when the jump starts, used and cleared when it is over (see scrollToSearchedMessage())
    @State private var flashAfterJump: NSNumber?
    //isaCloud: which row glows (see JumpHighlightBand). A reference, like readMarker: the rows built by the first messageBuilder observe it
    @State private var jumpHighlight = JumpHighlight()
    //isaCloud: the first unread message when the chat opened: the "Read up to here" line is drawn above it. A reference, not a value:
    //the list of ExyteChat keeps the messageBuilder of its first render, and that closure must still see the id set later in onAppear
    @State private var readMarker = ReadMarker()
    //isaCloud: the latest scroll offset of the list (see onContentOffsetChange). A reference, not a value: it changes on every frame of a
    //scroll, and a @State would redraw the whole chat each time
    @State private var listOffset = ListOffset()
    //isaCloud: the "Loading…" capsule over the list, shown only when the jump takes a moment (see startJumpSafetyTimers())
    @State private var showJumpHint = false
    //isaCloud: the "Original message unavailable" notice, shown for quoteUnavailableDelay after a tap on a quote that has no message to jump to (see jumpToQuotedMessage())
    @State private var quoteNotice: QuoteNotice?
    @State private var quoteNoticeGeneration = 0      //isaCloud: a newer notice keeps its full time (the timer of an older one does not hide it)
    /// a chat is only opened at a message if it takes at most this many messages to get there from the newest ones
    static let maxMessagesToJumpOver = 3000
    //isaCloud: a group or channel opens at its first unread message, but at most this many messages back from the newest one
    static let maxUnreadMessagesToOpenAt = 200
    //isaCloud: timing of the jump to a message (see scrollToSearchedMessage() and startJumpSafetyTimers()). The first scroll goes by the estimated
    //height of the rows; the second one, later, corrects it once the rows were measured while the list was drawn. Then the list settles.
    static let jumpFirstScrollDelay: Double = 0.1
    static let jumpSecondScrollDelay: Double = 0.5
    static let jumpSecondScrollOffset: CGFloat = 0.5
    static let readMarkerExtraOffset: CGFloat = 220 //isaCloud: room left above the first unread message for the "Read up to here" line
    static let jumpSettleDelay: Double = 0.2 //after the second scroll: the list shows the target and the jump is over (~0.7 s in all)
    //isaCloud: the "Loading…" hint only if the jump takes more than jumpHintDelay, or if there is real work before the scroll (the database or the previews): then after jumpHintWorkDelay
    static let jumpHintDelay: Double = 1.2
    static let jumpHintWorkDelay: Double = 0.5
    static let jumpSafetyDelay: Double = 4.5 //the settling always ends here, even if the list never scrolls
    static let quoteUnavailableDelay: Double = 2.5 //isaCloud: how long the "Original message unavailable" notice stays
    static let jumpHighlightDuration: Double = 1.15 //isaCloud: the glow of the message a jump went to: 0.15 s in, held, then it fades out (see JumpHighlightBand)

    init(contact: ObservableKVOWrapper<MLContact>, jumpToHistoryId: NSNumber? = nil) {
        _jumpToHistoryId = State(wrappedValue: jumpToHistoryId)
        _flashAfterJump = State(wrappedValue: jumpToHistoryId)      //isaCloud: the message found by the search glows once the chat is there
        _isSettlingJump = State(wrappedValue: jumpToHistoryId != nil)
        _contact = StateObject(wrappedValue:contact)
        _voipProcessor = StateObject(wrappedValue:ObservableKVOWrapper((UIApplication.shared.delegate as! MonalAppDelegate).voipProcessor!))
        account = contact.obj.account!
        //isaCloud supervision: known before the first frame, so no link preview starts in a supervised chat before onAppear
        _isaCloudSupervised = State(wrappedValue: IsaCloudSupervision.isSupervised(accountID: contact.obj.accountID))
    }

    enum MessageAction: MessageMenuAction {
        case copy, quote, forward, share, edit, retract, moderate, delete, resend
        //isaCloud: shows why a message failed (the "!" alone said nothing), see MessageSendError
        case showError
        //isaCloud: a received sticker goes to the sticker library (Stickers.swift)
        case saveSticker
        //isaCloud: the creator closes its poll (<poll-closed>, see PollCardRules.canClose)
        case closePoll
        //isaCloud: on-device transcription of an audio message (see TranscriptionUI)
        case transcribe, copyTranscription, cancelTranscription

        func title() -> String {
            switch self {
                case .copy:
                    NSLocalizedString("Copy", comment: "message menu")
                case .closePoll:
                    NSLocalizedString("Close poll", comment: "message menu: the creator of a poll closes it, its results freeze for everyone")
                case .transcribe:
                    NSLocalizedString("Transcribe", comment: "message menu: transcribes the audio of the message on the device")
                case .copyTranscription:
                    NSLocalizedString("Copy transcription", comment: "message menu: copies the text of the on-device transcription")
                case .cancelTranscription:
                    NSLocalizedString("Cancel transcription", comment: "message menu: stops the on-device transcription in progress")
                case .saveSticker:
                    NSLocalizedString("Save sticker", comment: "message menu: copies the sticker of the message to the sticker library")
                case .quote:
                    NSLocalizedString("Reply", comment: "message menu: quote the message in the input")
                case .forward:
                    NSLocalizedString("Forward…", comment: "message menu: send the message to other chats")
                case .share:
                    NSLocalizedString("Share…", comment: "message menu: opens the share sheet with the media or file of the message")
                case .edit:
                    NSLocalizedString("Edit", comment: "message menu")
                case .retract:
                    NSLocalizedString("Retract", comment: "message menu")
                case .moderate:
                    NSLocalizedString("Moderate", comment: "message menu: moderator removes a message in a group or channel")
                case .delete:
                    NSLocalizedString("Delete Locally", comment: "message menu: removes the message from this device only")
                case .resend:
                    NSLocalizedString("Resend", comment: "message menu: sends a message that failed again")
                case .showError:
                    NSLocalizedString("Show error", comment: "message menu: shows why a message could not be sent")
            }
        }

        func icon() -> Image {
            switch self {
                case .copy:
                    Image(systemName: "doc.on.doc")
                case .closePoll:
                    Image(systemName: "checkmark.circle")
                case .transcribe:
                    Image(systemName: "waveform")
                case .copyTranscription:
                    Image(systemName: "doc.on.doc")
                case .cancelTranscription:
                    Image(systemName: "stop.circle")
                case .saveSticker:
                    Image(systemName: "face.smiling")
                case .quote:
                    Image(systemName: "arrowshape.turn.up.left")
                case .forward:
                    Image(systemName: "arrowshape.turn.up.right")
                case .share:
                    Image(systemName: "square.and.arrow.up")
                case .edit:
                    if #available(iOS 18.0, macCatalyst 18.0, *) {
                        Image(systemName: "bubble.and.pencil")
                    } else {
                        Image(systemName: "square.and.pencil")
                    }
                case .retract, .moderate:
                    Image(systemName: "arrow.uturn.backward.circle")
                case .delete:
                    Image(systemName: "trash")
                case .resend:
                    Image(systemName: "paperplane")
                case .showError:
                    Image(systemName: "exclamationmark.circle")
            }
        }

        static func menuItems(for message: ExyteChat.Message) -> [MessageAction] {
            //isaCloud: an attachment on its way (see PendingUpload): only the failed one has actions, to resend or to delete it
            if let upload = (message as! ChatViewMessage).pendingUpload {
                guard let failure = upload.failure else {
                    return [.delete]
                }
                return failure.canResend ? [.showError, .resend, .delete] : [.showError, .delete]
            }
            //isaCloud: a message on its way is not saved yet, so only its text can be copied (no edit, retract, forward, quote or resend)
            if (message as! ChatViewMessage).isPending {
                return message.hasText ? [.copy] : []
            }
            let mlMessage = (message as! ChatViewMessage).innerMessage.obj
            let contact = mlMessage.chatContact
            let account = contact.account!
            if mlMessage.retracted {
                return [.delete]
            }
            if case .error = message.status {
                return [.showError, .resend, .delete]
            }
            var availableActions: [MessageAction] = []
            if message.hasText {
                availableActions.append(.copy)
            }
            //isaCloud: a message without text (photo, video, audio, file, location) can be replied to as well, quoting a label
            //(TEMPORARY, until Monal implements XEP-0461: see ChatViewMessage.replyQuoteText)
            if (message as! ChatViewMessage).replyQuoteText != nil {
                availableActions.append(.quote)
            }

            //isaCloud: forwarding (texts and files)
            var hasSendError = false
            if case .error = message.status {
                hasSendError = true
            }
            if (mlMessage.messageType == kMessageTypeText || mlMessage.messageType == kMessageTypeUrl)
                && MessageForward.canForward(text: mlMessage.messageText, isRetracted: mlMessage.retracted, hasSendError: hasSendError) {
                availableActions.append(.forward)
            } else if mlMessage.messageType == kMessageTypeFiletransfer
                && MessageForward.canForwardFile(isRetracted: mlMessage.retracted, hasSendError: hasSendError) {
                availableActions.append(.forward)
            }

            //isaCloud: sharing a file that is on the device (photo, GIF, video, audio, document): the share sheet offers Save Image, Save to Files...
            //(the state is read with an explicit type, as in ChatViewMessage.files)
            if mlMessage.messageType == kMessageTypeFiletransfer,
               let fileInfo = (message as! ChatViewMessage).fileInfo,
               (fileInfo.downloadState as DownloadState.RawValue) == DownloadState.complete.rawValue {
                availableActions.append(.share)
            }

            //isaCloud: a downloaded sticker can be kept in the sticker library (Stickers.swift)
            if mlMessage.isSticker,
               let fileInfo = (message as! ChatViewMessage).fileInfo,
               (fileInfo.downloadState as DownloadState.RawValue) == DownloadState.complete.rawValue {
                availableActions.append(.saveSticker)
            }

            //isaCloud: on-device transcription of an audio message (see TranscriptionUI.menuActions)
            availableActions.append(contentsOf: TranscriptionUI.menuActions(for: message as! ChatViewMessage))

            //isaCloud: a poll (or its closing) cannot be edited: see PollCardRules.allowsEdit
            if !mlMessage.inbound && DataLayer.sharedInstance().checkLMCEligible(mlMessage.messageDBId, encrypted: mlMessage.encrypted || contact.isEncrypted, historyBaseID: nil) && PollCardRules.allowsEdit(hasPoll: mlMessage.poll != nil, hasClosing: mlMessage.pollClosed != nil) {
                availableActions.append(.edit)
            }

            //isaCloud: our own poll is closed from its menu, while it is open (the confirmation is asked by the chat, see closePoll(_:))
            if PollCardRules.canClose(isOwn: !mlMessage.inbound, hasPoll: mlMessage.poll != nil, isFrozen: mlMessage.pollClosed != nil, isEnded: mlMessage.pollClosedAt != nil, isMuc: mlMessage.isMuc, roomHasOccupantId: account.mucProcessor.getRoomFeatures(forMuc: contact.contactJid).contains("urn:xmpp:occupant-id:0"), isPending: false) {
                availableActions.append(.closePoll)
            }

            if !mlMessage.inbound && (!mlMessage.isMuc || mlMessage.stanzaId != nil) {
                availableActions.append(.retract)
            }
            else if mlMessage.isMuc && mlMessage.stanzaId != nil && kMucRoleModerator.isEqual(DataLayer.sharedInstance().getOwnRole(inGroupOrChannel: contact)) && account.mucProcessor.getRoomFeatures(forMuc: contact.contactJid).contains("urn:xmpp:message-moderate:1") {
                availableActions.append(.moderate)
            } else {
                availableActions.append(.delete)
            }

            return availableActions
        }
    }

    private func showCannotEncryptAlert(_ show: Bool) {
        if show {
            DDLogVerbose("Showing cannot encrypt alert...")
            alertPrompt = AlertPrompt(
                title: Text("Encryption Not Supported"),
                message: Text("This contact does not appear to have any devices that support encryption, please try again later if you think this is wrong."),
                dismissLabel: Text("Close")
            )
        } else {
            alertPrompt = nil
        }
    }
    
    private func showShouldDisableEncryptionConfirmation(_ show: Bool) {
        //isaCloud: a dialog attached to the lock button itself instead of the root action sheet: on iOS 26+ the root one
        //came up as a popover on the navigation bar, cut down to one line
        DDLogVerbose("Showing should disable encryption confirmation: \(show)")
        showDisableEncryptionDialog = show
    }
    
    /// isaCloud: a 1:1 contact that has not accepted our request yet (see MLContact isSubscribedTo)
    private func isPendingContact() -> Bool {
        return !contact.isMuc && !contact.obj.isSubscribedTo
    }

    /// isaCloud: a 1:1 contact that has not accepted yet, is encrypted and has no keys: a message sent encrypted would go out without its text
    /// (MLOMEMO encryptMessage: sends only the placeholder body). Used before a send, so the text stays in the input if the person cancels
    private func isWaitingForAcceptance() -> Bool {
        return isWaitingForAcceptance(contact.obj)
    }

    /// isaCloud: the same check for any destination (forwarding goes to other chats), with the account of that destination
    private func isWaitingForAcceptance(_ target: MLContact) -> Bool {
        guard !target.isMuc, !target.isSubscribedTo, target.isEncrypted else {
            return false
        }
        guard let targetAccount = MLXMPPManager.sharedInstance().getEnabledAccount(forID: target.accountID) else {
            return false
        }
        return targetAccount.omemo.knownDevices(forAddressName: target.contactJid).count == 0
    }

    /// isaCloud: a 1:1 encrypted chat with no keys yet (pending or not): the send asks first, because it would go out without its text.
    /// Unlike isWaitingForAcceptance, it does not depend on the contact having accepted: a contact that accepted and has no keys yet is asked too
    private func needsPlainSendPrompt() -> Bool {
        return needsPlainSendPrompt(contact.obj)
    }

    private func needsPlainSendPrompt(_ target: MLContact) -> Bool {
        guard !target.isMuc, target.isEncrypted else {
            return false
        }
        guard let targetAccount = MLXMPPManager.sharedInstance().getEnabledAccount(forID: target.accountID) else {
            return false
        }
        return targetAccount.omemo.knownDevices(forAddressName: target.contactJid).count == 0
    }

    /// isaCloud: asks before sending to a contact that has no keys yet. The send goes out without encryption for this message only:
    /// the chat stays encrypted, and the setting is not changed. Cancel leaves the text and the attachments in the input.
    /// An alert (not an action sheet: the sheet showed at the top of the screen and cut the text off)
    /// destinationPending: the destination has not accepted our request yet (the alert says so); by default the chat itself
    private func askToSendWithoutEncryption(_ send: @escaping () -> Void, cancel: (() -> Void)? = nil, destinationPending: Bool? = nil) {
        plainSendAction = send
        plainSendCancelAction = cancel
        plainSendDestinationPending = destinationPending ?? isPendingContact()
        plainSendPrompt = true
    }

    private func checkOmemoSupport(withAlert showWarning: Bool) {
#if !DISABLE_OMEMO
        if DataLayer.sharedInstance().isAccountEnabled(contact.accountID) {
            var omemoDeviceForContactFound = false
            if !contact.isMuc {
                omemoDeviceForContactFound = account.omemo.knownDevices(forAddressName:contact.contactJid).count > 0
            } else {
                omemoDeviceForContactFound = false
                for participant in DataLayer.sharedInstance().getMembersAndParticipants(ofMuc:contact.contactJid, forAccountID:contact.accountID) {
                    if let participant_jid = participant["participant_jid"] as? String {
                        omemoDeviceForContactFound = omemoDeviceForContactFound || account.omemo.knownDevices(forAddressName:participant_jid).count > 0
                    } else if let participant_jid = participant["member_jid"] as? String {
                        omemoDeviceForContactFound = omemoDeviceForContactFound || account.omemo.knownDevices(forAddressName:participant_jid).count > 0
                    }
                    if omemoDeviceForContactFound {
                        break
                    }
                }
            }
            hideLoadingOverlay(overlay)
            //isaCloud: a 1:1 contact that has not accepted yet has no keys to send us: no alert and no fetch (a new request would go out
            //again). The line above the input says it instead (see waitingForAcceptance)
            waitingForAcceptance = !omemoDeviceForContactFound && contact.isEncrypted && isPendingContact()
            if !omemoDeviceForContactFound && contact.isEncrypted {
                if HelperTools.isContactBlacklistedForEncryption(contact.obj) {
                    // this contact was blacklisted for encryption
                    // --> disable it
                    contact.obj.toggleEncryption(false)
                } else if waitingForAcceptance {
                    DDLogVerbose("Contact has not accepted yet, no omemo alert or fetch for: \(self.contact)")
                } else if contact.isMuc && contact.mucType != kMucTypeGroup {
                    // a channel type muc has OMEMO encryption enabled, but channels don't support encryption
                    // --> warn user about this
                    DDLogWarn("Showing alert because omemo is suddenly impossible since group changed to channel: \(self.contact)");
                    confirmationPrompt = ConfirmationPrompt(
                        title: Text("Group suddenly changed to public channel!"),
                        message: Text("This chat suddenly changed from an encrypted private group to an unencrypted public channel! Please contact the administrator of that group/channel if you think this is wrong."),
                        buttons: [
                            .default(
                                Text("Keep encryption enabled"),
                                //don't change anything, just close the alert
                                action: { }
                            ),
                            .destructive(
                                Text("Disable encryption. This is dangerous!"),
                                action: {
                                    contact.obj.toggleEncryption(false)
                                }
                            )
                        ]
                    )
                } else if !contact.isMuc || (contact.isMuc && contact.mucType == kMucTypeGroup) {
                    //isaCloud: no alert and no waiting overlay (the user almost never sees OMEMO text): the log only, or the keys are fetched in the background
                    if showWarning {
                        DDLogWarn("OMEMO keys still missing for: \(self.contact) (no alert, only the log)")
                    } else {
                        DDLogInfo("Trying to fetch omemo keys for: \(self.contact)")
                        // request omemo devicelist
                        account.omemo.subscribeAndFetchDevicelistIfNoSessionExists(forJid:contact.contactJid)
                    }
                }
            }
        }
#endif
    }

    private func loadChatBackground() {
        var background: UIImage? = MLImageManager.sharedInstance().getBackgroundFor(self.contact.obj)
        // Use the default background if this contact does not have its own
        if background == nil {
            background = MLImageManager.sharedInstance().getBackgroundFor(nil)
        }
        self.backgroundImage = background
    }

    private func sendChatState(isTyping: Bool) {
        // Do not send when the user disabled the feature
        guard chatViewDefaultsDB.sendLastChatState else {
            return
        }

        // Changed state? --> send typing notification
        if isTyping != self.isTyping {
            DDLogVerbose("Sending chatstate isTyping=\(isTyping)")
            MLXMPPManager.sharedInstance().sendChatState(isTyping, to:self.contact.obj)
        }

        // Set internal state
        self.isTyping = isTyping

        // Cancel old timer if existing
        typingTimer?.invalidate()

        // Start new timer if we are currently typing
        if isTyping {
            typingTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: false) { _ in
                // No typing interaction in 5 seconds? --> send out active chatstate (e.g. typing ended)
                if self.isTyping {
                    self.isTyping = false
                    DDLogVerbose("Sending chatstate isTyping=false");
                    MLXMPPManager.sharedInstance().sendChatState(false, to:self.contact.obj)
                }
            }
        }
    }

    private func findOldestStanzaId() -> String? {
        //not all messages in history db have a stanzaId (messages sent by this monal instance won't have one for example)
        //--> search for the oldest message having a stanzaId and use that one
        for msg in self.messages {
            if msg.innerMessage.obj.stanzaId != nil {
                DDLogVerbose("Found oldest stanzaId in currently displayed messages: \(String(describing:msg.innerMessage.obj.stanzaId))")
                return msg.innerMessage.stanzaId
            }
        }

        //history database for this contact is completely empty, use global last stanza id for this mam archive
        if self.contact.isMuc {
            return DataLayer.sharedInstance().lastStanzaId(forMuc:self.contact.contactJid, andAccount:self.account.accountID)
        }
        else {
            return DataLayer.sharedInstance().lastStanzaId(forAccount:self.account.accountID);
        }
    }

    /// isaCloud: new messages reach the list in batches (see the ExyteChat issue below)
    private func enqueueNewMessages(_ newMessages: [ChatViewMessage]) {
        // Insert new messages in batches to work around https://github.com/exyte/Chat/issues/223
        //isaCloud: a message that is already shown (or queued) is not added twice: the history loaded when the chat opens and the notice of a
        //new message can both carry the same one, and ExyteChat aborts the app when two messages have the same id
        var knownIds = Set(messages.compactMap { $0.historyId })
        knownIds.formUnion(queuedNewMessages.map { $0.innerMessage.obj.messageDBId })
        queuedNewMessages.append(contentsOf: newMessages.filter { !knownIds.contains($0.innerMessage.obj.messageDBId) })
        guard !queuedNewMessages.isEmpty else {
            return
        }
        if messageInsertionTimer == nil {
            messageInsertionTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { _ in
                //isaCloud: a message of a day not shown yet and one of a day already shown must not reach the list in the same
                //table update (ExyteChat numbers the sections wrong then and UIKit throws), so the first ones go in a little later
                let calendar = Calendar.current
                let shownDays = Set(messages.map { calendar.startOfDay(for: $0.createdAt) })
                let batch = ChatMessageBatching.split(queuedNewMessages, shownDays: shownDays) { calendar.startOfDay(for: $0.createdAt) }
                queuedNewMessages.removeAll(keepingCapacity: true)
                messageInsertionTimer = nil
                messages.append(contentsOf: batch.shownDays.isEmpty ? batch.newDays : batch.shownDays)
                if !batch.shownDays.isEmpty && !batch.newDays.isEmpty {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        messages.append(contentsOf: batch.newDays)
                    }
                }
            }
            messageInsertionTimer?.tolerance = 0.04
        }
    }

    /// isaCloud: messages that were written to the database without this view hearing about them: the notification extension
    /// (another process) saves the messages of a push while the app is in the background, so coming back to a chat that was left
    /// open showed the old state. Called when the app comes back to the foreground.
    private func loadMissedMessages() {
        guard !isLoadingMamHistory else {
            return
        }
        var knownIds = Set(messages.compactMap { $0.historyId })
        knownIds.formUnion(queuedNewMessages.map { $0.innerMessage.obj.messageDBId })
        let latest = DataLayer.sharedInstance().messages(forContact: contact.contactJid, forAccount: contact.accountID) as? [MLMessage] ?? []
        let missed = withoutRedundantPollClosings(latest.filter { !knownIds.contains($0.messageDBId) })
        if !missed.isEmpty {
            DDLogVerbose("Adding \(missed.count) messages that were saved while the chat view was not updating")
            enqueueNewMessages(missed.map { ChatViewMessage($0) })
        }
    }

    /// isaCloud: the closings of polls that are drawn in the poll itself are not shown (see withoutRedundantPollClosings). The paging counts
    /// the messages of the database, drawn or not: a full page of hidden closings goes on from its oldest message, or the backscroll would stop
    private func loadHistory(before cursor: NSNumber? = nil) {
        guard !self.isLoadingMamHistory else {
            DDLogDebug("Not going to load more history because a backscrolling mam query is ongoing for this chat")
            // Don't allow concurrent backscrolling mam fetches.
            // And don't allow loading history from the DB while an mam query is ongoing;
            // this prevents potential message duplication: if a DB history fetch is triggered after the mam query
            // has written some messages to the DB but before it has returned the results, those messages will be
            // inserted twice in the ChatView.
            return
        }
        var beforeId: NSNumber? = cursor
        if cursor == nil && !messages.isEmpty {
            //isaCloud: the oldest message that is saved (a message on its way has no history id); nil loads the newest ones
            beforeId = messages.first(where: { !$0.isPending })?.historyId
        }
        let dbMessages = DataLayer.sharedInstance().messages(forContact:contact.contactJid, forAccount:contact.accountID, beforeMsgHistoryID:beforeId) as! [MLMessage]
        let oldMessages: [ChatViewMessage] = withoutRedundantPollClosings(dbMessages).map {ChatViewMessage($0)}
        //insert what we got from the db
        if !oldMessages.isEmpty {
            messages.insert(contentsOf: oldMessages, at:0)
        }
        //isaCloud: a full page that shows nothing (only closings that are not drawn): go on from its oldest message
        if oldMessages.isEmpty, dbMessages.count >= kMonalBackscrollingMsgCount, let oldestId = dbMessages.first?.messageDBId {
            loadHistory(before: oldestId)
            return
        }

        // if we didn't get enough (or any) messages from the DB, try to get some from MAM
        if dbMessages.count < kMonalBackscrollingMsgCount && !contact.hasReachedMamArchiveTop {
            guard let oldestStanzaId = self.findOldestStanzaId() else {
                DDLogError("Couldn't find a stanzaId to perform a mam query with! (oldestStanzaId is nil)")
                return
            }
            
            // now try to load more (older) messages from mam
            DDLogVerbose("Loading more messages from mam before stanzaId \(oldestStanzaId)")
            self.isLoadingMamHistory = true
            firstly {
                self.account.setMAMQueryMostRecentFor(self.contact.obj, before: oldestStanzaId)
            }
            .done { returnedMessages in
                let returnedMessages = returnedMessages as! [MLMessage]
                DDLogVerbose("Got backscrolling mam response: \(returnedMessages.count) messages: \(String(describing:returnedMessages))")
                // When backscrolling in 1-1 chats, the oldest stanzaId may not correspond to the earliest
                // message we have, because messages we send don't have a stanzaId
                // but: those messages won't be returned by backscrolling, so no need to deduplicate them here
                self.messages = returnedMessages.map {ChatViewMessage($0)} + self.messages
            }
            .catch { error in
                //isaCloud: no pop-up when the older messages can't be fetched (a technical message, usually a connection that is reconnecting): only the log
                DDLogError("Got backscrolling mam error: \(error.localizedDescription)")
            }
            .finally {
                self.isLoadingMamHistory = false
            }
        }
    }

    /// isaCloud: see PollCardRules.hidesClosing. A closing whose poll is in this chat is not drawn: the poll shows the tally (one card per poll).
    /// A closing without its poll in the database (we joined later) stays, drawn as "final result"
    private func withoutRedundantPollClosings(_ messages: [MLMessage]) -> [MLMessage] {
        return messages.filter { mlMessage in
            guard mlMessage.poll == nil, mlMessage.pollClosed != nil, mlMessage.isMuc,
                  let pollId = mlMessage.pollClosed.flatMap({ PollRules.decodeClosed($0) })?.messageId else {
                return true
            }
            let pollIsInChat = DataLayer.sharedInstance().historyId(ofPollMessageId: pollId, inChat: contact.contactJid, forAccount: contact.accountID) != nil
            return !PollCardRules.hidesClosing(hasPoll: mlMessage.poll != nil, hasClosing: mlMessage.pollClosed != nil, pollIsInChat: pollIsInChat)
        }
    }

    /// isaCloud: sends the text to each destination as a message of ours, with the line that says it was forwarded
    private func forward(_ text: String?, to destinations: [MLContact], plain: Bool = false) {
        guard let text = text else {
            return
        }
        let body = MessageForward.body(forwarding: text, word: NSLocalizedString("Forwarded", comment: "label on top of a forwarded message: the symbol is put in front"))
        for destination in destinations {
            //a destination without a conversation yet (for example your own notes on another account) shows up in the list of chats
            DataLayer.sharedInstance().addActiveBuddies(destination.contactJid, forAccount: destination.accountID)
            if let sent = MLXMPPManager.sharedInstance().sendMessageAndAddToHistory(message: body, havingType: kMessageTypeText, toContact: destination, isEncrypted: destination.isEncrypted && !plain, uploadInfo: nil) {
                //the chat we are in shows it at once when it is one of the destinations
                if destination.isEqual(toContact: self.contact.obj) {
                    messages.append(ChatViewMessage(sent))
                }
            } else {
                DDLogError("Forward: could not send to \(destination)")
            }
        }
    }

    /// isaCloud: sends a file to each destination, one after the other. The file is downloaded once (if it is not on the device yet);
    /// a destination that fails is skipped and the others go on. The alert names the destinations that failed.
    private func forwardFile(_ messageDBId: NSNumber, _ message: MLMessage, to destinations: [MLContact], plain: Bool = false) async {
        showLoadingOverlay(overlay, headline: "Forwarding…")
        var failed: [MLContact] = []
        if let downloaded = await downloadForForwarding(messageDBId), let cacheURL = downloaded.fileInfo.fileURL {
            let filename = downloaded.fileInfo.filename
            //isaCloud: the emoji of the kind of file goes in the label, the same for every destination
            let emoji = MessageForward.mediaEmoji(isGif: downloaded.fileInfo.mimeType == "image/gif", isImage: downloaded.fileInfo.isImage, isVideo: downloaded.fileInfo.isVideo, isAudio: downloaded.fileInfo.isAudio)
            //isaCloud: a photo is reduced once here, with the same rule as a photo sent from the chat (docs/analise-comprimir-imagens.md), not once per destination.
            //The reduced copy keeps the name of the original (with .jpg) and is removed when the forwarding is over.
            var fileToSend = cacheURL
            var nameToSend = filename
            if MLFiletransfer.imageFileNeedsCompression(cacheURL) {
                fileToSend = await MLFiletransfer.compressImageFileIfNeeded(cacheURL)
                if fileToSend != cacheURL {
                    nameToSend = fileToSend.lastPathComponent
                }
            }
            defer {
                if fileToSend != cacheURL {
                    try? FileManager.default.removeItem(at: fileToSend.deletingLastPathComponent())
                }
            }
            for destination in destinations {
                if !(await sendForwardedFile(to: destination, cacheURL: fileToSend, filename: nameToSend, emoji: emoji, plain: plain)) {
                    failed.append(destination)
                }
            }
        } else {
            DDLogError("Forward: the file of \(message.messageId) could not be downloaded, nothing was forwarded")
            failed = destinations
        }
        hideLoadingOverlay(overlay)
        if !failed.isEmpty {
            alertPrompt = AlertPrompt(
                title: Text("Could not forward"),
                message: Text(failed.map { $0.contactDisplayName }.joined(separator: ", ")),
                dismissLabel: Text("Close")
            )
        }
    }

    /// isaCloud: the file of a message, downloaded now if it is not on the device yet; nil if that fails or takes longer than two minutes
    private func downloadForForwarding(_ messageDBId: NSNumber) async -> MLMessage? {
        //(the message may not be in the database anymore, so it is read as optional)
        let initial: MLMessage? = MLMessage.createMessage(fromHistoryID: messageDBId)
        guard let initial = initial else {
            return nil
        }
        if initial.fileInfo.downloadState == .complete {
            return initial
        }
        MLFiletransfer.downloadFile(forHistoryID: messageDBId)
        let deadline = Date().addingTimeInterval(120)
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: 500_000_000)
            let updated: MLMessage? = MLMessage.createMessage(fromHistoryID: messageDBId)
            guard let updated = updated else {
                return nil
            }
            if updated.fileInfo.downloadState == .complete {
                return updated
            }
            //the download is over without the file: it failed (a failure posts no notice, so the list of transfers is asked)
            if !MLFiletransfer.isFileForHistoryId(inTransfer: messageDBId) {
                return nil
            }
        }
        return nil
    }

    /// isaCloud: uploads the file to the server of one destination and sends it there: the label line first, then the file.
    /// The file is copied under its own name first, because the upload names it after the copy. false if the destination was skipped.
    private func sendForwardedFile(to destination: MLContact, cacheURL: URL, filename: String, emoji: String, plain: Bool = false) async -> Bool {
        guard let account = MLXMPPManager.sharedInstance().getEnabledAccount(forID: destination.accountID) else {
            DDLogError("Forward: no enabled account for a destination, skipping it")
            return false
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: folder)
        }
        do {
            let copy = folder.appendingPathComponent(filename)
            //(copying a big file must not block the screen)
            try await Task.detached {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: cacheURL, to: copy)
            }.value
            let (url, mimeType, size) = try await MLFiletransfer.uploadFile(copy, onAccount: account, withEncryption: destination.isEncrypted && !plain)
            //a destination without a conversation yet shows up in the list of chats
            DataLayer.sharedInstance().addActiveBuddies(destination.contactJid, forAccount: destination.accountID)
            //the label and the file go out one after the other, nothing in between
            let label = MLXMPPManager.sharedInstance().sendMessageAndAddToHistory(message: MessageForward.labelOnly(word: NSLocalizedString("Forwarded", comment: "label on top of a forwarded message: the symbol is put in front"), emoji: emoji), havingType: kMessageTypeText, toContact: destination, isEncrypted: destination.isEncrypted && !plain, uploadInfo: nil)
            let sent = MLXMPPManager.sharedInstance().sendMessageAndAddToHistory(message: url, havingType: kMessageTypeFiletransfer, toContact: destination, isEncrypted: destination.isEncrypted && !plain, uploadInfo: ["mimeType": mimeType, "size": size])
            //the chat we are in shows them at once when it is one of the destinations
            if destination.isEqual(toContact: self.contact.obj) {
                if let label = label {
                    messages.append(ChatViewMessage(label))
                }
                if let sent = sent {
                    messages.append(ChatViewMessage(sent))
                }
            }
            return sent != nil
        } catch {
            DDLogError("Forward: could not upload the file to a destination: \(error.localizedDescription)")
            return false
        }
    }

    /// isaCloud: copies a downloaded file (audio, document) to a temporary folder, with its own name, and opens the share sheet with the copy.
    /// The copy is removed when the sheet closes. A failed copy is only logged.
    private func shareDownloadedFile(_ cacheURL: URL, filename: String) async {
        let name = filename.isEmpty ? cacheURL.lastPathComponent : filename
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let copy = folder.appendingPathComponent(name)
        do {
            //(copying a big file must not block the screen)
            try await Task.detached {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: cacheURL, to: copy)
            }.value
            sharedCopyFolder = folder
            fileToShare = SharedFileCopy(url: copy)
        } catch {
            DDLogError("Share: could not copy the file to share it: \(error.localizedDescription)")
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// isaCloud: opens the chat at the message found by the search: loads from the database everything between that message and what is shown,
    /// then scrolls to it (the list loads older messages in blocks, from the newest; this closes the gap at once)
    /// isaCloud: returns false when the jump is not going to happen (nothing to jump to, or too far back: the jump is over at once), true when it goes on
    @discardableResult
    private func jumpToSearchedMessage() -> Bool {
        guard let target = jumpToHistoryId else {
            return false
        }
        jumpToHistoryId = nil
        startJumpSafetyTimers()
        let alreadyShown = messages.contains { $0.historyId == target }
        if alreadyShown {
            scrollToSearchedMessage(target)
            return true
        }
        guard let oldestShown = messages.first(where: { !$0.isPending })?.historyId, target.intValue < oldestShown.intValue else {
            finishJump()
            return false
        }
        showJumpHintNow() //isaCloud: the messages around the target are read from the database: real work before the scroll
        guard let missing = DataLayer.sharedInstance().messages(forContact: contact.contactJid, forAccount: contact.accountID, aroundMsgHistoryID: target, beforeMsgHistoryID: oldestShown, limit: UInt(ChatView.maxMessagesToJumpOver)) as? [MLMessage] else {
            DDLogWarn("Search: message \(target) is too far back (or gone) to open the chat there")
            finishJump()
            return false
        }
        //isaCloud: the links of the loaded messages are found in the background first (the detector is slow), so the list does not
        //have to find them on the main thread when it compares the messages; the result is kept in LinkCache
        DispatchQueue.global(qos: .userInitiated).async {
            for mlMessage in missing where !mlMessage.retracted && (mlMessage.messageType == kMessageTypeText || mlMessage.messageType == kMessageTypeUrl) {
                let text = mlMessage.messageText
                _ = ChatViewMessage.attributed(body: MessageForward.split(text)?.rest ?? text, linkColor: .white, isText: mlMessage.messageType == kMessageTypeText)
            }
            DispatchQueue.main.async {
                //(the list may have changed meanwhile: what is shown already is not inserted again, ExyteChat aborts on two messages with the same id)
                let shownIds = Set(messages.compactMap { $0.historyId })
                messages.insert(contentsOf: withoutRedundantPollClosings(missing).filter { !shownIds.contains($0.messageDBId) }.map { ChatViewMessage($0) }, at: 0)
                scrollToSearchedMessage(target) //isaCloud: the link card has a fixed height (120 pt) in every state, so a row does not change size when its preview arrives: there is nothing to fetch before the scroll (the prefetch of the previews was removed, see the fork's LinkPreviewPrefetcher)
            }
        }
        return true
    }

    /// isaCloud: a tap on the quote of a reply (the first quote of the message, see onQuoteTap): the message it quotes is found by its id, in this chat
    /// (the same lookup as QuotedMediaPreview), and the chat jumps to it (jumpToSearchedMessage()). A quote without an id (an old text quote, a reply
    /// from an app without XEP-0461, or a quote typed by hand) does nothing here: it has the info icon, and its tap shows a balloon over it (see onQuoteTap's unlinkedHint).
    /// If the message cannot be found, or it is too far back, a short notice says so.
    private func jumpToQuotedMessage(_ mlMessage: MLMessage) {
        guard mlMessage.quotedMessageId != nil else {
            return
        }
        //isaCloud: a retracted original counts as unavailable too (docs/contrato-reply-xep0461.md, section 4), see QuotedOriginal
        guard let quoted = QuotedOriginal.message(for: mlMessage) else {
            showQuoteNotice(.unavailable)
            return
        }
        let historyId = quoted.messageDBId
        jumpToHistoryId = historyId
        flashAfterJump = historyId      //isaCloud: the original glows once the list is there, even when it was already on screen
        jumpKeepsListVisible = true
        isSettlingJump = true
        if !jumpToSearchedMessage() {
            showQuoteNotice(.unavailable)
        }
    }

    /// isaCloud: the notice of a tap on a quote shows for a few seconds at the top of the chat (a capsule, like the "Loading…" hint)
    private func showQuoteNotice(_ notice: QuoteNotice) {
        quoteNoticeGeneration += 1
        let generation = quoteNoticeGeneration
        withAnimation(.easeIn(duration: 0.15)) {
            quoteNotice = notice
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + ChatView.quoteUnavailableDelay) {
            if quoteNoticeGeneration == generation {
                withAnimation(.easeOut(duration: 0.2)) {
                    quoteNotice = nil
                }
            }
        }
    }

    /// isaCloud: the "Loading…" capsule shows only if the jump takes more than jumpHintDelay (1.2 s), and at once after jumpHintWorkDelay
    /// when there is real work before the scroll (see showJumpHintNow()); the settling always ends by jumpSafetyDelay (4.5 s), even if the list never scrolls
    private func startJumpSafetyTimers() {
        DispatchQueue.main.asyncAfter(deadline: .now() + ChatView.jumpHintDelay) {
            showJumpHintIfSettling()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + ChatView.jumpSafetyDelay) {
            finishJump()
        }
    }

    /// isaCloud: called where the jump has real work before the scroll (the messages are read from the database):
    /// the hint shows after jumpHintWorkDelay, if the jump is still settling then
    private func showJumpHintNow() {
        DispatchQueue.main.asyncAfter(deadline: .now() + ChatView.jumpHintWorkDelay) {
            showJumpHintIfSettling()
        }
    }

    private func showJumpHintIfSettling() {
        if isSettlingJump {
            withAnimation(.easeIn(duration: 0.15)) {
                showJumpHint = true
            }
        }
    }

    /// isaCloud: the jump is over, or it was not going to happen: the hint goes away
    private func finishJump() {
        withAnimation(.easeIn(duration: 0.15)) {
            isSettlingJump = false
            showJumpHint = false
        }
        jumpKeepsListVisible = false
        flashAfterJump = nil
    }

    /// isaCloud: the row of this message glows for jumpHighlightDuration, then fades out (see JumpHighlightBand); a newer glow replaces it
    private func flashMessage(_ historyId: NSNumber) {
        jumpHighlight.generation += 1
        let generation = jumpHighlight.generation
        jumpHighlight.historyId = historyId
        DispatchQueue.main.asyncAfter(deadline: .now() + ChatView.jumpHighlightDuration) {
            if jumpHighlight.generation == generation {
                jumpHighlight.historyId = nil
            }
        }
    }

    /// isaCloud: scrolls to a message already in the list (see jumpToSearchedMessage())
    private func scrollToSearchedMessage(_ target: NSNumber) {
        guard let message = messages.first(where: { $0.historyId == target }) else {
            finishJump()
            return
        }
        //the list must have taken the new messages before it can scroll to one of them
        //(and once more a moment later: the first scroll goes by the estimated height of the rows, which are measured while the list is drawn)
        //(the second one has another offset: the list only scrolls when the parameters change)
        //(the delays are short: the list is hidden until the jump settles, so every wait here is time the user waits; see the constants above)
        //isaCloud: with the "Read up to here" line the second scroll leaves some room above the row, so the line shows even when the message is
        //tall (a photo, which the centered scroll cuts at the top). The list is upside down: a larger offset shows older messages. Same scrolls
        //and delays either way (a scroll to the top of the screen was tried: the rows in between are not measured yet and it missed the row)
        let secondOffset = ChatView.jumpSecondScrollOffset + (readMarker.historyId == target ? ChatView.readMarkerExtraOffset : 0)
        for (delay, offset) in [(ChatView.jumpFirstScrollDelay, CGFloat(0.0)), (ChatView.jumpSecondScrollDelay, secondOffset)] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                jumpScrollParams = ScrollToParams(messageID: message.id, position: .middle, offset: offset)
            }
        }
        //the list has scrolled there for the last time: it settles jumpSettleDelay after the second scroll (~0.7 s in all)
        DispatchQueue.main.asyncAfter(deadline: .now() + ChatView.jumpSecondScrollDelay + ChatView.jumpSettleDelay) {
            //isaCloud: the jump is there: the message glows, so the eye finds it among the others (finishJump() clears flashAfterJump)
            if flashAfterJump == target {
                flashMessage(target)
            }
            finishJump()
        }
    }

    /// isaCloud: a sticker goes out like a photo (its file is uploaded as it is: PNG or GIF), with the XEP-0449 marker: `isSticker` is stored with the message
    /// (see MLXMPPManager sendMessageAndAddToHistory). The upload copies the file to its own cache, so the library keeps its PNG.
    private func sendSticker(_ sticker: Sticker, plain: Bool = false) {
        if !plain && needsPlainSendPrompt() {
            askToSendWithoutEncryption { sendSticker(sticker, plain: true) }
            return
        }
        StickerLibrary.shared.markUsed(sticker.id)
        //isaCloud: the sticker is on the screen at once and goes up in the background (see PendingUploadQueue)
        enqueueUpload(sticker.url, isSticker: true, plain: plain)
    }

    /// isaCloud: an attachment (photo, GIF, sticker, video, voice message or file) is in the chat at once, with its own copy of the file and
    /// the spinner; PendingUploadQueue compresses, uploads and sends it in the background (see PendingUpload). The copy is made here, while
    /// the picked file can still be read (its security scope is open only in this call).
    private func enqueueUpload(_ localFileURL: URL?, isSticker: Bool = false, isVideo: Bool = false, plain: Bool = false) {
        guard let localFileURL else {
            DDLogError("Couldn't get file location in order to upload it!")
            return
        }
        //Monal (709b50189): a file from outside the app sandbox (Files app) is only readable while its security-scoped access is open
        let accessingSecurityScope = localFileURL.startAccessingSecurityScopedResource()
        defer {
            if accessingSecurityScope {
                localFileURL.stopAccessingSecurityScopedResource()
            }
        }
        //plain = sent without encryption this time only (see askToSendWithoutEncryption); the chat keeps its setting
        guard let upload = PendingUpload.make(copying: localFileURL, contact: contact.obj, isSticker: isSticker, convertsVideo: isVideo, plain: plain) else {
            DDLogError("Couldn't copy the file to send it: \(localFileURL.lastPathComponent)")
            inputModel.showNotice(NSLocalizedString("Could not send. Try again!", comment: "notice above the input when a file could not be uploaded to be sent"), duration: 6, isError: true)
            return
        }
        let bubble = ChatViewMessage.pendingUpload(upload, to: contact.obj, ownJid: account.connectionProperties.identity.jid)
        messages.append(bubble)
        PendingUploadQueue.shared.start(bubble)
    }

    /// isaCloud: creates a conference room at the meet-api, keeps the host link on this device and puts the public link in the
    /// field (not sent: the person reviews and sends it). It also writes a local note with the host link in the notes to self
    /// of the account (only on this device, unread, never sent). A failure shows the alert of this view.
    private func createConferenceFromInputBar() {
        //isaCloud supervision: no public conference room for a supervised account (the menu does not offer it either)
        guard !IsaCloudSupervision.isSupervised(accountID: account.accountID) else {
            return
        }
        guard !creatingConference else {
            return
        }
        creatingConference = true
        let hostAccount = account
        Task {
            defer {
                creatingConference = false
            }
            do {
                let room = try await IsaCloudConferenceApi.createRoom(hostName: IsaCloudConference.hostName(for: hostAccount))
                IsaCloudConferenceStore.save(roomID: room.roomID, hostURL: room.hostURL, hostKey: room.hostKey, expiresAt: room.expiresAt)
                let noteWritten = await IsaCloudConferenceNote.addHostNote(room: room, account: hostAccount)
                let link = String(format: NSLocalizedString("Access the video conference via the link: %@", comment: "text put in the field when a video conference is created, with its public link"), room.roomURL.absoluteString)
                let currentText = inputModel.text
                inputModel.setText(currentText.isEmpty ? link : currentText + "\n" + link)
                //isaCloud: the notice after sending points to the note, unless this chat is the notes to self already
                if noteWritten && !contact.obj.isSelf {
                    conferenceLinkAwaitingSend = room.roomURL.absoluteString
                }
            } catch {
                alertPrompt = AlertPrompt(title: Text("Could not create the conference. Please try again."))
            }
        }
    }

    /// isaCloud: the chat input bar (text, attachments, edit) rendered from inputModel
    private func makeInputBar() -> ChatInputBar {
        return ChatInputBar(
            model: inputModel,
            onSend: sendFromInputBar,
            onSaveEdit: saveEditFromInputBar,
            onCancelEdit: {
                inputModel.cancelEdit()
                editSaveClosure = nil
            },
            onAttachPhotos: { showMediaPicker = true },
            onAttachCamera: { openCamera() },
            onAttachFile: { showFileImporter = true },
            onPasteImage: pasteImageFromClipboard,
            onSearchGif: { openGifPicker(.gif) },
            onPickSticker: { showStickerPicker = true },
            onShareLocation: { if !isaCloudSupervised { showLocationPicker = true } },
            //isaCloud: polls are offered in a group or channel whose room announces occupant-id (see PollViews.swift)
            onCreatePoll: { showCreatePoll = true },
            showsPollItem: contact.obj.isMuc && roomHasOccupantId(),
            isaCloudSupervised: isaCloudSupervised,      //isaCloud supervision: the attachments menu hides GIF, location and conference
            onCreateConference: createConferenceFromInputBar,
            onRemoveAttachment: { inputModel.removeAttachment(at: $0) },
            onSendRecording: { url in
                sendRecording(url)
            },
            mentionCandidates: mentionNicks,
            sendingHintTypeSize: ChatTextSize.dynamicTypeSize(system: dynamicTypeSize, step: chatViewDefaultsDB.chatTextSizeStep),       //isaCloud: the "sending" capsule follows the chat text size
            //isaCloud: scheduled messages (see ScheduledMessages.swift): the actions are below, next to the send
            scheduleAvailable: canScheduleHere(),
            onSchedule: scheduleFromInputBar,       //isaCloud: a date from the input bar (its menu or its date picker)
            scheduledRows: scheduledRows,
            onCancelScheduled: cancelScheduledFromSheet
        )
    }

    /// isaCloud: the poll functions (PollCardRules, PollViews.swift): the card of a message, a vote, the creation and the closing
    /// the room of this chat announces occupant-id (the condition of a vote and of a poll, as for reacting in a group or channel)
    private func roomHasOccupantId() -> Bool {
        return account.mucProcessor.getRoomFeatures(forMuc: contact.obj.contactJid).contains("urn:xmpp:occupant-id:0")
    }

    /// isaCloud: the card of a poll message of this group or channel, nil when the message is not a poll
    private func pollCardModel(for message: ExyteChat.Message) -> PollCardModel? {
        guard let chatMessage = message as? ChatViewMessage else {
            return nil
        }
        let mlMessage = chatMessage.innerMessage.obj
        guard PollCardRules.showsCard(isMuc: mlMessage.isMuc, hasPoll: mlMessage.poll != nil, hasClosing: mlMessage.pollClosed != nil) else {
            return nil
        }
        let poll: PollDefinition? = mlMessage.poll.flatMap { PollRules.decode($0) }
        let closing: PollClosedInfo? = mlMessage.pollClosed.flatMap { PollRules.decodeClosed($0) }
        let voters: [PollVoter] = pollVoterEntries(of: mlMessage).enumerated().map { index, voter in
            PollVoter(id: "\(index)", nick: voter.nick, reactions: voter.reactions)
        }
        let votesAllowed = PollCardRules.votesAllowed(isMuc: mlMessage.isMuc, hasStanzaId: mlMessage.stanzaId != nil, roomHasOccupantId: roomHasOccupantId(), isPending: chatMessage.isPending)
        return PollCardRules.card(poll: poll, closing: closing, endedAt: mlMessage.pollClosedAt != nil, voters: voters, ownReactions: ownPollReactions(mlMessage), votesAllowed: votesAllowed)
    }

    /// isaCloud: our own reactions on a message: the set that a vote replaces (XEP-0444 sends the whole set)
    private func ownPollReactions(_ mlMessage: MLMessage) -> [String] {
        var own: [String] = []
        for reactionsInfo in mlMessage.reactions where reactionsInfo.contact.isSelf {
            own = reactionsInfo.reactions.array.compactMap { $0 as? String }
        }
        return own
    }

    /// isaCloud: every reacting person of a poll message with the reactions on it; the nick is nil when it is not known (a jid is never sent as a nick)
    private func pollVoterEntries(of mlMessage: MLMessage) -> [(nick: String?, reactions: [String])] {
        var voters: [(nick: String?, reactions: [String])] = []
        for reactionsInfo in mlMessage.reactions {
            let reactions = reactionsInfo.reactions.array.compactMap { $0 as? String }
            voters.append((nick: pollNick(of: reactionsInfo), reactions: reactions))
        }
        return voters
    }

    /// isaCloud: the nick of a reacting person: the nick of a channel, else the nick of the participant with this jid in a group
    private func pollNick(of entry: MLReactionsEntry) -> String? {
        if let mucNick = entry.mucNick, !mucNick.isEmpty {
            return mucNick
        }
        guard let jid = entry.jid else {
            return nil
        }
        let participants = DataLayer.sharedInstance().getMembersAndParticipants(ofMuc: contact.obj.contactJid, forAccountID: account.accountID)
        let match = participants.first { ($0["participant_jid"] as? String) == jid || ($0["member_jid"] as? String) == jid }
        return match?["room_nick"] as? String
    }

    /// isaCloud: a vote on an option of the poll: the new set of reactions of the user (PollRules.toggledReactions) is sent on the stanza id of the poll.
    /// Not recorded in the recent reactions (a vote is not a reaction to remember). Nothing happens when the poll is closed or cannot take votes
    private func votePoll(_ emoji: String, in message: ExyteChat.Message) {
        guard let chatMessage = message as? ChatViewMessage else {
            return
        }
        let mlMessage = chatMessage.innerMessage.obj
        guard let pollJSON = mlMessage.poll, mlMessage.pollClosed == nil, mlMessage.pollClosedAt == nil, ISACloudPolls.canVote(pollJSON: pollJSON),
              mlMessage.stanzaId != nil, roomHasOccupantId(), !chatMessage.isPending else {
            return
        }
        guard let newReactions = ISACloudPolls.toggledReactions(forPollJSON: pollJSON, current: ownPollReactions(mlMessage), option: emoji) else {
            return
        }
        self.account.sendReactions(NSOrderedSet(array: newReactions), for: mlMessage)
    }

    /// isaCloud: the creator closes its poll: the closing is built from the reactions the poll has now, and the results freeze for everyone
    private func closePoll(_ pollMessage: MLMessage) {
        let voters: [[AnyHashable: Any]] = pollVoterEntries(of: pollMessage).map { voter in
            var dictionary: [AnyHashable: Any] = ["reactions": voter.reactions]
            if let nick = voter.nick {
                dictionary["nick"] = nick
            }
            return dictionary
        }
        guard let closing = MLXMPPManager.sharedInstance().closePollAndAddToHistory(pollMessage: pollMessage, voters: voters, isEncrypted: contact.isEncrypted) else {
            return
        }
        //isaCloud: our own closing is not drawn when its poll is in this chat either (see withoutRedundantPollClosings)
        messages.append(contentsOf: withoutRedundantPollClosings([closing]).map { ChatViewMessage($0) })
    }

    /// isaCloud: the poll created in the sheet, sent as a message of the group or channel
    private func sendPoll(_ pollJSON: String) {
        guard let newMLMessage = MLXMPPManager.sharedInstance().sendPollAndAddToHistory(pollJSON: pollJSON, toContact: contact.obj, isEncrypted: contact.isEncrypted) else {
            return
        }
        messages.append(ChatViewMessage(newMLMessage))
    }

    /// isaCloud: the nicks of the occupants online in this group or channel, without our own nick (for "@" suggestions)
    private func mentionNicks() -> [String] {
        guard contact.obj.isMuc else {
            return []
        }
        let ownNick = DataLayer.sharedInstance().ownNickNameforMuc(contact.obj.contactJid, forAccount: account.accountID)
        return DataLayer.sharedInstance().getMembersAndParticipants(ofMuc: contact.obj.contactJid, forAccountID: account.accountID)
            .filter { ($0["online"] as? NSNumber)?.boolValue == true }
            .compactMap { $0["room_nick"] as? String }
            .filter { $0 != ownNick }
    }

    /// isaCloud: sends what the input holds: attachments first, then the text (same order as before)
    private func sendFromInputBar() {
        //isaCloud: before inputModel.send(), which clears the input: a cancel keeps the text and the attachments
        if needsPlainSendPrompt() {
            askToSendWithoutEncryption { performSendFromInputBar(plain: true) }
            return
        }
        performSendFromInputBar(plain: false)
    }

    private func performSendFromInputBar(plain: Bool) {
        guard let draft = inputModel.send() else {
            return
        }
        //isaCloud: every attachment gets its own bubble at once, in order; the uploads run one after the other in the background (PendingUploadQueue)
        for attachment in draft.attachments {
            //isaCloud: a video from the gallery or the camera is converted; other files are sent as before
            let convertsVideo = attachment.convertsVideo && attachment.kind == .file
            enqueueUpload(attachment.url, isVideo: convertsVideo, plain: plain)
        }
        if !draft.text.isEmpty {
            sendTextAtOnce(draft.text, quotedMessageId: draft.quotedMessageId, plain: plain)
            //isaCloud: the reply chip is sent with the message: the stored chip of the draft goes with it
            ChatInputQuoteStore.save(nil, accountID: account.accountID, jid: contact.contactJid)
            //isaCloud: the conference link is sent: a notice for 5 seconds, with a button to the notes to self (once per room)
            if let pending = conferenceLinkAwaitingSend, draft.text.contains(pending) {
                conferenceLinkAwaitingSend = nil
                let ownAccount = account
                inputModel.showNotice(NSLocalizedString("Host link sent to yourself!", comment: "notice after the conference link is sent; the host link is in the notes to self"), duration: 5, actionTitle: NSLocalizedString("See", comment: "button of the notice after the conference link is sent: opens the notes to self"), action: { IsaCloudConferenceNote.openNotesToSelf(account: ownAccount) })
            }
        }
        sendChatState(isTyping: false)
        // Clear the draft to show the newly sent message in active chats
        DispatchQueue.global(qos: .userInitiated).async {
            DataLayer.sharedInstance().saveMessageDraft(self.contact.contactJid, forAccount:self.account.accountID, withComment:"")
        }
    }

    /// isaCloud: a text message is in the chat the moment it is sent. It used to be saved and sent on the main thread first, and the main
    /// thread waits when the database is busy with other writes (a few seconds, now and then): the chat stood still and the message came late.
    /// Now a message that is on its way (the spinner takes the place of the check mark) is shown at once, saved and sent in the background,
    /// and swapped for the real one when that is done. The time of the message is still the time it was saved.
    private func sendTextAtOnce(_ text: String, quotedMessageId: String? = nil, plain: Bool = false) {
        let destination = contact.obj
        //isaCloud: plain = sent without encryption this time only (see askToSendWithoutEncryption); the chat keeps its setting
        let encrypted: Bool = contact.isEncrypted && !plain
        let pending = ChatViewMessage.pending(text: text, to: destination, ownJid: account.connectionProperties.identity.jid)
        messages.append(pending)
        ChatView.sendQueue.async {
            //isaCloud: a reply that quotes a photo, a GIF or a sticker carries the id of that message (see MLXMPPManager)
            let sent = MLXMPPManager.sharedInstance().sendMessageAndAddToHistory(message: text, havingType: kMessageTypeText, toContact: destination, isEncrypted: encrypted, uploadInfo: nil, quotedMessageId: quotedMessageId)
            DispatchQueue.main.async {
                finishSending(pending, as: sent, text: text)
            }
        }
    }

    /// isaCloud: the message that was shown at once is swapped for the saved one; if it could not be saved, it goes away and its text goes back
    /// to the input (when that is empty), so nothing the person wrote is lost
    private func finishSending(_ pending: ChatViewMessage, as sent: MLMessage?, text: String) {
        guard messages.contains(where: { $0 === pending }) else {
            return
        }
        guard let sent else {
            messages.removeAll(where: { $0 === pending })
            //isaCloud: the text comes back to the field when the field is empty; a quote in front of it comes back as the chip (without id)
            if inputModel.text.isEmpty && inputModel.quote == nil {
                inputModel.restore(text, splitsQuote: true)
            }
            return
        }
        //the saved message may have reached the list by another way meanwhile (the list loads what the database has when the app comes
        //back, for example): keep one of it, ExyteChat aborts on two messages with the same id
        messages.removeAll(where: { $0 !== pending && $0.innerMessage.obj.messageDBId == sent.messageDBId })
        queuedNewMessages.removeAll(where: { $0.innerMessage.obj.messageDBId == sent.messageDBId })
        if let index = messages.firstIndex(where: { $0 === pending }) {
            //isaCloud: the message shown while it was on its way takes the saved one, and the list keeps the same object (and id): it only
            //reloads the row, it does not delete and insert another one (that made the chat jump)
            pending.adopt(sent)
        }
    }

    //isaCloud supervision: recalculates whether the account of this chat is supervised (the menu and the link previews follow it)
    private func refreshIsaCloudSupervision() {
        isaCloudSupervised = IsaCloudSupervision.isSupervised(accountID: account.accountID)
    }

    //isaCloud supervision: the GIF picker does not open in a supervised chat, whatever opens it (the menu or the sticker sheet)
    private func openGifPicker(_ mode: GifPickerMode) {
        guard !isaCloudSupervised else {
            return
        }
        gifPickerMode = mode
    }

    /// isaCloud: sends the place chosen on the map as a location message, as the other clients do
    private func sendLocation(_ coordinate: CLLocationCoordinate2D, plain: Bool = false) {
        //isaCloud supervision: no location goes out of a supervised account, whatever opened the map
        guard !IsaCloudSupervision.isSupervised(accountID: account.accountID) else {
            return
        }
        if !plain && needsPlainSendPrompt() {
            askToSendWithoutEncryption { sendLocation(coordinate, plain: true) }
            return
        }
        let messageText = ChatLocation.geoURI(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let newMLMessage = MLXMPPManager.sharedInstance().sendMessageAndAddToHistory(message: messageText, havingType: kMessageTypeGeo, toContact: self.contact.obj, isEncrypted: self.contact.isEncrypted && !plain, uploadInfo: nil) else {
            return
        }
        messages.append(ChatViewMessage(newMLMessage))
    }

    /// isaCloud: scheduled messages (ScheduledMessages.swift, docs/analise-mensagem-agendada.md): offered in a 1:1 chat whose server announces
    /// the feature, and only while the account is connected (scheduling and cancelling need the answer of the server)
    private func canScheduleHere() -> Bool {
        return !contact.obj.isMuc && account.supportsScheduledMessages() && account.accountState.rawValue >= xmppState.stateBound.rawValue
    }

    /// isaCloud: schedules the text of the field for a time. The field is cleared only when the server has the message, as in a send
    private func scheduleFromInputBar(_ date: Date) {
        //isaCloud: a reply is scheduled with its quote in front of the answer (see composedText)
        let text = inputModel.composedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return
        }
        if needsPlainSendPrompt() {
            askToSendWithoutEncryption { scheduleText(text, at: date, plain: true) }
            return
        }
        scheduleText(text, at: date, plain: false)
    }

    private func scheduleText(_ text: String, at date: Date, plain: Bool) {
        let messageId = UUID().uuidString
        let encrypted = contact.isEncrypted && !plain
        account.scheduleMessage(text, to: contact.obj, isEncrypted: encrypted, at: date, messageId: messageId) { _, errorText in
            DispatchQueue.main.async {
                if let errorText {
                    scheduledAlertMessage = errorText
                    return
                }
                //the field is cleared only while it still has the text that was scheduled (the person may have written on meanwhile)
                if inputModel.composedText.trimmingCharacters(in: .whitespacesAndNewlines) == text {
                    _ = inputModel.send()
                }
                reloadScheduled()
            }
        }
    }

    /// isaCloud: reads the messages waiting in this chat. The local copies (with their text) show at once; the list of the server then
    /// decides which ones still wait (and brings the ones scheduled from another device, without text)
    private func reloadScheduled() {
        let localRows = (DataLayer.sharedInstance().scheduledMessages(forAccount: account.accountID, buddy: contact.contactJid) as? [[AnyHashable: Any]] ?? [])
            .compactMap(ScheduledMessages.row(fromLocalCopy:))
        //a copy past its time is already sent (it waits for its echo, see MLMessageProcessor): not shown as waiting
        scheduledRows = localRows.filter { $0.scheduledAt > Date() }
        guard canScheduleHere() else {
            return
        }
        account.listScheduled(for: contact.obj) { items, _ in
            DispatchQueue.main.async {
                guard let items else {
                    return
                }
                let bodies = Dictionary(localRows.map { ($0.serverId, $0.body) }, uniquingKeysWith: { first, _ in first })
                scheduledRows = items.compactMap { item -> ScheduledMessageRow? in
                    guard let serverId = item["serverId"] as? String, let at = item["at"] as? Date else {
                        return nil
                    }
                    return ScheduledMessageRow(serverId: serverId, scheduledAt: at, body: bodies[serverId] ?? nil)
                }
                .sorted { $0.scheduledAt < $1.scheduledAt }
            }
        }
    }

    /// isaCloud: cancels a message of the list. Its text goes back to the field when the field is empty
    private func cancelScheduledFromSheet(_ row: ScheduledMessageRow) {
        account.cancelScheduled(withServerId: row.serverId) { errorText in
            DispatchQueue.main.async {
                if let errorText {
                    scheduledAlertMessage = errorText
                } else if let body = row.body, inputModel.text.isEmpty && inputModel.quote == nil {
                    //isaCloud: a scheduled reply comes back with its quote as the chip (without id)
                    inputModel.restore(body, splitsQuote: true)
                }
                reloadScheduled()
            }
        }
    }

    /// isaCloud: saves an edit of a sent message through the closure given by the message menu
    private func saveEditFromInputBar() {
        guard let saved = inputModel.saveEdit() else {
            return
        }
        editSaveClosure?(saved.text)
        editSaveClosure = nil
    }

    /// isaCloud: the live account of this chat (the upload uses it); the view's own account may be an old object with no upload limit
    private var liveAccount: xmpp {
        MLXMPPManager.sharedInstance().getEnabledAccount(forID: contact.obj.accountID) ?? account
    }

    /// isaCloud: the camera stops recording when the video would no longer fit the server limit after its 480p conversion
    /// (limit / 490 kB per second, with 10% to spare, at most the 10 minutes of the system); nil keeps the system default
    private var cameraMaximumVideoDuration: TimeInterval? {
        let limit = liveAccount.connectionProperties.uploadSize
        guard limit > 0, MLFiletransfer.videoCompressionMode() != "original" else { return nil }
        return min(600, Double(limit) / 490000.0 * 0.9)
    }

    /// isaCloud: medias from the picker are copied to attachments; they are uploaded when sent
    private func addPickedMedias(_ medias: [(url: URL, isVideo: Bool)], convertsVideo: Bool = false) {
        for media in medias {
            let kind: ChatInputAttachment.Kind = media.isVideo ? .file : .image
            inputModel.addAttachment(ChatInputAttachment(kind: kind, url: media.url, convertsVideo: convertsVideo))
        }
    }

    /// isaCloud: a gallery video that will not fit the upload limit of the server is left out (the alert tells why); photos and other videos pass.
    /// It reads the duration of each video, so it runs off the main thread (see the picker's onPicked); returns the accepted medias and the alert text, if any
    private nonisolated static func checkVideosOverServerLimit(_ medias: [(url: URL, isVideo: Bool)], uploadSize: Int) -> (accepted: [(url: URL, isVideo: Bool)], alert: String?) {
        //0 means the server did not tell its limit
        guard uploadSize > 0 else {
            return (medias, nil)
        }
        var accepted: [(url: URL, isVideo: Bool)] = []
        var alert: String? = nil
        for media in medias {
            guard media.isVideo else {
                accepted.append(media)
                continue
            }
            var reason: NSString? = nil
            if MLFiletransfer.videoIsTooLarge(forServer: media.url, uploadSize: uploadSize, reason: &reason) {
                let limit = MLFiletransfer.serverLimitText(forBytes: uploadSize)
                alert = String(format: NSLocalizedString("This video is larger than the server limit (%@).", comment: "alert when a gallery video does not fit the upload limit of the server; %@ is the limit"), limit)
                DDLogInfo("Gallery video not attached, reason \(reason ?? "unknown")")
            } else {
                accepted.append(media)
            }
        }
        return (accepted, alert)
    }

    /// isaCloud: opens the camera for an attachment; asks for the permission the first time, and offers Settings when it is off
    private func openCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            showCamera = true
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted {
                        showCamera = true
                    } else {
                        showCameraPermissionAlert = true
                    }
                }
            }
        default:
            showCameraPermissionAlert = true
        }
    }

    /// isaCloud: the image on the clipboard becomes an image attachment, written to a temporary PNG like the picked photos
    private func pasteImageFromClipboard() {
        guard let image = UIPasteboard.general.image, let data = image.pngData() else {
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("paste-\(UUID().uuidString).png")
        do {
            try data.write(to: url)
        } catch {
            return
        }
        inputModel.addAttachment(ChatInputAttachment(kind: .image, url: url))
    }

    /// isaCloud: picked files are copied to a temporary folder, because the security scoped URL is only valid for a moment
    private func addFiles(_ result: Swift.Result<[URL], Error>) {
        guard case .success(let urls) = result else {
            return
        }
        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let copy = folder.appendingPathComponent(url.lastPathComponent)
                try FileManager.default.copyItem(at: url, to: copy)
                inputModel.addAttachment(ChatInputAttachment(kind: .file, url: copy))
            } catch {
                DDLogError("Could not copy the picked file: \(error)")
            }
        }
    }

    private var encryptionButtonDisabled: Bool {
        //disable encryption button on unsupported muc types
        (contact.isMuc && contact.mucType != kMucTypeGroup) ||
        //disable encryption button for special jids
        HelperTools.isContactBlacklistedForEncryption(contact.obj)
    }

    //isaCloud: group (end to end) and channel (in transit): the lock only tells the state, no action and no glass bubble to tap
    private var encryptionIndicator: some View {
        Group {
            if contact.mucType == kMucTypeGroup {
                Image(systemName: contact.isEncrypted ? "lock.fill" : "lock.open.fill")
                    .foregroundColor(contact.isEncrypted ? Color("isaCloudPink") : .red)
                    .accessibilityLabel(contact.isEncrypted ? Text("Messages are encrypted") : Text("Messages are NOT encrypted"))
            } else {
                //arrows to both sides with a small lock: encrypted on its way to the server and back
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Color("isaCloudPink"))
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Color("isaCloudPink"))
                            .padding(1.5)
                            .background(Circle().fill(Color(UIColor.systemBackground)))
                            .offset(x: 5, y: 6)
                    }
                    .accessibilityLabel(Text("Messages are encrypted in transit"))
            }
        }
        //a tap on the empty bar makes the chat scroll to its first message: swallow it, the lock has no action
        .frame(minWidth: 36, minHeight: 36)
        .contentShape(Rectangle())
        .onTapGesture { }
    }
    
    @ToolbarContentBuilder
    private var encryptionIndicatorToolbarItem: some ToolbarContent {
        if contact.isMuc {
            if #available(iOS 26.0, *) {
                ToolbarItem(placement: .topBarTrailing) { encryptionIndicator }
                    .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .topBarTrailing) { encryptionIndicator }
            }
        }
    }

    //isaCloud: the spinner of the history loading and of the upload is an item of its own without the glass bubble (iOS 26+): inside
    //the bubble of the buttons it made that bubble grow and shrink every time the spinner came and went
    @ToolbarContentBuilder
    private var loadingIndicatorToolbarItem: some ToolbarContent {
        if isLoadingMamHistory || inputModel.isUploading {
            if #available(iOS 26.0, *) {
                ToolbarItem(placement: .topBarTrailing) { ProgressView() }
                    .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .topBarTrailing) { ProgressView() }
            }
        }
    }

    //isaCloud: a 1:1 contact that is typing shows the typing bubble over the bottom of the list (see betweenListAndInputViewBuilder in body)
    private var showsTypingBubble: Bool {
        let typing = contact.isTyping as Bool
        return !contact.isMuc && typing
    }

    //isaCloud: room left under the newest message while the typing bubble shows, so the bubble never covers it (bubble + its padding + a gap)
    private static let typingBubbleRoom: CGFloat = 40

    //isaCloud: the room under the list comes and goes with the typing bubble; the list does not move by itself when its inset changes,
    //so when the newest message was in view it scrolls with the room (the list is upside down: offset -room shows the room, 0 hides it).
    //Scrolled up into the history, the list stays where it is
    private func scrollWithTypingRoom(_ shows: Bool) {
        let wasAtNewest = listOffset.value <= 1
        guard wasAtNewest, !isSettlingJump else {
            return
        }
        //the list only scrolls when the parameters change: clear them first, so the same offset as last time still scrolls
        jumpScrollParams = nil
        DispatchQueue.main.async {
            jumpScrollParams = ScrollToParams(offset: shows ? -ChatView.typingBubbleRoom : 0)
        }
    }

    var body: some View {
        ExyteChatView(messages: messages, chatType: .conversation, replyMode: .quote, didSendMessage: { draft in
            if !draft.medias.isEmpty || draft.recording != nil || !draft.files.isEmpty {
                Task {
                    if draft.recording != nil {
                        enqueueUpload(draft.recording!.url)
                    }
                    for media in draft.medias {
                        let localFileURL = await media.getURL()
                        enqueueUpload(localFileURL)
                    }
                    for file in draft.files {
                        enqueueUpload(file.localURL)
                    }
                }
            }
            if !draft.text.isEmpty {
                guard let newMLMessage = MLXMPPManager.sharedInstance().sendMessageAndAddToHistory(message: draft.text, havingType: kMessageTypeText, toContact: self.contact.obj, isEncrypted: self.contact.isEncrypted, uploadInfo: nil) else {
                    return
                }
                messages.append(ChatViewMessage(newMLMessage))
                sendChatState(isTyping: false)
                // Clear the draft to show the newly sent message in active chats
                DispatchQueue.global(qos: .userInitiated).async {
                    DataLayer.sharedInstance().saveMessageDraft(self.contact.contactJid, forAccount:self.account.accountID, withComment:"")
                }
            }
            if let location = draft.staticLocation {
                let messageText = "geo:\(location.latitude),\(location.longitude)"
                guard let newMLMessage = MLXMPPManager.sharedInstance().sendMessageAndAddToHistory(message: messageText, havingType: kMessageTypeGeo, toContact: self.contact.obj, isEncrypted: self.contact.isEncrypted, uploadInfo: nil) else {
                    return
                }
                messages.append(ChatViewMessage(newMLMessage))
            }
        }, messageBuilder: { params in
            //isaCloud: the "Read up to here" line above the first unread message the chat opened at (see readMarker)
            VStack(alignment: .leading, spacing: 0) {
                if let marker = readMarker.historyId, (params.message as! ChatViewMessage).historyId == marker {
                    ReadMarkerLine()
                }
                Group {
                //isaCloud: the line "your group history starts here" (old group messages that could not be decrypted, see MLMessageProcessor) is a
                //centered line like "Read up to here", never a bubble
                if (params.message as! ChatViewMessage).innerMessage.obj.messageId == kIsaCloudHistoryStartMessageId {
                    HistoryStartLine(text: (params.message as! ChatViewMessage).innerMessage.obj.messageText)
                //isaCloud: the discreet line "a message could not be opened on this device" (a 1:1 message that can't be decrypted, see MLMessageProcessor)
                } else if (params.message as! ChatViewMessage).innerMessage.obj.messageId == kIsaCloudUndecryptableMessageId {
                    HistoryStartLine(text: (params.message as! ChatViewMessage).innerMessage.obj.messageText)
                //isaCloud: a sticker (XEP-0449 marker) is a still picture without a bubble, once its picture is downloaded (see Stickers.swift)
                } else if (params.message as! ChatViewMessage).innerMessage.obj.isSticker,
                   let sticker = params.message.attachments.first(where: { $0.type == .image }) {
                    GifMessageBubble(
                        url: sticker.full,
                        message: params.message,
                        user: params.message.user,
                        isCurrentUser: params.message.user.isCurrentUser,
                        showSender: contact.isMuc,
                        isLastOfSenderGroup: params.positionInGroup == .single || params.positionInGroup == .last,
                        showContextMenu: params.showContextMenuClosure,
                        onReactionsTap: params.showReactionDetailsClosure,
                        isSticker: true,
                        onSelect: { params.showAttachmentClosure(sticker) }
                    )
                //isaCloud: a poll of a group or channel is a card (PollViews.swift); its body is only the fallback text of the poll, so it is not drawn
                } else if contact.isMuc, let pollCard = pollCardModel(for: params.message) {
                    PollMessageBubble(
                        model: pollCard,
                        message: params.message,
                        user: params.message.user,
                        isCurrentUser: params.message.user.isCurrentUser,
                        showSender: contact.isMuc,
                        isLastOfSenderGroup: params.positionInGroup == .single || params.positionInGroup == .last,
                        showContextMenu: params.showContextMenuClosure,
                        onReactionsTap: params.showReactionDetailsClosure,
                        onVote: { emoji in votePoll(emoji, in: params.message) }
                    )
                // GIFs are shown animated; the other messages keep the ExyteChat bubble
                } else if let gif = params.message.attachments.first(where: { $0.mimeType == "image/gif" }) {
                    GifMessageBubble(
                        url: gif.full,
                        message: params.message,
                        user: params.message.user,
                        isCurrentUser: params.message.user.isCurrentUser,
                        showSender: contact.isMuc,
                        isLastOfSenderGroup: params.positionInGroup == .single || params.positionInGroup == .last,
                        showContextMenu: params.showContextMenuClosure,
                        onReactionsTap: params.showReactionDetailsClosure
                    )
                } else if (params.message as! ChatViewMessage).isPending && (params.message as! ChatViewMessage).pendingUpload == nil {
                    //isaCloud: a message that is still on its way (not saved yet) does not react to touches: no menu, no actions
                    //(an attachment on its way keeps its long press: its menu has Resend and Delete, see PendingUpload)
                    params.defaultMessageView()
                        .allowsHitTesting(false)
                } else {
                    params.defaultMessageView()
                }
                }
                //isaCloud: the glow of the message a jump went to, across the whole row behind the bubble (not behind the "Read up to here" line)
                .background(JumpHighlightBand(highlight: jumpHighlight, historyId: (params.message as! ChatViewMessage).historyId))
            }
        }, inputViewBuilder: { _ in
            //isaCloud: the field where a new message is typed keeps the system text size (the chat text size is for the messages)
            VStack(spacing: 0) {
                //isaCloud: a 1:1 contact that has not accepted yet: the line says why there are no encryption keys (not a pop-up)
                if waitingForAcceptance {
                    Text(String(format: NSLocalizedString("Waiting for %@ to accept the contact. Encryption starts when the keys arrive.", comment: "line above the input while a contact that has not accepted yet has no encryption keys: the name of the contact"), contact.contactDisplayName as String))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                }
                makeInputBar()
                    .dynamicTypeSize(dynamicTypeSize)
            }
        }, messageMenuAction: { (action: MessageAction, defaultActionClosure, message) in
            //isaCloud: an attachment on its way is not in the database yet: its actions go to the queue (see PendingUploadQueue)
            if let chatMessage = message as? ChatViewMessage, let upload = chatMessage.pendingUpload {
                switch action {
                case .showError:
                    let reason = upload.failure?.reason ?? ""
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        alertPrompt = AlertPrompt(title: Text("Message not sent"), message: Text(reason), dismissLabel: Text("Close"))
                    }
                case .resend:
                    PendingUploadQueue.shared.resend(chatMessage)
                case .delete:
                    PendingUploadQueue.shared.remove(chatMessage)
                    messages.removeAll(where: { $0 === chatMessage })
                default:
                    break
                }
                return
            }
            let mlMessage = (message as! ChatViewMessage).innerMessage.obj
            let messageDBId = mlMessage.messageDBId
            switch action {
                case .copy:
                    defaultActionClosure(message, .copy)
                case .quote:
                    // isaCloud: every quote names its author (see QuoteAuthor), in groups, in chats with a contact and in my own messages
                    inputModel.quote(author: QuoteAuthor.name(for: mlMessage), text: (message as! ChatViewMessage).replyQuoteText ?? mlMessage.messageText, quotedMessageId: (message as! ChatViewMessage).quotableMessageId)
                case .forward:
                    if mlMessage.messageType == kMessageTypeFiletransfer {
                        messageToForward = .file(messageDBId: messageDBId, message: mlMessage)
                    } else {
                        messageToForward = .text(mlMessage.messageText)
                    }
                case .share:
                    if !message.attachments.isEmpty {
                        //isaCloud: photos, GIFs and videos are attachments: the library shares a copy with the right extension (Save Image, Save Video)
                        defaultActionClosure(message, .share)
                    } else if let fileInfo = (message as! ChatViewMessage).fileInfo {
                        //isaCloud: audio and documents are not attachments in the library, so the copy is made here
                        let cacheURL = fileInfo.fileURL as URL?
                        let filename = (fileInfo.filename as String?) ?? ""
                        if let cacheURL = cacheURL {
                            Task { await shareDownloadedFile(cacheURL, filename: filename) }
                        }
                    }
                case .transcribe:
                    transcribeAudio(message as! ChatViewMessage)
                case .copyTranscription:
                    copyTranscription(message as! ChatViewMessage)
                case .cancelTranscription:
                    cancelTranscription(message as! ChatViewMessage)
                case .saveSticker:
                    //isaCloud: the downloaded picture of the sticker is copied to the library (a sticker already there is not kept twice)
                    if let fileInfo = (message as! ChatViewMessage).fileInfo,
                       let fileURL = fileInfo.fileURL as URL?,
                       let data = try? Data(contentsOf: fileURL),
                       StickerLibrary.shared.add(data: data) != nil {
                        //a short notice above the input, where "Sending..." shows, instead of an alert to close (after the menu has closed)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            inputModel.showNotice(NSLocalizedString("Sticker saved", comment: "notice above the input after a sticker was added to the library"))
                        }
                    } else {
                        //(a moment later: an alert shown while the message menu is closing does not appear)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            alertPrompt = AlertPrompt(title: Text("Could not save the sticker"), dismissLabel: Text("Close"))
                        }
                    }
                case .closePoll:
                    //isaCloud: the confirmation is asked first (closing freezes the results for everyone), see the dialog after the sheets
                    pollToClose = mlMessage
                    showClosePollDialog = true
                case .edit:
                    inputModel.startEdit(of: mlMessage.messageId, text: mlMessage.messageText)
                    editSaveClosure = { editedText in
                        Task { @MainActor in
                            self.account.sendMessage(editedText,
                                                     to: self.contact.obj,
                                                     isEncrypted: self.contact.isEncrypted || mlMessage.encrypted,
                                                     isUpload: false,
                                                     andMessageId: UUID().uuidString,
                                                     withLMCId: mlMessage.messageId)

                            // Don't block the main thread while writing to the DB
                            await Task.detached(priority: .userInitiated) {
                                DataLayer.sharedInstance().updateMessageHistory(messageDBId, withText: editedText)
                            }.value

                            MLNotificationQueue.current().post(
                                name: Notification.Name(kMonalUpdatedMessageNotice),
                                object: self.account,
                                userInfo: [
                                    "message": mlMessage,
                                    "contact": self.contact.obj,
                                    "LMCReplaced": true,
                                    "correctedText": editedText,
                                    "reactionsUpdate": false
                                ]
                            )
                        }
                    }
                case .retract:
                    self.account.retractMessage(mlMessage)
                case .moderate:
                    messageToModerate = mlMessage
                case .delete:
                    Task { @MainActor in
                        await Task.detached(priority: .userInitiated) {
                            mlMessage.deleteLocally()
                        }.value

                        self.messages.removeAll(where: {$0.id == message.id})
                        // Update active chats if necessary
                        MLNotificationQueue.current().post(
                            name: Notification.Name(kMonalContactRefresh),
                            object: self.account,
                            userInfo: ["contact": self.contact.obj]
                        )
                    }
                case .showError:
                    let errorType: String? = mlMessage.errorType
                    let errorReason: String? = mlMessage.errorReason
                    let description = MessageSendError.describe(errorType: errorType, errorReason: errorReason, isGroup: mlMessage.isMuc)
                    //(a moment later: an alert shown while the message menu is closing does not appear)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        alertPrompt = AlertPrompt(title: Text("Message not sent"), message: Text(description), dismissLabel: Text("Close"))
                    }
                case .resend:
                    //isaCloud: resent at once, without asking first (Isadora, 03/11/2026): "Resend" is already the answer. The question was a
                    //root action sheet, which on iOS 26+ came up as a popover cut down to one line on the navigation bar
                    Task { @MainActor in
                        let messageId = mlMessage.messageId
                        await Task.detached(priority: .userInitiated) {
                            DataLayer.sharedInstance().clearError(ofMessageId: messageId)
                        }.value

                        mlMessage.errorType = ""
                        mlMessage.errorReason = ""
                        let isUpload = mlMessage.messageType == kMessageTypeFiletransfer
                        let isEncrypted = mlMessage.encrypted || self.contact.isEncrypted
                        self.account.sendMessage(mlMessage.messageText,
                                                 to: self.contact.obj,
                                                 isEncrypted: isEncrypted,
                                                 isUpload: isUpload,
                                                 andMessageId: mlMessage.messageId)
                        MLNotificationQueue.current().post(
                            name: Notification.Name(kMLMessageSentToContact),
                            object: self.account,
                            userInfo: ["contact": self.contact.obj]
                        )
                    }
            }
        })
        /*
        .swipeActions(edge: .leading, performsFirstActionWithFullSwipe: true, items: [
            SwipeAction(action: { (message, defaultActionClosure) in
                defaultActions(message, .reply)
            }, activeFor: { !$0.user.isCurrentUser }, background: .blue) {
                VStack {
                    Image(systemName: "arrowshape.turn.up.left")
                        .imageScale(.large)
                        .foregroundStyle(.white)
                        .frame(height: 30)
                    Text("Reply")
                        .foregroundStyle(.white)
                        .font(.footnote)
                }
            }
        ])
        */
        // isaCloud: pulling a message to the right replies to it, like "Reply" in the message menu
        .onSwipeToReply(activeFor: { message in
            (message as! ChatViewMessage).replyQuoteText != nil
        }, onReply: { message in
            let chatMessage = message as! ChatViewMessage
            guard let text = chatMessage.replyQuoteText else {
                return
            }
            inputModel.quote(author: QuoteAuthor.name(for: chatMessage.innerMessage.obj), text: text, quotedMessageId: chatMessage.quotableMessageId)
        })
        //isaCloud: a tap on the quote (the first block of a reply) goes to the message it quotes (see jumpToQuotedMessage())
        //isaCloud: a quote with no id of the original gets a small info icon; its tap shows, in a small balloon over the quote, why it does not jump
        .onQuoteTap(isLinked: { message in
            (message as! ChatViewMessage).innerMessage.obj.quotedMessageId != nil
        }, unlinkedHint: NSLocalizedString("This quote is not linked to the original message", comment: "isaCloud: balloon over a quote that has no link to the message it quotes")) { message in
            jumpToQuotedMessage((message as! ChatViewMessage).innerMessage.obj)
        }
        .onMessageReaction(didReactTo: { message, reaction in
            let mlMessage = (message as! ChatViewMessage).innerMessage.obj
            switch reaction.type {
                case .emoji(let emoji):
                    //isaCloud: an option of a poll is a vote (the whole set of reactions of the user, see votePoll), not a plain reaction
                    if let pollJSON = mlMessage.poll, PollCardRules.isOptionEmoji(emoji, of: PollCardRules.optionEmojis(pollJSON: pollJSON, closingJSON: nil)) {
                        votePoll(emoji, in: message)
                        return
                    }
                    var currentReactions: NSMutableOrderedSet = []
                    for reactionsInfo in mlMessage.reactions {
                        if reactionsInfo.contact.isSelf {
                            currentReactions = NSMutableOrderedSet(orderedSet: reactionsInfo.reactions)
                        }
                    }
                    if currentReactions.contains(emoji) {
                        currentReactions.remove(emoji)
                    } else {
                        currentReactions.add(emoji)
                        RecentReactions.record(emoji)     //isaCloud: only adding a reaction moves its emoji to the front of the row
                    }
                    self.account.sendReactions(currentReactions, for:mlMessage)
            }
        }, canReactTo: { message in
            //isaCloud: a message on its way has no history id yet, so it cannot be reacted to
            if (message as! ChatViewMessage).isPending {
                return false
            }
            //don't allow reactions in mucs without occupant-id support
            let mlMessage = (message as! ChatViewMessage).innerMessage.obj
            let retval = !mlMessage.isMuc || 
                (mlMessage.stanzaId != nil && self.account.mucProcessor.getRoomFeatures(forMuc:mlMessage.chatContact.contactJid).contains("urn:xmpp:occupant-id:0"))
            DDLogDebug("Checking if we can react to: \(String(describing:mlMessage)) --> \(String(describing:retval))")
            return retval
        }, availableReactionsFor: { message in
            //isaCloud: the row of the long press menu: the recently used emojis, then the ones already on this message
            let mlMessage = (message as! ChatViewMessage).innerMessage.obj
            var ownReactions: [String] = []
            for reactionsInfo in mlMessage.reactions {
                if reactionsInfo.contact.isSelf {
                    ownReactions = reactionsInfo.reactions.array.compactMap { $0 as? String }
                }
            }
            let row: [String] = RecentReactions.row(recent: RecentReactions.current(), own: ownReactions)
            return row.map { ReactionType.emoji($0) }
        }, shouldShowOverviewFor: { _ in
            // who reacted with what is shown by tapping the reactions of a message, not above the long press menu
            false
        })
        .autoFocusTextInputOnChatOpen(chatViewDefaultsDB.showKeyboardOnChatOpen)
        //isaCloud: the button under an audio bubble starts or cancels its transcription (see TranscriptionUI)
        .onAudioTranscriptionAction { message in
            handleAudioTranscriptionAction(message)
        }
        .showUsername(contact.isMuc)
        .scrollTo(jumpScrollParams)      //isaCloud: see jumpToSearchedMessage()
        .messageMenuAnimationDuration(0.25)     //isaCloud: 0.4 s in all from the touch to the open menu (0.15 s long press, see UIList.swift, + 0.25 s); was 0.1 s until 03/11/2026
        .reactionsBelowBubble(!chatViewDefaultsDB.reactionsAboveMessages)       //isaCloud: in the footer, unless the setting asks for the old place
        .setMessageFont(ChatTextSize.messageFont(system: dynamicTypeSize, step: chatViewDefaultsDB.chatTextSizeStep))      //isaCloud: see ChatTextSize
        .setMessageTimeFont(ChatTextSize.timeFont(system: dynamicTypeSize, step: chatViewDefaultsDB.chatTextSizeStep))
        .timeAlwaysBelowText(true)      //isaCloud: the time and the lock under the text, like under the media
        .fullscreenSingleAttachment(true)      //isaCloud: the viewer shows only the tapped photo (no album sending here), with close and share always visible; see docs/feature-visualizador-mostra-foto-unica.md
        .tapAvatarClosure { user, _ in
            // mentions use only the nick: the verified emoji of the name is not part of it
            inputModel.setText(inputModel.text + "\(ChatNameWithHats.nick(from: user.name)), ")
        }
        .linkPreviewsEnabled(chatViewDefaultsDB.showURLPreview && !isaCloudSupervised)      //isaCloud supervision: no link preview (and no request) in a supervised chat
        .listHidden(isSettlingJump && !jumpKeepsListVisible)      //isaCloud: the list fades out while a jump settles; the input bar and the "Loading…" hint stay (see JumpHint)
        //isaCloud: a zero-height strip between the list and the input bar; the typing bubble hangs above it, over the bottom of the list, so the list never changes height.
        //Attached here, among the ExyteChat modifiers that return ChatView (.chatTheme returns some View, so it comes after)
        .betweenListAndInputViewBuilder {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 0)
                .overlay(alignment: .bottomLeading) {
                    if showsTypingBubble {
                        TypingBubble()
                            .padding(.leading, 12)
                            .padding(.bottom, 6)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: showsTypingBubble)
                .allowsHitTesting(false)
        }
        .contentInsets(bottom: showsTypingBubble ? ChatView.typingBubbleRoom : 0)      //isaCloud: room for the typing bubble, see scrollWithTypingRoom()
        .onContentOffsetChange { offset in
            listOffset.value = offset
        }
        .checkFileSizeClosure { file in
            MLFiletransfer.checkMimeTypeAndSize(forHistoryID: Int(file.id)! as NSNumber)
        }
        .downloadFileClosure { file in
            MLFiletransfer.downloadFile(forHistoryID: Int(file.id)! as NSNumber)
        }
        .filePreviewHardlinksDirectory(HelperTools.filePreviewHardlinksDirectory())
        .enableLoadMore(offset: 10) {
            loadHistory()
        }
        .chatTheme(
            ChatTheme(
                // isaCloud: the messages the user sends use the colours of Settings > User Interface > Appearance (default: pink with
                // white text). The colours are read from the observed settings here, so the view is built again when they change
                colors: ChatTheme.Colors(
                    messageMyBG: IsaCloudBubbleColors.bubble(chatViewDefaultsDB.ownBubbleColorHex),
                    messageMyText: IsaCloudBubbleColors.text(chatViewDefaultsDB.ownBubbleTextColorHex),
                    messageMyTimeText: IsaCloudBubbleColors.time(chatViewDefaultsDB.ownBubbleTextColorHex),
                    sendButtonBackground: IsaCloudBubbleColors.bubble(chatViewDefaultsDB.ownBubbleColorHex),
                    // isaCloud: the "+" of the reaction details sheet keeps the isaCloud pink, whatever the colour of the bubbles
                    reactionAddButtonBG: Color("isaCloudPink")
                ),
                //isaCloud: ExyteChat draws nothing for a message that reached the server (its "sent" image is empty), so the
                //message had no icon between the clock and the delivery confirmation: it gets a dotted check in a circle, while the
                //hollow check in a circle (delivered to the device) and the filled one (read) keep the library's icons
                images: self.backgroundImage != nil ?
                    .init(sent: Image(uiImage: IsaCloudStatusIcons.sentToServer), background: ChatTheme.Images.Background(Image(uiImage: self.backgroundImage!))) :
                    .init(sent: Image(uiImage: IsaCloudStatusIcons.sentToServer))
            )
        )
        //isaCloud: the SwiftUI text inside the chat (names, quotes, reactions, input bar) follows the same step as the fonts above.
        //Only the chat's subtree gets it: the sheets and the toolbar, attached after this modifier, keep the system size
        .dynamicTypeSize(ChatTextSize.dynamicTypeSize(system: dynamicTypeSize, step: chatViewDefaultsDB.chatTextSizeStep))
        .overlay(alignment: .top) {      //isaCloud: shown while a jump to a message settles (see startJumpSafetyTimers()); after the ExyteChat modifiers, which return ChatView
            if showJumpHint {
                JumpHint()
                    .padding(.top, 16)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .top) {      //isaCloud: the notice of a tap on a quote whose message is not there (see showQuoteNotice())
            if let quoteNotice {
                QuoteNoticeHint(notice: quoteNotice)
                    .padding(.top, 16)
                    .transition(.opacity)
            }
        }
        .sheet(isPresented: $showMediaPicker) {
            //isaCloud: the system picker (see SystemMediaPicker)
            SystemMediaPicker(isPresented: $showMediaPicker, onLoadingStarted: { hasVideo in
                //isaCloud: the items are still loading (a video only in iCloud can take seconds): the input shows "Preparing..." until onPicked
                inputModel.setPreparing(ChatInputPreparing(current: 1, total: 1, isVideo: hasVideo))
            }, onPicked: { medias, failures in
                //isaCloud: the loading is over, whatever the result: the "Preparing..." of onLoadingStarted ends here
                inputModel.setPreparing(nil)
                //isaCloud: an item that could not be loaded (e.g. a video only in iCloud, without a connection) is told in a notice; the loaded ones go on
                if failures.count > 0 {
                    let noticeText = failures.needsNetwork
                        ? NSLocalizedString("This item is in iCloud and needs a connection to be downloaded. Try again when you are online.", comment: "notice above the input when a gallery item is only in iCloud and the phone has no connection to download it")
                        : NSLocalizedString("Could not load the item from the gallery. If it is in iCloud, it needs a connection to be downloaded.", comment: "notice above the input when a gallery item could not be loaded and it may be only in iCloud")
                    inputModel.showNotice(noticeText, duration: 6, isError: true)
                }
                //isaCloud: nothing loaded (all failed): the notice above is the whole answer
                guard !medias.isEmpty else {
                    return
                }
                //isaCloud: only a gallery video has a check; photos are added at once. While a video is checked, the input shows "Preparing video..."
                guard medias.contains(where: { $0.isVideo }) else {
                    addPickedMedias(medias, convertsVideo: true)
                    return
                }
                inputModel.setPreparing(ChatInputPreparing(current: 1, total: 1, isVideo: true))
                let uploadSize = liveAccount.connectionProperties.uploadSize
                DDLogInfo("Gallery pick: \(medias.count) item(s), server upload limit \(uploadSize) bytes")
                //read on the main thread; the background task gets only the URLs and this number
                Task.detached {
                    let checked = ChatView.checkVideosOverServerLimit(medias, uploadSize: uploadSize)
                    DDLogInfo("Gallery pick checked: \(checked.accepted.count) accepted, alert: \(checked.alert ?? "none")")
                    await MainActor.run {
                        inputModel.setPreparing(nil)
                        if let alert = checked.alert {
                            serverLimitAlertMessage = alert
                        }
                        addPickedMedias(checked.accepted, convertsVideo: true)
                    }
                }
            })
        }
        .fullScreenCover(isPresented: $showCamera) {
            //isaCloud: the camera for an attachment (see CameraPicker)
            CameraPicker(isPresented: $showCamera, maximumVideoDuration: cameraMaximumVideoDuration, onPicked: { medias in
                addPickedMedias(medias, convertsVideo: true)
            })
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            addFiles(result)
        }
        .sheet(isPresented: $showLocationPicker) {
            LocationPickerView(onSend: { coordinate in
                sendLocation(coordinate)
            })
        }
        //isaCloud: the sheet that creates a poll (PollViews.swift); the poll is sent once the sheet has closed its form
        .sheet(isPresented: $showCreatePoll) {
            PollCreateView(onCreate: { pollJSON in
                sendPoll(pollJSON)
            })
        }
        //isaCloud: closing a poll freezes its results for everyone, so it is confirmed first (the chat has other alerts: a dialog, not an alert)
        .confirmationDialog(Text("Close the poll?"), isPresented: $showClosePollDialog, titleVisibility: .visible) {
            Button(NSLocalizedString("Close poll", comment: "message menu: the creator of a poll closes it, its results freeze for everyone"), role: .destructive) {
                if let pollMessage = pollToClose {
                    closePoll(pollMessage)
                }
                pollToClose = nil
            }
            Button(NSLocalizedString("Cancel", comment: "poll sheet: closes without creating the poll"), role: .cancel) {
                pollToClose = nil
            }
        } message: {
            Text("Closing freezes the results for everyone, and it cannot be reopened.")
        }
        .sheet(item: $gifPickerMode) { mode in
            GifPickerView(keys: GifKeys.fromBundle(Bundle.main.infoDictionary), onPick: { url in
                inputModel.addAttachment(ChatInputAttachment(kind: .animatedGif, url: url))
            }, onPickSticker: { url in
                //isaCloud: a GIF sent as a sticker is kept in the library as a GIF and goes out at once (the library keeps its copy)
                let data = try? Data(contentsOf: url)
                try? FileManager.default.removeItem(at: url)
                guard let data, let sticker = StickerLibrary.shared.add(data: data) else {
                    //(a moment later: an alert shown while the picker is closing does not appear)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        alertPrompt = AlertPrompt(title: Text("Could not save the sticker"), dismissLabel: Text("Close"))
                    }
                    return
                }
                sendSticker(sticker)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    inputModel.showNotice(NSLocalizedString("Sticker saved", comment: "notice above the input after a sticker was added to the library"))
                }
            }, startAsSticker: mode == .sticker)
        }
        //isaCloud: stickers (Stickers.swift)
        .sheet(isPresented: $showStickerPicker) {
            StickerPickerView(onPick: { sticker in
                sendSticker(sticker)
            }, onCreateWithGif: {
                //(a moment later: the sticker sheet is closing and two sheets cannot change at once)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    openGifPicker(.sticker)
                }
            })
        }
        .sheet(item: $selectedContactForContactDetails) { selectedContact in
            AnyView(AddTopLevelNavigation(withDelegate:nil, to:ContactDetails(delegate:nil, contact:selectedContact)))
        }
        //TODO: modernize action sheet usage in all other swiftui files to be in line with this implementation here
        //TODO: e.g. same usage like alert prompt below
        .actionSheet(isPresented: $confirmationPrompt.optionalMappedToBool()) {
            ActionSheet(title: confirmationPrompt!.title, message: confirmationPrompt!.message, buttons: confirmationPrompt!.buttons)
        }
        //TODO: modernize alert prompt usage in all other swiftui files to be in line with this implementation here
        //TODO: e.g. non-hardcoded dismiss button text and usage of optionalMappedToBool and dismissCallback
        //somehow the order of alert modifiers is important: they have to come after all sheet modifiers
        //isaCloud: the camera is off for this app (the same text the old chat shows, with the shortcut to Settings)
        .alert(NSLocalizedString("Camera permissions missing", comment: "Camera permissions missing warning"), isPresented: $showCameraPermissionAlert) {
            Button("OK", role: .cancel) {}
            Button(NSLocalizedString("Settings", comment: "Camera permissions missing warning")) {
                if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(settingsURL)
                }
            }
        } message: {
            Text(NSLocalizedString("Monal is not allowed to access the camera", comment: "Camera permissions missing warning"))
        }
        //isaCloud: a scheduling or a cancel the server refused (ScheduledMessages.swift): one OK button, the message is the title
        .alert(scheduledAlertMessage ?? "", isPresented: Binding(get: { scheduledAlertMessage != nil }, set: { if !$0 { scheduledAlertMessage = nil } })) {
            Button("OK", role: .cancel) {
                scheduledAlertMessage = nil
            }
        }
        //isaCloud: one OK button; the message is the title, so the alert has no body text
        .alert(serverLimitAlertMessage ?? "", isPresented: Binding(get: { serverLimitAlertMessage != nil }, set: { if !$0 { serverLimitAlertMessage = nil } })) {
            Button("OK", role: .cancel) {
                serverLimitAlertMessage = nil
            }
        }
        .alert(isPresented: $alertPrompt.optionalMappedToBool()) {
            let callback = alertPrompt!.dismissCallback
            return Alert(title: alertPrompt!.title, message: alertPrompt!.message, dismissButton:.default(alertPrompt!.dismissLabel, action: {
                if let callback = callback {
                    callback()
                }
            }))
        }
        .richAlert(isPresented: $messageToModerate, title:Text("Moderating message")) { mlMessage in
            VStack(alignment: .leading) {
                Text("Enter the moderation reason:")
                TextField(NSLocalizedString("Spam", comment: "placeholder for the message moderation reason"), text: $moderationReason, onEditingChanged: { isEditingReason = $0 })
                .submitLabel(.continue)
                .addClearButton(isEditing: isEditingReason, text: $moderationReason)
                
                if let _ = mlMessage.participantJid {
                    Toggle(isOn: $blockOnModeration) {
                        Text("Block this user")
                    }
                }
            }.textFieldStyle(.roundedBorder)
        } buttons: { mlMessage in
            Button(action: {
                let promise = showPromisingLoadingOverlay(self.overlay, headline: "Retracting message", description: "") {
                    self.account.moderateMessage(mlMessage, withReason: moderationReason)
                    // Reset moderationReason to its default value only after the moderation was sent
                    // (`promise` executes after the rest of the `action` closure. So we don't want to
                    // reset moderationReason when the alert is dismissed like other State variables,
                    // because the moderation isn't sent yet at that point.)
                    moderationReason = "Spam"
                    return Guarantee.value(())
                }
                if blockOnModeration, let participantJid = mlMessage.participantJid {
                    let _ = promise.done { _ in
                        showPromisingLoadingOverlay(self.overlay, headlineView: Text("Blocking user"), descriptionView: Text("Blocking \(participantJid)")) {
                            DDLogVerbose("Changing affiliation of \(participantJid) to: \(String(describing:kMucAffiliationOutcast))...")
                            return account.mucProcessor.setAffiliation(kMucAffiliationOutcast, ofUser:participantJid, inMuc:contact.obj.contactJid).toTypedPromise()
                        }.catch { error in
                            alertPrompt = AlertPrompt(
                                title: Text("Error blocking user!"),
                                message: Text(error.localizedDescription),
                                dismissLabel: Text("Close")
                            )
                        }
                    }
                }
                // Reset the State variables (except moderationReason) to their default values, as the alert is dismissed
                messageToModerate = nil
                blockOnModeration = true
            }) {
                Text("Moderate")
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity)
            }
            
            Button(action: {
                messageToModerate = nil
                moderationReason = "Spam"
                blockOnModeration = true
            }) {
                Text("Cancel")
                    .foregroundColor(.accentColor)
                    .fontWeight(.bold)
                    .frame(maxWidth: .infinity)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                //make sure to take all space available, otherwise we'll get aligned to the center
                //of the navigation bar instead of the leading edge
                ZStack {
                    Color.clear
                    
                    HStack {
                        Button {
                            selectedContactForContactDetails = contact
                        } label: {
                            HStack {
                                Image(uiImage: contact.avatar)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 35, height: 35)

                                //isaCloud: with more than one account, a line under the name tells which account this chat belongs to (same as in the chats and contacts lists)
                                let accountJid = HelperTools.accountJidToShow(forAccountID: contact.accountID)
                                let isTyping = contact.isTyping as Bool
                                //the number of people sits next to the name of a group or channel, so it is not a line of its own
                                let hasPersonCount = contact.isMuc && mucPersonCount > 0
                                //in a group or channel "Typing..." takes the place of the account line, so the title keeps two lines
                                //TODO: the account line is off for now in one-to-one chats (name, account and last seen are three lines and it does not look good there): to bring it back, use the commented condition below
                                //let showsAccountLine = accountJid != nil && !(contact.isMuc && isTyping)
                                let showsAccountLine = contact.isMuc && accountJid != nil && !isTyping
                                //read with an explicit type: in `contact.lastInteractionTime != nil` Swift infers `Any.Type` for the wrapper's generic subscript and the cast throws as soon as the contact has a last interaction
                                let lastInteractionDate: Date? = contact.lastInteractionTime
                                let hasDetailLine = isTyping || (!hasPersonCount && lastInteractionDate != nil)
                                //only a one-to-one chat can get three lines (name, account, last seen; the account line is off for now there, see above); they need smaller fonts to fit the 44 pt navigation bar of iOS 18
                                let isCompact = showsAccountLine && hasDetailLine
                                VStack(alignment: .leading, spacing: 0) {
                                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                                        Text(contact.contactDisplayName as String)
                                            .fontWeight(.semibold)
                                            .font(isCompact ? .subheadline : .headline)
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        if hasPersonCount {
                                            //isaCloud: how many people are in the group or channel
                                            Text("(\(mucPersonCount))")
                                                .font(.footnote)
                                                .foregroundColor(Color(hex: "AFB3B8"))
                                                .fixedSize()
                                                .accessibilityLabel(Text(mucPersonCountLabel(isGroup: contact.obj.mucType == kMucTypeGroup, count: mucPersonCount)))
                                        }
                                    }

                                    if showsAccountLine, let accountJid {
                                        HStack(spacing: 3) {
                                            Image(systemName: "person.crop.circle")
                                                .imageScale(.small)     //the circle glyph looks bigger than the letters at the same font size
                                            Text(accountJid)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }
                                        .foregroundColor(Color(UIColor.secondaryLabel))
                                        .font(isCompact ? .caption2 : .caption)
                                    }

                                    if isTyping {
                                        Text("Typing...")
                                            .font(isCompact ? .caption2 : .footnote)
                                            .foregroundColor(Color(hex: "AFB3B8"))
                                    } else if !hasPersonCount, let lastInteractionDate {
                                        TimelineView(.periodic(from: lastInteractionDate, by: 60.0)) { _ in
                                            //isaCloud C52: use the date unwrapped above, never read it again from the wrapper in here: this closure can run after a presence set lastInteractionTime to nil
                                            //but before the header around it is rebuilt, and the wrapper throws when nil is read as a non-optional Date (the header is rebuilt with the new date on every change)
                                            let lastSeen = HelperTools.formatLastInteraction(lastInteractionDate)
                                            //isaCloud: "Last seen: 2 hours ago" loses the label and gets an eye in a circle (same size as the account icon);
                                            //the translated text is cut after its colon, so no new strings are needed. "Just seen" and "Online" have no colon and stay as they are.
                                            if let colon = lastSeen.firstIndex(where: { $0 == ":" || $0 == "：" }) {
                                                HStack(spacing: 3) {
                                                    //an outlined circle with a solid eye inside (no SF Symbol is like that; eye.fill is too small here and its pupil looks like an outlined eye): the circle has the size of the account icon
                                                    Image(systemName: "circle")
                                                        .imageScale(.small)
                                                        .font(isCompact ? .caption2 : .caption)
                                                        .overlay(SolidEyeShape().fill(style: FillStyle(eoFill: true)))
                                                    Text(lastSeen[lastSeen.index(after: colon)...].trimmingCharacters(in: .whitespaces))
                                                        .font(isCompact ? .caption2 : .footnote)
                                                        .lineLimit(1)
                                                }
                                                .foregroundColor(Color(hex: "AFB3B8"))
                                                .accessibilityElement(children: .ignore)
                                                .accessibilityLabel(Text(lastSeen))
                                            } else {
                                                Text(lastSeen)
                                                    .font(isCompact ? .caption2 : .footnote)
                                                    .foregroundColor(Color(hex: "AFB3B8"))
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        // When used in the toolbar, the default button style doesn't have any size constraints.
                        // => use a different button style to ensure the truncation of long contact names.
                        .buttonStyle(.borderless)
                        Spacer()
                    }
                }
            }
            
            loadingIndicatorToolbarItem
            ToolbarItemGroup(placement: .topBarTrailing) {
                if ownRole == kMucRoleVisitor {
                    Button {
                        let _ = showPromisingLoadingOverlay(overlay, headline:"Requesting Voice") {
                            Guarantee { $0(contact.obj.account?.mucProcessor.requestVoice(inMuc:contact.obj.contactJid)) }
                        }
                    } label: {
                        Image(systemName: "lightbulb")
                            .foregroundStyle(Color("isaCloudPink"))
                    }
                }
                
                if contact.isMuc && ownRole == kMucRoleModerator && voiceRequests.count > 0 {
                    Button {
                        //TODO: open sheet with voice requests
                    } label: {
                        Image(systemName: "questionmark.bubble")
                            .foregroundStyle(Color("isaCloudPink"))
                    }
                }
                
                if !(contact.isMuc || contact.isSelf) {
                    Button {
                        let activeChats = (UIApplication.shared.delegate as! MonalAppDelegate).activeChats!
                        if voipProcessor.obj.getActiveCall(with:contact.obj) == nil && !DataLayer.sharedInstance().checkCap("urn:xmpp:jingle-message:0", forUser:contact.contactJid, onAccountID:contact.accountID) {
                            confirmationPrompt = ConfirmationPrompt(
                                title: Text("Missing Call Support"),
                                message: Text("Your contact may not support calls. Your call might never reach its destination."),
                                buttons: [
                                    .default(
                                        Text("Try nevertheless"),
                                        action: {
                                            activeChats.call(contact.obj, withUIKitSender:nil)
                                        }
                                    ),
                                    .cancel(
                                        Text("Cancel"),
                                        action: { }
                                    )
                                ]
                            )
                        } else {
                            activeChats.call(contact.obj, withUIKitSender:nil)
                        }
                    } label: {
                        if (voipProcessor.activeCalls as [MLCall]).contains(where:{ $0.isEqual(to:contact.obj) }) {
                            Image(systemName: "phone.connection.fill")
                                .foregroundStyle(Color("isaCloudPink"))
                        } else {
                            Image(systemName: "phone.fill")
                                .foregroundStyle(Color("isaCloudPink"))
                        }
                    }
                }
                
                //isaCloud: groups and channels only show the state, without an action (the encryption of a group is changed in its details)
                if !contact.isMuc {
                    Button {
                        guard !HelperTools.isContactBlacklistedForEncryption(contact.obj) else {
                            return
                        }
                        if contact.isEncrypted {
                            DDLogVerbose("Showing should disable encryption confirmation...")
                            showShouldDisableEncryptionConfirmation(true)
                        } else {
                            showCannotEncryptAlert(!contact.obj.toggleEncryption(true))
                        }
                    } label: {
                        if contact.isEncrypted {
                            Label {
                                Text("Messages are encrypted")
                            } icon: {
                                Image(systemName: "lock.fill")
                            }
                        } else {
                            Label {
                                Text("Messages are NOT encrypted")
                            } icon: {
                                //isaCloud: red only while the button works; where encryption is not possible (public channels) it stays gray
                                Image(systemName: "lock.open.fill")
                                    .foregroundColor(encryptionButtonDisabled ? nil : .red)
                            }
                        }
                    }
                    .tint(Color("isaCloudPink"))
                    .disabled(encryptionButtonDisabled)
                    .confirmationDialog(Text("Disable encryption?"), isPresented: $showDisableEncryptionDialog, titleVisibility: .visible) {
                        Button("No, keep encryption activated", role: .cancel) { }
                        Button("Yes, deactivate encryption", role: .destructive) {
                            contact.obj.toggleEncryption(false)
                        }
                    } message: {
                        Text("Do you really want to disable encryption for this contact?")
                    }
                }
            }
            encryptionIndicatorToolbarItem
        }
        .sheet(isPresented: Binding(get: { messageToForward != nil }, set: { if !$0 { messageToForward = nil } })) {
            MessageForwardPicker { destinations in
                //(closing the sheet clears the item: it is read before)
                let item = messageToForward
                messageToForward = nil
                //isaCloud: a contact that has not accepted yet and has no keys gets a question first (see askToSendWithoutEncryption)
                let dispatch: ([MLContact], Bool) -> Void = { targets, plain in
                    switch item {
                    case .text(let text)?:
                        forward(text, to: targets, plain: plain)
                    case .file(let messageDBId, let message)?:
                        Task { await forwardFile(messageDBId, message, to: targets, plain: plain) }
                    case nil:
                        break
                    }
                }
                let waiting = destinations.filter { needsPlainSendPrompt($0) }
                if waiting.isEmpty {
                    dispatch(destinations, false)
                } else {
                    let ready = destinations.filter { destination in !waiting.contains { $0.isEqual(toContact: destination) } }
                    askToSendWithoutEncryption({
                        if !waiting.isEmpty {
                            dispatch(waiting, true)
                        }
                        if !ready.isEmpty {
                            dispatch(ready, false)
                        }
                    }, cancel: {
                        if !ready.isEmpty {
                            dispatch(ready, false)
                        }
                    }, destinationPending: waiting.contains { !$0.isSubscribedTo })
                }
            }
        }
        //isaCloud: the share sheet of an audio or a document ("Share…" in the message menu); its copy is removed when it closes
        .sheet(item: $fileToShare, onDismiss: {
            if let folder = sharedCopyFolder {
                try? FileManager.default.removeItem(at: folder)
                sharedCopyFolder = nil
            }
        }) { file in
            ActivityViewController(activityItems: [file.url])
        }
        //isaCloud: after all the sheets (see the note above the camera alert): the send to a contact that has not accepted yet
        .alert(plainSendDestinationPending ? Text("Contact has not accepted yet") : Text("Encryption not available yet"), isPresented: $plainSendPrompt) {
            Button("Send without encryption this time") {
                let action = plainSendAction
                plainSendAction = nil
                plainSendCancelAction = nil
                action?()
            }
            Button("Cancel", role: .cancel) {
                let cancel = plainSendCancelAction
                plainSendAction = nil
                plainSendCancelAction = nil
                cancel?()
            }
        } message: {
            if plainSendDestinationPending {
                Text("Without encryption keys the message can't be encrypted. You can send it without encryption just this time, or cancel and wait for the contact to accept.")
            } else {
                Text("This contact has no encryption keys yet, so the message can't be protected. You can send it without encryption just this time, or cancel and try again in a moment.")
            }
        }
        .toolbarRole(.editor)       //make sure to never show the title of the previous view in the back bar button
        .canContainExternalLinks()
        .addLoadingOverlay(overlay)
        .navigationBarTitleDisplayMode(.inline)
        //isaCloud: the messages scheduled in this chat change when one is sent, cancelled or scheduled (see DataLayer)
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalIsaCloudScheduledMessagesUpdated))) { _ in
            reloadScheduled()
        }
        .onAppear {
            reloadScheduled()       //isaCloud: scheduled messages of this chat (see ScheduledMessages.swift)
            refreshIsaCloudSupervision()
            //isaCloud: opened at the first unread message of a group or channel; must be read before refreshCounter marks everything as read
            if jumpToHistoryId == nil, contact.obj.isMuc, let firstUnread = DataLayer.sharedInstance().firstUnreadHistoryId(forBuddy: contact.contactJid, forAccount: contact.accountID, maxMessages: UInt(ChatView.maxUnreadMessagesToOpenAt)) {
                jumpToHistoryId = firstUnread
                isSettlingJump = true
                //isaCloud: the first unread message without the limit: the line is drawn only if the chat really opens there (with more unread messages than maxUnreadMessagesToOpenAt it opens further on, and the line would be wrong)
                let trueFirst = DataLayer.sharedInstance().firstUnreadHistoryId(forBuddy: contact.contactJid, forAccount: contact.accountID, maxMessages: UInt.max)
                if trueFirst?.isEqual(firstUnread) == true {
                    readMarker.historyId = firstUnread
                }
            }
            MLNotificationManager.sharedInstance().currentContact = self.contact.obj
            loadChatBackground()
            mucPersonCount = countMucPersons(of: contact, ownJid: account.connectionProperties.identity.jid)    //isaCloud

            checkOmemoSupport(withAlert:false)
            let messageDraft = DataLayer.sharedInstance().loadMessageDraft(self.contact.contactJid, forAccount:self.account.accountID)
            if let messageDraft, !messageDraft.isEmpty {
                //isaCloud: the draft is the whole body; its reply chip comes back as a chip when the body still starts with it
                inputModel.restore(messageDraft, savedQuote: ChatInputQuoteStore.load(accountID: self.account.accountID, jid: self.contact.contactJid))
            }
            loadHistory()
            //isaCloud: the attachments still on their way (the chat was left and opened again) come back at the end, once each (see PendingUploadQueue)
            for bubble in PendingUploadQueue.shared.pending(forAccountID: contact.accountID, jid: contact.contactJid) where !messages.contains(where: { $0 === bubble }) {
                messages.append(bubble)
            }
            jumpToSearchedMessage()      //isaCloud
            //isaCloud: a photo shared from another app is uploaded right after this chat opens, and the "uploading" notice of the outbox
            //(kMonalShareOutboxUpdate) can come before this view listens: the outbox itself says whether something is on its way
            if DataLayer.sharedInstance().hasShareSheetUpload(forJid: contact.contactJid, onAccount: contact.accountID) {
                inputModel.setOutboxUploading(true)
            }
            if self.contact.obj.isMuc {
                ownRole = DataLayer.sharedInstance().getOwnRole(inGroupOrChannel: contact.obj) ?? kMucRoleNone
                voiceRequests = DataLayer.sharedInstance().getVoiceRequests(forRoom:contact.obj) as! [[String: AnyObject]]
            }
            ChatViewHelpers.refreshCounter(for: self.contact.obj)
        }
        .onDisappear {
            // When the split view is active, selecting different chats results in the old
            // view's onDisappear executing after the new view's onAppear, thus erroneously
            // making currentContact always nil.
            // This if statement ensures currentContact has the correct value.
            if MLNotificationManager.sharedInstance().currentContact == self.contact.obj {
                MLNotificationManager.sharedInstance().currentContact = nil
            }
            messageInsertionTimer?.invalidate()
            sendChatState(isTyping: false)
            //isaCloud: the draft is the whole body (the reply quote included); the reply chip is kept apart (see ChatInputQuoteStore)
            let draftBody = inputModel.composedText
            ChatInputQuoteStore.save(inputModel.quote, accountID: account.accountID, jid: contact.contactJid)
            DispatchQueue.global(qos: .userInitiated).async {
                DataLayer.sharedInstance().saveMessageDraft(self.contact.contactJid, forAccount:self.account.accountID, withComment:draftBody)
                // Update active chats to show the new draft
                MLNotificationQueue.current().post(
                    name: Notification.Name(kMonalContactRefresh),
                    object: self.account,
                    userInfo: ["contact": self.contact.obj]
                )
            }
        }
        .onChange(of: showsTypingBubble) { _, shows in
            scrollWithTypingRoom(shows)
        }
        .onChange(of: inputModel.text) { oldValue, newValue in
            // Don't send a typing notification if the only change is deletion of characters from the end.
            // This results in better UX, and avoids sending a typing notification after the automatic
            // clearing of the input text when sending a message.
            if oldValue.count > newValue.count && oldValue.starts(with: newValue) {
                return
            }
            // Workaround to avoid sending a typing notification when inserting the draft on chat open.
            // Side-effect: if the user pastes from the clipboard while the input text is empty, a typing
            // notification won't be sent unless they type more characters.
            if oldValue.isEmpty && newValue.count > 1 {
                return
            }
            sendChatState(isTyping: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalOmemoFetchingStateUpdate)).receive(on: RunLoop.main)) { notification in
            if let xmppAccount = notification.object as? xmpp, let notificationJid = notification.userInfo?["jid"] as? String {
                if xmppAccount.accountID == contact.accountID && notificationJid == contact.contactJid {
                    DDLogDebug("Got omemo fetching update: \(contact) --> \(String(describing:notification.userInfo))")
                    if let _ = (notification.userInfo?["isFetching"] as? Bool) {
                        //recheck support and show alert if needed
                        DDLogVerbose("Rechecking omemo support with alert, if needed...")
                        checkOmemoSupport(withAlert:true)
                    }
                }
            }
        }
        //isaCloud: the contact accepted (roster update) or its keys came: the line above the input goes away
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalContactRefresh)).receive(on: RunLoop.main)) { notification in
            if let notificationContact = notification.userInfo?["contact"] as? MLContact, notificationContact.isEqual(toContact: contact.obj) {
                waitingForAcceptance = isWaitingForAcceptance()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalNewMessageNotice)).receive(on: RunLoop.main)) { notification in
            DDLogVerbose("ChatView got new message notice \(String(describing:notification.userInfo))")

            guard let message = notification.userInfo?["message"] as? MLMessage else {
                unreachable("kMonalNewMessageNotice notification without message!")
            }
            if message.isEqual(self.contact.obj) {
                // Don't insert based on delay timestamp because that would make it possible to fake history entries.
                // Insert new messages in batches to work around https://github.com/exyte/Chat/issues/223
                //isaCloud: a closing whose poll is in this chat is not drawn (one card per poll); the refresh of the counter still runs below
                let drawn = withoutRedundantPollClosings([message])
                if !drawn.isEmpty {
                    enqueueNewMessages(drawn.map { ChatViewMessage($0) })
                }
            }
            ChatViewHelpers.refreshCounter(for: self.contact.obj)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalMucParticipantsAndMembersUpdated)).receive(on: RunLoop.main)) { notification in
            //isaCloud: keep the number under the name current
            if let notificationContact = notification.userInfo?["contact"] as? MLContact, notificationContact == contact.obj {
                mucPersonCount = countMucPersons(of: contact, ownJid: account.connectionProperties.identity.jid)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalRefresh)).receive(on: RunLoop.main)) { notification in
            loadMissedMessages()        //isaCloud
            ChatViewHelpers.refreshCounter(for: self.contact.obj)
            voiceRequests = DataLayer.sharedInstance().getVoiceRequests(forRoom:contact.obj) as! [[String: AnyObject]]
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalFiletransferInfoUpdated)).receive(on: RunLoop.main)) { notification in
            //isaCloud: a received file gets its type and size after the message arrived; show it with them
            guard let updated = notification.userInfo?["message"] as? MLMessage,
                  updated.isEqual(self.contact.obj),
                  let index = messages.firstIndex(where: { $0.historyId == updated.messageDBId }) else {
                return
            }
            messages[index] = ChatViewMessage(updated)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalMessageFiletransferUpdateNotice)).receive(on: RunLoop.main)) { notification in
            //isaCloud: a sticker is drawn without a bubble only once its picture is downloaded (see the messageBuilder). ExyteChat redraws a row only when
            //its id, position, status, reactions or `triggerRedraw` differ from the row it drew before, and it compares the *objects* in the list, so
            //changing the same object does nothing. So the sticker gets a new object with a new `triggerRedraw` when its picture arrives. Before this, a sticker
            //received with the chat open stayed a plain image until another message changed its position in the group (log of 16/11/2026).
            //An audio message that was downloaded gets its transcription button the same way (see TranscriptionUI).
            guard let updated = notification.userInfo?["message"] as? MLMessage,
                  updated.messageType == kMessageTypeFiletransfer,
                  updated.isEqual(self.contact.obj),
                  let index = messages.firstIndex(where: { $0.historyId == updated.messageDBId }) else {
                return
            }
            let updatedInfo = ObservableKVOWrapper(updated.fileInfo)
            guard (updatedInfo.downloadState as DownloadState.RawValue) == DownloadState.complete.rawValue,
                  updated.isSticker || (updatedInfo.isAudio && messages[index].audioTranscription == nil) else {
                return
            }
            let redrawn = ChatViewMessage(updated)
            redrawn.triggerRedraw = UUID()
            messages[index] = redrawn
        }
        //isaCloud: a poll of this group was closed by its creator, or by us (MLMessageProcessor and MLXMPPManager mark the poll and send this
        //notice). The card of the poll is drawn again: its row is redrawn only when its object is replaced (see the sticker below)
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalUpdatedMessageNotice)).receive(on: RunLoop.main)) { notification in
            //isaCloud: a vote is a reaction, and ExyteChat redraws a row only when its visible reactions change; the options of the poll are filtered out
            //of them (see ChatViewMessage.reactions), so a new vote changes nothing there and the card stayed at zero. A reaction on a poll redraws it too
            let isPollUpdate = notification.userInfo?["pollUpdate"] as? Bool == true
            let isReactionOnPoll = notification.userInfo?["reactionsUpdate"] as? Bool == true
                && ((notification.userInfo?["message"] as? MLMessage)?.poll != nil)
            //(the chat is compared by its contact)
            guard isPollUpdate || isReactionOnPoll else {
                return
            }
            //isaCloud: a poll that was adopted may have a closing on the screen already (an older page of the history showed it before the poll came):
            //it is redundant now, the poll shows the tally. Nothing is reassigned when there is nothing to remove. The poll may not be on the screen
            if isPollUpdate, (notification.userInfo?["message"] as? MLMessage)?.chatContact == self.contact.obj {
                let shownMessages = withoutRedundantPollClosings(messages.map { $0.innerMessage.obj })
                if shownMessages.count < messages.count {
                    let shownIds = Set(shownMessages.map { $0.messageDBId })
                    messages.removeAll { !shownIds.contains($0.innerMessage.obj.messageDBId) }
                }
            }
            guard let updated = notification.userInfo?["message"] as? MLMessage,
                  updated.chatContact == self.contact.obj,
                  let index = messages.firstIndex(where: { $0.historyId == updated.messageDBId }) else {
                return
            }
            //isaCloud: the notice carries the current reactions; the message may not have taken them yet when this runs (the card showed the state before the
            //last vote or the last removed vote), so they are set here before the row is drawn again
            if isReactionOnPoll, let currentReactions = notification.userInfo?["reactions"] as? [MLReactionsEntry] {
                updated.reactions = currentReactions
            }
            let redrawn = ChatViewMessage(updated)
            redrawn.triggerRedraw = UUID()
            messages[index] = redrawn
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalShareOutboxUpdate)).receive(on: RunLoop.main)) { notification in
            //isaCloud: messages sent from the share sheet go through the outbox; show the sending state and the message here
            guard let shared = notification.userInfo?["contact"] as? MLContact,
                  shared.contactJid == contact.obj.contactJid,
                  shared.accountID == contact.obj.accountID else {
                return
            }
            if let uploading = notification.userInfo?["uploading"] as? NSNumber {
                inputModel.setOutboxUploading(uploading.boolValue)
            }
            if let message = notification.userInfo?["message"] as? MLMessage {
                //isaCloud: not a plain append: a refresh of the chat can have read this message from the database before the notice arrives,
                //and ExyteChat aborts the app when two messages have the same id (crash of build 81 sharing a link into the app)
                let drawn = withoutRedundantPollClosings([message])
                if !drawn.isEmpty {
                    enqueueNewMessages(drawn.map { ChatViewMessage($0) })
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalMucOwnAffiliationOrRoleChanged)).receive(on: RunLoop.main)) { notification in
            guard let mucContact = notification.userInfo?["contact"] as? MLContact else {
                unreachable("kMonalMucOwnAffiliationOrRoleChanged notification without contact!")
            }
            if self.contact.obj.isMuc && mucContact.isEqual(self.contact.obj) {
                voiceRequests = DataLayer.sharedInstance().getVoiceRequests(forRoom:contact.obj) as! [[String: AnyObject]]
                ownRole = DataLayer.sharedInstance().getOwnRole(inGroupOrChannel: contact.obj) ?? kMucRoleNone
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalMucVoiceRequestsUpdated)).receive(on: RunLoop.main)) { notification in
            guard let mucContact = notification.userInfo?["contact"] as? MLContact else {
                unreachable("kMonalMucVoiceRequestsUpdated notification without contact!")
            }
            if mucContact.isEqual(self.contact.obj) {
                voiceRequests = DataLayer.sharedInstance().getVoiceRequests(forRoom:contact.obj) as! [[String: AnyObject]]
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kIsaCloudMessagesMovedNotice)).receive(on: RunLoop.main)) { notification in
            //isaCloud muc-light: after a gap fill the live messages of a light channel have new rows: the old ones leave the list, the new ones come in as missed messages
            guard let movedContact = notification.userInfo?["contact"] as? MLContact else {
                unreachable("Notification without contact")
            }
            if movedContact.isEqual(self.contact.obj) {
                let oldIds = (notification.userInfo?["oldIds"] as? [NSNumber]) ?? []
                self.messages.removeAll { message in oldIds.contains { $0 == message.historyId } }
                loadMissedMessages()
            }
        }
        //isaCloud: a transcription moved on (see TranscriptionManager). The bubble takes the new text in place while it stays the same kind
        //(the player is not drawn again at every percent); another kind is a new object with a new triggerRedraw, as the sticker does
        .onReceive(NotificationCenter.default.publisher(for: TranscriptionManager.changedNotification).receive(on: RunLoop.main)) { notification in
            guard let historyId = notification.userInfo?["historyId"] as? NSNumber,
                  let index = messages.firstIndex(where: { $0.historyId == historyId }) else {
                return
            }
            let shown = messages[index]
            if let current = shown.audioTranscription,
               let fresh = TranscriptionUI.bubbleTranscription(for: shown),
               current.actionTitle == fresh.actionTitle, current.label == fresh.label, current.isTranscript == fresh.isTranscript,
               (current.text == nil) == (fresh.text == nil) {
                shown.audioTranscription = fresh
            } else {
                let redrawn = ChatViewMessage(shown.innerMessage.obj)
                redrawn.triggerRedraw = UUID()
                messages[index] = redrawn
            }
        }
        //isaCloud: an attachment on its way was uploaded and sent: its bubble takes the saved message (see PendingUploadQueue)
        .onReceive(NotificationCenter.default.publisher(for: PendingUploadQueue.finishedNotification).receive(on: RunLoop.main)) { notification in
            guard let bubble = notification.userInfo?["bubble"] as? ChatViewMessage, let sent = notification.userInfo?["message"] as? MLMessage else {
                return
            }
            guard messages.contains(where: { $0 === bubble }) else {
                return
            }
            //the saved message may have reached the list by another way (see finishSending): keep one of it, ExyteChat aborts on two messages with the same id
            messages.removeAll(where: { $0 !== bubble && $0.innerMessage.obj.messageDBId == sent.messageDBId })
            queuedNewMessages.removeAll(where: { $0.innerMessage.obj.messageDBId == sent.messageDBId })
            bubble.adopt(sent)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalContactHistoryCleared)).receive(on: RunLoop.main)) { notification in
            DDLogVerbose("ChatView got history cleared notice \(String(describing:notification.userInfo))")
            guard let contact = notification.userInfo?["contact"] as? MLContact else {
                unreachable("Notification without contact")
            }
            if contact.isEqual(self.contact.obj) {
                //isaCloud: the attachments still on their way are not history: they stay in the chat (see PendingUploadQueue)
                self.messages = self.messages.filter { $0.pendingUpload != nil }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalBackgroundChanged)).receive(on: RunLoop.main)) { notification in
            loadChatBackground()
        }
        //isaCloud supervision: the circles cache may bring the supervision after the chat opened (see IsaCloudSupervision.swift)
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name(kMonalIsaCloudCirclesUpdated)).receive(on: RunLoop.main)) { _ in
            refreshIsaCloudSupervision()
        }
        .onReceive(Publishers.Merge(
            NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification).receive(on: RunLoop.main),
            NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification).receive(on: RunLoop.main)
        )) { notification in
            DDLogVerbose("ChatView of chat \(contact.obj.contactJid) received \(notification.name.rawValue)")
            sendChatState(isTyping: false)
            //isaCloud: the draft is the whole body (the reply quote included); the reply chip is kept apart (see ChatInputQuoteStore)
            let draftBody = inputModel.composedText
            ChatInputQuoteStore.save(inputModel.quote, accountID: account.accountID, jid: contact.contactJid)
            DispatchQueue.global(qos: .userInitiated).async {
                DataLayer.sharedInstance().saveMessageDraft(self.contact.contactJid, forAccount:self.account.accountID, withComment:draftBody)
                // Update active chats to show the new draft
                MLNotificationQueue.current().post(
                    name: Notification.Name(kMonalContactRefresh),
                    object: self.account,
                    userInfo: ["contact": self.contact.obj]
                )
            }
        }
    }
}

/// isaCloud: the original of a reply: the message it quotes, found by the id the reply carries (XEP-0461, see DataLayer
/// historyIdOfQuotedMessageId), in the same chat. Nil when the reply has no id, the original is not in the database, or it was retracted.
/// One lookup, used by the jump to the original, the thumbnail and the author of the quote.
enum QuotedOriginal {
    static func message(for message: MLMessage) -> MLMessage? {
        guard let quotedId = message.quotedMessageId,
              let historyId = DataLayer.sharedInstance().historyId(ofQuotedMessageId: quotedId, inChat: message.buddyName, forAccount: message.accountID),
              let quoted = MLMessage.createMessage(fromHistoryID: historyId) as MLMessage?,
              !quoted.retracted
        else {
            return nil
        }
        return quoted
    }
}

/// isaCloud: the name that a quote carries in front of its text ("Nome: texto"). In a group or channel it is the name of the sender, as
/// before. In a chat with a contact it is the contact's name for a message that came in, and my own name for one that went out, so a
/// quote always names its author (as the Android app does). Nil when the account is not enabled: there is no name to put.
enum QuoteAuthor {
    static func name(for message: MLMessage) -> String? {
        if message.isMuc || message.inbound {
            return message.contactDisplayName
        }
        guard let account = MLXMPPManager.sharedInstance().getEnabledAccount(forID: message.accountID) else {
            return nil
        }
        return MLContact.ownDisplayName(forAccount: account)
    }
}

/// isaCloud: the thumbnail of a photo, GIF or sticker that a reply quotes. The quoted message is the original (see QuotedOriginal),
/// in the same chat. Only a file already on the device is shown; a downsampled copy is made (never the original size in a list) and kept
/// in a cache. Nil in every other case: the quote stays a text label.
enum QuotedMediaPreview {
    static let maxPixelSize: CGFloat = 240
    private static let cache = NSCache<NSString, UIImage>()

    static func image(for quoted: MLMessage) -> UIImage? {
        guard quoted.messageType == kMessageTypeFiletransfer,
              let info = MLFiletransferInfo.createFiletransferInfo(for: quoted) as MLFiletransferInfo?,
              info.downloadState == .complete,
              info.isImage || quoted.isSticker,
              let url = info.fileURL
        else {
            return nil
        }
        let key = url.path as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let thumbnail = downsampledImage(at: url) else {
            return nil
        }
        cache.setObject(thumbnail, forKey: key)
        return thumbnail
    }

    private static func downsampledImage(at url: URL) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}

class ChatViewMessage: ExyteChat.Message {
    @ObservedObject var chatViewDefaultsDB = ChatViewDefaultsDB()
    private(set) var innerMessage: ObservableKVOWrapper<MLMessage>
    //isaCloud: var, because an attachment on its way takes its file info when it is saved (see adopt(_:))
    var fileInfo: ObservableKVOWrapper<MLFiletransferInfo>?
    /// isaCloud: the attachment on its way (see PendingUpload): nil for every other message, and for one that is saved
    var pendingUpload: PendingUpload?
    private var subscriptions: Set<AnyCancellable> = Set()
    private var innerSubscription: AnyCancellable?
    override var text: String {
        if self.staticLocation != nil {
            return ""
        } else if innerMessage.messageType == kMessageTypeFiletransfer && fileInfo != nil {
            return ""
        }
        return innerMessage.retracted ? NSLocalizedString("This message got retracted", comment: "") : innerMessage.messageText
    }
    override var hasText: Bool {
        return !text.isEmpty
    }
    /// What a reply to this message quotes, or nil when it cannot be replied to (a retracted message, or one without text
    /// that is none of the kinds below). A text message quotes its text. A message without text (photo, video, GIF, audio, file, location) quotes a
    /// short label such as "📷 Photo" (see QuoteFormatting.attachmentLabel).
    /// TEMPORARY: the reply is only a quote in the text of the message until Monal implements XEP-0461 (Message Replies) and
    /// XEP-0428 (Fallback Indication); with them the label is the fallback text, and the thumbnail of a photo and the jump to
    /// the original message become possible. The label says what kind of message it was, not which one.
    var replyQuoteText: String? {
        let mlMessage = innerMessage.obj
        if mlMessage.retracted {
            return nil
        }
        if hasText {
            return mlMessage.messageText
        }
        if staticLocation != nil {
            return QuoteFormatting.attachmentLabel(.location)
        }
        guard mlMessage.messageType == kMessageTypeFiletransfer, let fileInfo = fileInfo else {
            return nil
        }
        //isaCloud: these fields are nullable on a file transfer that has not been downloaded yet, and the KVO wrapper *throws*
        //when a member is nil (it was the crash of 29/10/2026: replyQuoteText -> fileInfo.mimeType -> ObservableKVOWrapperCastingError).
        //Asking for an optional keeps the cast safe.
        //isaCloud: a sticker is quoted as a sticker, not as a photo (the label is ours, see QuoteFormatting for the others)
        if mlMessage.isSticker {
            return "🎭 " + NSLocalizedString("Sticker", comment: "label of the quote when replying to a sticker, the emoji in front is not translated")
        }
        if (fileInfo.mimeType as String?) == "image/gif" {
            return QuoteFormatting.attachmentLabel(.gif)
        } else if (fileInfo.isImage as Bool?) == true {
            return QuoteFormatting.attachmentLabel(.photo)
        } else if (fileInfo.isVideo as Bool?) == true {
            return QuoteFormatting.attachmentLabel(.video)
        } else if (fileInfo.isAudio as Bool?) == true {
            return QuoteFormatting.attachmentLabel(.audio)
        }
        return QuoteFormatting.attachmentLabel(.file(name: (fileInfo.filename as String?) ?? ""))
    }
    /// isaCloud: the id a reply sends when it quotes this message (element urn:xmpp:reply:0, see ReplyFormatting.swift): any message that is
    /// not retracted and whose id is known (see QuoteFormatting.quotedMessageId). Nil otherwise: the quote is text only.
    var quotableMessageId: String? {
        let mlMessage = innerMessage.obj
        guard !mlMessage.retracted else {
            return nil
        }
        return QuoteFormatting.quotedMessageId(isMuc: mlMessage.isMuc, messageId: mlMessage.messageId, stanzaId: mlMessage.stanzaId)
    }
    /// isaCloud: the label line of a forwarded message, in bold (the text colour in our own bubbles)
    private func forwardLabelText(_ label: String) -> AttributedString {
        var attributed = AttributedString(label)
        attributed.inlinePresentationIntent = .stronglyEmphasized
        //the text colour of our own bubbles (white by default); on the light bubble of what others forward to us it would not be seen
        attributed.foregroundColor = self.user.isCurrentUser ? IsaCloudBubbleColors.mineText : Color.primary
        return attributed
    }
    /// isaCloud: the text of a message: quoted lines ("> ...") are marked as a quote (ExyteChat draws them with bars on their left, see
    /// AttributedString+Quote.swift in our ExyteChat fork); the other lines are shown as usual, with their links
    static func attributed(body text: String, linkColor: Color, isText: Bool) -> AttributedString {
        if isText && QuoteFormatting.containsQuote(text) {
            var result = AttributedString()
            var previousDepth = 0
            for (index, line) in QuoteFormatting.lines(of: text).enumerated() {
                if index > 0 {
                    // the line break between two quoted lines belongs to the quote they share (the smaller depth), so they
                    // make one quote and not two
                    var lineBreak = AttributedString("\n")
                    let shared = min(previousDepth, line.depth)
                    if shared > 0 {
                        lineBreak.quoteDepth = shared
                    }
                    result.append(lineBreak)
                }
                if line.depth > 0 {
                    var quoted = AttributedString(line.text)
                    quoted.quoteDepth = line.depth
                    result.append(quoted)
                } else {
                    result.append(line.text.linkify(linkColor: linkColor))
                }
                previousDepth = line.depth
            }
            return result
        }
        return text.linkify(linkColor: linkColor)
    }
    override var attributedText: AttributedString {
        get {
            // Keep outgoing links in the same color as outgoing text (the text colour of our bubbles) for readability
            let linkColor: Color = self.user.isCurrentUser ? IsaCloudBubbleColors.mineText : .accentColor

            // isaCloud: the first line of a forwarded text says so, in bold (white in our own bubbles); the rest is the text as always
            if innerMessage.messageType == kMessageTypeText || innerMessage.messageType == kMessageTypeUrl, let forwarded = MessageForward.split(text) {
                return forwardLabelText(forwarded.label) + AttributedString("\n") + Self.attributed(body: forwarded.rest, linkColor: linkColor, isText: innerMessage.messageType == kMessageTypeText)
            }
            //isaCloud: the label sent alone, before a forwarded file (no text under it): drawn the same way
            if innerMessage.messageType == kMessageTypeText, let label = MessageForward.labelAlone(text) {
                return forwardLabelText(label)
            }
            if innerMessage.messageType == kMessageTypeText {
                return Self.attributed(body: text, linkColor: linkColor, isText: true)
            }

            if innerMessage.messageType == kMessageTypeGeo && !chatViewDefaultsDB.showGeoLocation {
                // Link to OpenStreetMap as a fallback for geo messages when inline maps are disabled
                if let location = StaticLocation(geoURIString: innerMessage.obj.messageText),
                    let url = URL(string: "https://www.openstreetmap.org/?mlat=\(location.latitude)&mlon=\(location.longitude)&zoom=15") {
                    var attributed = AttributedString(text)
                    attributed.link = url
                    attributed.underlineStyle = .single
                    attributed.foregroundColor = linkColor
                    return attributed
                }
            }
            return text.linkify(linkColor: linkColor)
        }
        set {}
    }
    override var encrypted: Bool {
        get {
            return innerMessage.encrypted
        }
        set {}
    }
    override var status: Status? {
        get {
            //isaCloud: an attachment on its way shows the spinner, or the "!" when it failed (its error is in the menu)
            if let upload = pendingUpload {
                if upload.failure != nil {
                    return .error(DraftMessage(id: id, text: text, medias: [], files: [], recording: recording, replyMessage: replyMessage, createdAt: createdAt))
                }
                return .sending
            }
            // Incoming messages shouldn't have a status
            if innerMessage.inbound {
                return nil
            }
            //isaCloud: a retracted message is gone; it must not show the sending indicator (the one the Manuela chat showed forever
            //was retracted before it was ever sent, so it kept sent=0 and looked like it was still on its way)
            if innerMessage.retracted {
                return nil
            }
            let errorType = innerMessage.errorType as String?
            let isError = errorType != nil && !errorType!.isEmpty
            switch(innerMessage) {
                case let message where isError && !message.hasBeenReceived:
                    return .error(DraftMessage(id: id, text: text, medias: [], files: [], recording: recording, replyMessage: replyMessage, createdAt: createdAt))
                case let message where message.hasBeenDisplayed:
                    return .readBy([])
                case let message where message.hasBeenReceived:
                    return .received
                case let message where message.hasBeenSent:
                    return .sent
                default:
                    return .sending
            }
        }
        set {}
    }
    override var createdAt: Date {
        get {
            return innerMessage.timestamp
        }
        set {}
    }
    override var reactions: [Reaction] {
        get {
            //TODO: create new wrapper class ChatViewReaction just like we've already done for User and Contact
            var retval: [Reaction] = []
            let reactions: [MLReactionsEntry] = (innerMessage.reactions as [MLReactionsEntry]).sorted(by: { $0.user < $1.user })
            //isaCloud: the options of a poll are its votes, drawn in the poll card: their emojis are no chips here (👍 and the others stay)
            let pollJSON: String? = innerMessage.poll
            let closingJSON: String? = innerMessage.pollClosed
            let optionEmojis = PollCardRules.optionEmojis(pollJSON: pollJSON, closingJSON: closingJSON)
            for reactionsInfo in reactions {
                for reaction in reactionsInfo.reactions {
                    if PollCardRules.isOptionEmoji(reaction as! String, of: optionEmojis) {
                        continue
                    }
                    //isaCloud: a stable id (the default is a new UUID on every call, which made the same reactions compare as different
                    //on every render, so ExyteChat redid the whole list update several times per second in busy channels)
                    retval.append(Reaction(
                        id: "\(reactionsInfo.contact.id)|\(reaction as! String)",
                        user: ChatViewUser(reactionsInfo.contact as! NSObject&MLContactProtocol),
                        createdAt: reactionsInfo.timestamp,
                        type: .emoji(reaction as! String),
                        status: .sent
                    ))
                }
            }
            return retval
        }
        set {}
    }
    override var files: [File] {
        get {
            //isaCloud: a document on its way is shown from its own copy (the pictures, videos and audio are in attachments and recording)
            if let upload = pendingUpload {
                guard upload.kind == .file else {
                    return []
                }
                return [File(id: id, localURL: upload.localURL, name: upload.filename, downloadState: .complete, mimeType: upload.mimeType, size: upload.fileSize)]
            }
            guard innerMessage.messageType == kMessageTypeFiletransfer, let fileInfo = fileInfo else {
                return []
            }

            let downloadState = fileInfo.downloadState as DownloadState.RawValue
            let fileID = innerMessage.obj.messageDBId.stringValue
            let isBeingDownloaded = MLFiletransfer.isFileForHistoryId(inTransfer: innerMessage.messageDBId)
            if downloadState == DownloadState.none.rawValue {
                let file = File(id: fileID, localURL: nil, name: fileInfo.filename, downloadState: .none, isBeingDownloaded: isBeingDownloaded)
                return [file]
            } else if downloadState == DownloadState.headers.rawValue {
                let file = File(id: fileID, localURL: nil, name: fileInfo.filename, downloadState: .headers,  isBeingDownloaded: isBeingDownloaded, mimeType: fileInfo.mimeType, size: (fileInfo.size as NSNumber).intValue)
                return [file]
            } else {
                if fileInfo.isImage || fileInfo.isVideo || fileInfo.isAudio {
                    // In these cases the file is included in the `attachments` or `recording` properties
                    return []
                }
                let file = File(id: fileID, localURL: fileInfo.fileURL, name: fileInfo.filename, downloadState: .complete, mimeType: fileInfo.mimeType, size: (fileInfo.size as NSNumber).intValue)
                return [file]
            }
        }
        set {}
    }

    override var attachments: [Attachment] {
        get {
            //isaCloud: a photo, GIF or video on its way is shown from its own copy, with the spinner (or the "!" when it failed)
            if let upload = pendingUpload {
                let uploadStatus: Attachment.UploadStatus = upload.failure == nil ? .inProgress(nil) : .error
                switch upload.kind {
                case .image, .gif:
                    return [Attachment(id: id, thumbnail: upload.localURL, full: upload.localURL, type: .image, mimeType: upload.mimeType, fullUploadStatus: uploadStatus, size: upload.fileSize)]
                case .video:
                    let thumbnail = upload.videoThumbnailURL ?? URL(string: "about:blank")!
                    return [Attachment(id: id, thumbnail: thumbnail, full: upload.localURL, type: .video, mimeType: upload.mimeType, fullUploadStatus: uploadStatus, size: upload.fileSize)]
                case .audio, .file:
                    return []
                }
            }
            guard innerMessage.messageType == kMessageTypeFiletransfer,
                let fileInfo = fileInfo,
                (fileInfo.downloadState as DownloadState.RawValue) == DownloadState.complete.rawValue,
                fileInfo.isImage || fileInfo.isVideo else {
                // images and videos with .none and .headers download state are included in the `files` property
                return []
            }

            let attachmentID = innerMessage.obj.messageDBId.stringValue
            if fileInfo.isImage {
                //isaCloud: the size is shown over the photo (see AttachmentCell in the ExyteChat fork)
                let attachment = Attachment(id: attachmentID, url: fileInfo.fileURL, type: .image, mimeType: fileInfo.mimeType, size: (fileInfo.size as NSNumber?)?.intValue)
                return [attachment]
            } else {
                let thumbnail = fileInfo.thumbnailURL as URL? ?? URL(string: "about:blank")!
                //isaCloud: the size is shown over the video (see AttachmentCell in the ExyteChat fork)
                let attachment = Attachment(id: attachmentID, thumbnail: thumbnail, full: fileInfo.fileURL, type: .video, mimeType: fileInfo.mimeType, size: (fileInfo.size as NSNumber?)?.intValue)
                return [attachment]
            }
        }
        set {}
    }
    override var recording: Recording? {
        get {
            //isaCloud: a voice message on its way is played from its own copy
            if let upload = pendingUpload {
                guard upload.kind == .audio else {
                    return nil
                }
                return Recording(duration: upload.audioDuration, url: upload.localURL, mimeType: upload.mimeType, size: upload.fileSize)
            }
            guard innerMessage.messageType == kMessageTypeFiletransfer,
                let fileInfo = fileInfo,
                (fileInfo.downloadState as DownloadState.RawValue) == DownloadState.complete.rawValue,
                fileInfo.isAudio else {
                // audio files with .none and .headers download state are included in the `files` property
                return nil
            }

            //isaCloud: the size is shown next to the duration (see RecordWaveformWithButtons in the ExyteChat fork)
            return Recording(duration: fileInfo.mediaDuration, url: fileInfo.fileURL, mimeType: fileInfo.mimeType, size: (fileInfo.size as NSNumber?)?.intValue)
        }
        set {}
    }
    override var staticLocation: StaticLocation? {
        get {
            guard innerMessage.messageType == kMessageTypeGeo, chatViewDefaultsDB.showGeoLocation else {
                return nil
            }
            return StaticLocation(geoURIString: innerMessage.obj.messageText)
        }
        set {}
    }

    init(_ message: MLMessage) {
//         DDLogVerbode("Creating new ChatViewMessage for MLMessage: \(String(describing:message)): \(Thread.callStackSymbols)")
        self.innerMessage = ObservableKVOWrapper(message)
        if innerMessage.obj.messageType == kMessageTypeFiletransfer {
            self.fileInfo = ObservableKVOWrapper(innerMessage.obj.fileInfo)
        } else {
            self.fileInfo = nil
        }
        let user = ChatViewUser(message.contact as! NSObject&MLContactProtocol)
        // We don't need to properly initialize the properties that we overrode with computed properties
        super.init(id: message.id, user: user, createdAt: Date(), text: "")

        observeInnerMessage()
        //isaCloud: the transcription under the player (see TranscriptionUI.bubbleTranscription)
        audioTranscription = TranscriptionUI.bubbleTranscription(for: self)
        //isaCloud: the thumbnail and the author of the message this one quotes (see loadQuoteOriginal)
        loadQuoteOriginal(of: message)

        // Forward fileInfo changes as ChatViewMessage changes
        fileInfo?.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &subscriptions)
    }
    /// Forwards innerMessage changes as ChatViewMessage changes
    private func observeInnerMessage() {
        innerSubscription = innerMessage.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
    }
    /// isaCloud: the message shown while it was on its way takes the saved message (see ChatView.finishSending): the same object goes on
    /// in the list, and it now follows the saved message (status, reactions, etc.)
    func adopt(_ saved: MLMessage) {
        innerMessage = ObservableKVOWrapper(saved)
        isPending = false
        //isaCloud: an attachment that was saved takes its file info, as a message loaded from the database does (see init)
        pendingUpload = nil
        if saved.messageType == kMessageTypeFiletransfer {
            fileInfo = ObservableKVOWrapper(saved.fileInfo)
            fileInfo?.objectWillChange
                .sink { [weak self] _ in
                    self?.objectWillChange.send()
                }
                .store(in: &subscriptions)
        }
        //isaCloud: the pending message was built before the id of the quoted media was saved: its thumbnail and author are looked up again now
        loadQuoteOriginal(of: saved)
        observeInnerMessage()
        audioTranscription = TranscriptionUI.bubbleTranscription(for: self)
        objectWillChange.send()
    }

    /// isaCloud: the thumbnail (see QuotedMediaPreview) and the author (see QuoteAuthor) of the message this one quotes, from one lookup
    /// of the original (see QuotedOriginal). Both stay nil when there is no original.
    private func loadQuoteOriginal(of message: MLMessage) {
        let original = QuotedOriginal.message(for: message)
        quotePreview = original.flatMap { QuotedMediaPreview.image(for: $0) }
        quoteAuthor = original.flatMap { QuoteAuthor.name(for: $0) }
    }

    /// isaCloud: the text message that was just sent, before it is saved (see ChatView.sendTextAtOnce): not in the database yet, no
    /// history id, not sent yet, so it shows the sending state
    static func pending(text: String, to contact: MLContact, ownJid: String) -> ChatViewMessage {
        let message = MLMessage()
        message.accountID = contact.accountID
        message.buddyName = contact.contactJid
        message.inbound = false
        message.actualFrom = contact.isMuc ? contact.accountNickInGroup : ownJid
        if contact.isMuc {
            message.occupantId = DataLayer.sharedInstance().getOwnOccupantId(forMuc: contact.contactJid, onAccountID: contact.accountID) ?? UUID().uuidString
        }
        message.messageText = text
        message.messageType = kMessageTypeText
        message.timestamp = Date()
        message.encrypted = contact.isEncrypted
        message.reactions = []      //the list reads them on every comparison of messages
        let pending = ChatViewMessage(message)
        //the id of a message is made of the account and the history id, and this one has none yet: two messages on their way would
        //share an id, and ExyteChat aborts on that
        pending.id = "pending|\(UUID().uuidString)"
        pending.isPending = true
        return pending
    }
    /// isaCloud: the attachment on its way (see PendingUpload and PendingUploadQueue): not in the database yet, shown with its own copy and the spinner.
    /// Its id is made of the upload, and adopt(_:) gives it the saved message when the upload is sent.
    static func pendingUpload(_ upload: PendingUpload, to contact: MLContact, ownJid: String) -> ChatViewMessage {
        let message = MLMessage()
        message.accountID = contact.accountID
        message.buddyName = contact.contactJid
        message.inbound = false
        message.actualFrom = contact.isMuc ? contact.accountNickInGroup : ownJid
        if contact.isMuc {
            message.occupantId = DataLayer.sharedInstance().getOwnOccupantId(forMuc: contact.contactJid, onAccountID: contact.accountID) ?? UUID().uuidString
        }
        message.messageText = ""
        message.messageType = kMessageTypeText
        message.isSticker = upload.isSticker
        message.encrypted = contact.isEncrypted && !upload.plain
        message.timestamp = Date()
        message.reactions = []      //the list reads them on every comparison of messages
        let bubble = ChatViewMessage(message)
        bubble.id = "pending|\(upload.id.uuidString)"
        bubble.isPending = true
        bubble.pendingUpload = upload
        upload.owner = bubble
        return bubble
    }
    /// isaCloud: true only while the message is on its way (adopt(_:) clears it); the id keeps its "pending|" prefix for the rest of the session, so it
    /// cannot be used to tell
    var isPending = false
    /// isaCloud: the history id of a saved message; nil for a message on its way, which is not in the database yet
    var historyId: NSNumber? {
        return isPending ? nil : innerMessage.obj.messageDBId
    }
    public var description: String {
        return "ChatViewMessage<\(String(describing:self.innerMessage))>"
    }
}

/// isaCloud: an attachment (photo, GIF, sticker, video, voice message or file) that is on its way. The file is a copy of the picked one, in a folder
/// of its own, so it stays while the upload runs (the picked file may go away after the send). The chat shows it at once (see
/// ChatViewMessage.pendingUpload) and PendingUploadQueue prepares, uploads and sends it. Memory only: closing the app loses it.
final class PendingUpload {
    enum Kind: Equatable {
        case image, gif, video, audio, file
    }

    enum State: Equatable {
        case preparing
        case uploading
        case waitingForConnection
        case failed(reason: String, canResend: Bool)
    }

    let id: UUID
    let accountID: NSNumber
    let contact: MLContact
    let contactJid: String
    /// sent without encryption this time only (see askToSendWithoutEncryption)
    let plain: Bool
    let isSticker: Bool
    /// a gallery or camera video, converted to 480p before the upload
    let convertsVideo: Bool
    let kind: Kind
    /// the copy of the picked file, in folderURL
    let localURL: URL
    let folderURL: URL
    let filename: String
    let mimeType: String
    let fileSize: Int
    /// the file that goes up: the compressed or converted copy in folderURL, or localURL when nothing was reduced
    var preparedURL: URL?
    var videoThumbnailURL: URL?
    var audioDuration: Double = 0
    var attempts = 0
    var firstAttemptAt: Date?
    var cancelled = false
    /// the bubble that shows this upload (weak: the bubble holds the upload)
    weak var owner: ChatViewMessage?

    var state: State = .preparing {
        didSet {
            owner?.objectWillChange.send()
        }
    }

    /// the reason and whether "Resend" is offered, when the upload failed; nil while it is on its way
    var failure: (reason: String, canResend: Bool)? {
        if case .failed(let reason, let canResend) = state {
            return (reason, canResend)
        }
        return nil
    }

    private init(id: UUID, accountID: NSNumber, contact: MLContact, plain: Bool, isSticker: Bool, convertsVideo: Bool, kind: Kind, localURL: URL, folderURL: URL, filename: String, mimeType: String, fileSize: Int) {
        self.id = id
        self.accountID = accountID
        self.contact = contact
        self.contactJid = contact.contactJid
        self.plain = plain
        self.isSticker = isSticker
        self.convertsVideo = convertsVideo
        self.kind = kind
        self.localURL = localURL
        self.folderURL = folderURL
        self.filename = filename
        self.mimeType = mimeType
        self.fileSize = fileSize
    }

    /// Copies the picked file into a folder of its own (the caller has the security scope of the file open). Nil when the copy fails.
    static func make(copying source: URL, contact: MLContact, isSticker: Bool, convertsVideo: Bool, plain: Bool) -> PendingUpload? {
        let id = UUID()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("isaCloud-pending-uploads", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)
        let copy = folder.appendingPathComponent(source.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: copy)
        } catch {
            DDLogError("Pending upload: could not copy the file: \(error.localizedDescription)")
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
        let type = UTType(filenameExtension: copy.pathExtension)
        let size = ((try? FileManager.default.attributesOfItem(atPath: copy.path))?[.size] as? NSNumber)?.intValue ?? 0
        return PendingUpload(id: id, accountID: contact.accountID, contact: contact, plain: plain, isSticker: isSticker, convertsVideo: convertsVideo, kind: kind(of: type, convertsVideo: convertsVideo), localURL: copy, folderURL: folder, filename: copy.lastPathComponent, mimeType: type?.preferredMIMEType ?? "application/octet-stream", fileSize: size)
    }

    private static func kind(of type: UTType?, convertsVideo: Bool) -> Kind {
        if convertsVideo {
            return .video
        }
        guard let type else {
            return .file
        }
        if type.conforms(to: .gif) {
            return .gif
        }
        if type.conforms(to: .image) {
            return .image
        }
        if type.conforms(to: .movie) {
            return .video
        }
        if type.conforms(to: .audio) {
            return .audio
        }
        return .file
    }

    /// Removes the folder of the copies (the file is not sent or was sent)
    func cleanup() {
        try? FileManager.default.removeItem(at: folderURL)
    }
}

/// isaCloud: the attachments on their way (see PendingUpload), one chat after the other and in the order they were sent. Each one is
/// prepared (compressed as before), checked against the server limit, waits for the account to be ready, is uploaded and then sent as the file
/// message. A connection problem is tried again by itself (the waits below, up to 30 minutes); a refusal of the server is not, and the bubble
/// keeps "!" with "Resend" (not for a file that is too large) and "Delete". Memory only: an upload is lost when the app is closed.
@MainActor
final class PendingUploadQueue {
    static let shared = PendingUploadQueue()
    /// posted when an attachment was uploaded and saved: userInfo "bubble" (ChatViewMessage) and "message" (MLMessage). See ChatView.
    static let finishedNotification = Notification.Name("isaCloudPendingUploadFinished")
    /// how long an attachment keeps trying on a connection problem, counted from its first attempt
    private static let retryLimit: TimeInterval = 30 * 60
    /// the waits between the attempts, in seconds; then 30 seconds each time
    private static let retryDelays: [UInt64] = [2, 5, 10, 20, 30]

    /// the attachments not finished (the failed ones too: they wait for "Resend" or "Delete"), in the order they were made
    private var uploads: [ChatViewMessage] = []
    /// per chat: the attachments waiting their turn; the first is the one on its way. No entry while nothing runs for that chat.
    private var turns: [String: [ChatViewMessage]] = [:]

    private init() {
    }

    /// The attachments of a chat that are not finished, to show them again when the chat opens
    func pending(forAccountID accountID: NSNumber, jid: String) -> [ChatViewMessage] {
        return uploads.filter { $0.pendingUpload?.accountID == accountID && $0.pendingUpload?.contactJid == jid }
    }

    /// Puts the attachment in the line of its chat and starts the line if nothing runs for the chat
    func start(_ bubble: ChatViewMessage) {
        guard let upload = bubble.pendingUpload, !upload.cancelled else {
            return
        }
        if !uploads.contains(where: { $0 === bubble }) {
            uploads.append(bubble)
        }
        if upload.firstAttemptAt == nil {
            upload.firstAttemptAt = Date()
        }
        let key = Self.key(of: upload)
        if turns[key] != nil {
            if turns[key]?.contains(where: { $0 === bubble }) != true {
                turns[key]?.append(bubble)
            }
            return
        }
        turns[key] = [bubble]
        Task {
            await self.runChat(key)
        }
    }

    /// Sends the attachment again after a failure: the attempts start over (the compressed copy is kept when it is still there)
    func resend(_ bubble: ChatViewMessage) {
        guard let upload = bubble.pendingUpload, !upload.cancelled, upload.failure?.canResend == true else {
            return
        }
        upload.attempts = 0
        upload.firstAttemptAt = Date()
        upload.state = .waitingForConnection
        start(bubble)
    }

    /// Takes the attachment out: nothing is sent for it, and its copies are removed (an upload on its way sends nothing when it ends)
    func remove(_ bubble: ChatViewMessage) {
        guard let upload = bubble.pendingUpload else {
            return
        }
        upload.cancelled = true
        uploads.removeAll(where: { $0 === bubble })
        turns[Self.key(of: upload)]?.removeAll(where: { $0 === bubble })
        upload.cleanup()
    }

    private static func key(of upload: PendingUpload) -> String {
        return "\(upload.accountID)|\(upload.contactJid)"
    }

    /// Runs the line of one chat, one attachment after the other, inside a background task (it goes on for a few seconds when the app is left)
    private func runChat(_ key: String) async {
        let backgroundTask = PendingUploadBackgroundTask()
        backgroundTask.identifier = UIApplication.shared.beginBackgroundTask(withName: "isaCloud.pending-upload") {
            backgroundTask.end()
        }
        while let next = turns[key]?.first {
            await run(next)
            turns[key]?.removeAll(where: { $0 === next })
        }
        turns[key] = nil
        backgroundTask.end()
    }

    /// One attachment: prepare, check the limit, wait for the account, upload, send. Ends with the send or with a failure (which stays in uploads).
    private func run(_ bubble: ChatViewMessage) async {
        guard let upload = bubble.pendingUpload, !upload.cancelled else {
            return
        }
        let preparedIsThere = upload.preparedURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        if !preparedIsThere {
            upload.state = .preparing
            await prepare(upload)
            if upload.cancelled {
                return
            }
        }
        //the file that goes up is checked against the server limit first, so nobody waits for an upload the server will refuse
        let uploadLimit = MLXMPPManager.sharedInstance().getEnabledAccount(forID: upload.accountID)?.connectionProperties.uploadSize ?? 0
        if uploadLimit > 0, let prepared = upload.preparedURL,
           let bytes = (try? FileManager.default.attributesOfItem(atPath: prepared.path)[.size] as? NSNumber)?.int64Value,
           bytes > Int64(uploadLimit) {
            DDLogInfo("Pending upload: not uploaded, \(bytes) bytes, server upload limit \(uploadLimit) bytes")
            fail(bubble, reason: Self.tooLargeNotice(isVideo: upload.kind == .video, limit: uploadLimit), canResend: false)
            return
        }
        while true {
            guard let account = await readyAccount(for: bubble), let prepared = upload.preparedURL else {
                return
            }
            upload.state = .uploading
            upload.attempts += 1
            //plain = sent without encryption this time only (see askToSendWithoutEncryption); the chat keeps its setting
            let encrypted = upload.contact.isEncrypted && !upload.plain
            DDLogInfo("Pending upload: attempt \(upload.attempts)")
            do {
                let (url, mimeType, size) = try await MLFiletransfer.uploadFile(prepared, onAccount: account, withEncryption: encrypted)
                guard !upload.cancelled else {
                    return
                }
                guard let sent = MLXMPPManager.sharedInstance().sendMessageAndAddToHistory(message: url, havingType: kMessageTypeFiletransfer, toContact: upload.contact, isEncrypted: encrypted, uploadInfo: ["mimeType": mimeType, "size": size, "isSticker": upload.isSticker]) else {
                    DDLogError("Pending upload: the file is uploaded but the message could not be saved")
                    fail(bubble, reason: Self.connectionText, canResend: true)
                    return
                }
                uploads.removeAll(where: { $0 === bubble })
                NotificationCenter.default.post(name: Self.finishedNotification, object: nil, userInfo: ["bubble": bubble, "message": sent as Any])
                upload.cleanup()
                return
            } catch {
                if !Self.isTransient(error) {
                    let reason = Self.isTooLarge(error) ? Self.tooLargeNotice(isVideo: upload.kind == .video, limit: account.connectionProperties.uploadSize) : Self.refusalText(error)
                    fail(bubble, reason: reason, canResend: !Self.isTooLarge(error))
                    return
                }
                let elapsed = Date().timeIntervalSince(upload.firstAttemptAt ?? Date())
                if elapsed > Self.retryLimit {
                    fail(bubble, reason: Self.connectionText, canResend: true)
                    return
                }
                let index = upload.attempts - 1
                let seconds: UInt64 = index < Self.retryDelays.count ? Self.retryDelays[index] : 30
                DDLogInfo("Pending upload: attempt \(upload.attempts) failed (\(error.localizedDescription)), trying again in \(seconds) s")
                upload.state = .waitingForConnection
                guard await sleep(seconds, upload) else {
                    return
                }
            }
        }
    }

    /// Waits until the account of the chat is ready to upload (bound and with an upload server). Nil when the attachment stops here: the
    /// account is gone (a failure, no resend), the time is over (a failure with resend), or the attachment was removed.
    private func readyAccount(for bubble: ChatViewMessage) async -> xmpp? {
        guard let upload = bubble.pendingUpload else {
            return nil
        }
        while !upload.cancelled {
            guard let account = MLXMPPManager.sharedInstance().getEnabledAccount(forID: upload.accountID) else {
                fail(bubble, reason: NSLocalizedString("The account of this chat is not available.", comment: "notice of a file on its way when the account of its chat is not available (removed or disabled)"), canResend: false)
                return nil
            }
            if account.accountState.rawValue >= xmppState.stateBound.rawValue && account.connectionProperties.uploadServer != nil {
                return account
            }
            if Date().timeIntervalSince(upload.firstAttemptAt ?? Date()) > Self.retryLimit {
                fail(bubble, reason: Self.connectionText, canResend: true)
                return nil
            }
            upload.state = .waitingForConnection
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        return nil
    }

    /// Waits the seconds, a second at a time; false when the attachment was removed meanwhile
    private func sleep(_ seconds: UInt64, _ upload: PendingUpload) async -> Bool {
        for _ in 0..<seconds {
            if upload.cancelled {
                return false
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        return !upload.cancelled
    }

    /// The compression of the photo or video, as the upload did before (a video is converted to 480p, a photo may be resized); the copy that
    /// goes up is moved to the folder of the attachment, and the folder of the compressor is removed
    private func prepare(_ upload: PendingUpload) async {
        //the bubble shows the picture of the video and the length of the audio from the original copy, before the (possibly long) conversion
        if upload.kind == .video && upload.videoThumbnailURL == nil {
            upload.videoThumbnailURL = await Self.thumbnail(of: upload.localURL, folder: upload.folderURL)
        }
        if upload.kind == .audio && upload.audioDuration == 0 {
            upload.audioDuration = (try? await AVURLAsset(url: upload.localURL).load(.duration))?.seconds ?? 0
        }
        upload.owner?.objectWillChange.send()
        var fileToSend = upload.localURL
        if upload.convertsVideo {
            let (convertedUrl, _) = await MLFiletransfer.compressVideoFileIfNeeded(upload.localURL)
            fileToSend = convertedUrl ?? upload.localURL
        } else if !upload.isSticker && MLFiletransfer.imageFileNeedsCompression(upload.localURL) {
            fileToSend = await MLFiletransfer.compressImageFileIfNeeded(upload.localURL)
        } else if !upload.isSticker {
            MLFiletransfer.logFileNotReduced(upload.localURL)
        }
        if fileToSend == upload.localURL {
            upload.preparedURL = upload.localURL
        } else {
            let target = upload.folderURL.appendingPathComponent("prepared-" + fileToSend.lastPathComponent)
            do {
                try FileManager.default.moveItem(at: fileToSend, to: target)
                upload.preparedURL = target
                let compressorFolder = fileToSend.deletingLastPathComponent()
                if compressorFolder != upload.folderURL {
                    try? FileManager.default.removeItem(at: compressorFolder)
                }
            } catch {
                DDLogError("Pending upload: could not move the prepared file: \(error.localizedDescription)")
                upload.preparedURL = fileToSend
            }
        }
    }

    /// A still picture of the video (its first frame, turned as the video is), a JPEG in the folder of the attachment; nil on failure
    private static func thumbnail(of video: URL, folder: URL) async -> URL? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        do {
            let (cgImage, _) = try await generator.image(at: .zero)
            guard let data = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.8) else {
                return nil
            }
            let target = folder.appendingPathComponent("thumbnail.jpg")
            try data.write(to: target)
            return target
        } catch {
            DDLogError("Pending upload: no thumbnail for the video: \(error.localizedDescription)")
            return nil
        }
    }

    /// Stops the attachment with a failure. The copies stay while the bubble is there (it is drawn from them); "Delete" removes them.
    private func fail(_ bubble: ChatViewMessage, reason: String, canResend: Bool) {
        guard let upload = bubble.pendingUpload else {
            return
        }
        DDLogError("Pending upload failed (resend \(canResend)): \(reason)")
        upload.state = .failed(reason: reason, canResend: canResend)
    }

    /// Whether a failed upload is worth another try by itself: a connection problem (no network, the account reconnecting, a timeout, a server
    /// that is busy or not there now). A refusal of the server (too large, forbidden, not found) is not: trying again does not help.
    static func isTransient(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            return true
        }
        if nsError.domain == "HTTP" {
            return nsError.code >= 500 || nsError.code == 408 || nsError.code == 429
        }
        if nsError.domain == "MonalError" && nsError.code == 0 {
            return (nsError.userInfo["isaCloudTransient"] as? Bool) == true
        }
        return false
    }

    /// The server refused the file for its size (xmpp.m code 1, or HTTP 413)
    private static func isTooLarge(_ error: Error) -> Bool {
        let nsError = error as NSError
        return (nsError.domain == "MonalError" && nsError.code == 1) || (nsError.domain == "HTTP" && nsError.code == 413)
    }

    private static var connectionText: String {
        return NSLocalizedString("The file could not be sent because the connection failed. Tap Resend to try again.", comment: "reason of a file on its way that failed because of the connection (the message menu shows it, with Resend)")
    }

    private static func refusalText(_ error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == "MonalError" || nsError.domain == "HTTP" {
            return String(format: NSLocalizedString("The server refused the file: %@", comment: "reason of a file on its way that the server refused; %@ is the reason the server gave"), nsError.localizedDescription)
        }
        return nsError.localizedDescription
    }

    /// The text of a file that is larger than the server limit (the same texts as before the attachments went to the chat bubble)
    private static func tooLargeNotice(isVideo: Bool, limit: Int) -> String {
        if limit > 0 {
            let limitText = MLFiletransfer.serverLimitText(forBytes: limit)
            return isVideo
                ? String(format: NSLocalizedString("This video is larger than the server limit (%@).", comment: "notice above the input when the server refuses a video for its size; %@ is the limit; trying again does not help"), limitText)
                : String(format: NSLocalizedString("This file is larger than the server limit (%@).", comment: "notice above the input when the server refuses a file for its size; %@ is the limit; trying again does not help"), limitText)
        }
        return isVideo
            ? NSLocalizedString("This video is larger than the server limit.", comment: "notice above the input when the server refuses a video for its size and the limit is not known; trying again does not help")
            : NSLocalizedString("This file is larger than the server limit.", comment: "notice above the input when the server refuses a file for its size and the limit is not known; trying again does not help")
    }
}

/// isaCloud: the UIKit background task of the attachments on their way; ended once (by the queue, or by the expiration handler)
private final class PendingUploadBackgroundTask {
    var identifier: UIBackgroundTaskIdentifier = .invalid

    func end() {
        guard identifier != .invalid else {
            return
        }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}

class ChatViewUser: ExyteChat.User {
    let innerContact: ObservableKVOWrapper<NSObject&MLContactProtocol>
    private var subscriptions: Set<AnyCancellable> = Set()
    override var name: String {
        get {
            let nick = innerContact.contactDisplayName ?? ""
            // isaCloud: participants of a channel or group show their verified emoji next to the nick
            guard let channel = innerContact.obj as? MLChannelContact else {
                return nick
            }
            return ChatNameWithHats.displayName(nick: nick, hats: MucHatStore.hats(room: channel.mucContact.contactJid, nick: channel.nick, accountID: channel.mucContact.accountID))
        }
        set {}
    }
    override var avatarImage: UIImage? {
        get {
            return innerContact.avatar as UIImage?
        }
        set {}
    }
    init(_ contact: NSObject&MLContactProtocol) {
//         DDLogVerbose("Creating new ChatViewUser for MLContactProtocol: \(String(describing:contact)): \(Thread.callStackSymbols)")
        self.innerContact = ObservableKVOWrapper(contact)
        // We don't need to initialize the properties that we overrode with computed properties
        super.init(id: contact.id, name: "", isCurrentUser: contact.isSelf)

        // Forward innerContact changes as ChatViewUser changes
        innerContact.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &subscriptions)

        // isaCloud: the hats of this participant change with its presences, so its name is read again then
        if let channel = contact as? MLChannelContact {
            let room = channel.mucContact.contactJid
            NotificationCenter.default.publisher(for: NSNotification.Name(kMonalMucHatsUpdated))
                .receive(on: DispatchQueue.main)
                .sink { [weak self] notification in
                    if (notification.userInfo?["room"] as? String) == room {
                        self?.objectWillChange.send()
                    }
                }
                .store(in: &subscriptions)
        }
    }
    //our parent class forces us to implement this, but it should never be called!
    required init(from decoder: Decoder) throws {
        unreachable("ChatViewUser should never be deserialized!")
    }
    public var description: String {
        return "ChatViewUser<\(String(describing:self.innerContact))>"
    }
}


/// isaCloud: the typing bubble of a 1:1 chat: three dots that rise and fade in turn inside a capsule, drawn over the list above the input bar.
/// With Reduce Motion on, the dots stay still at the same opacity.
private struct TypingBubble: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric private var dotSize: CGFloat = 6

    var body: some View {
        Group {
            if reduceMotion {
                dotRow(time: nil)
            } else {
                TimelineView(.animation) { context in
                    dotRow(time: context.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .padding(.horizontal, dotSize * 1.6)
        .padding(.vertical, dotSize * 1.3)
        .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
        .overlay(Capsule().strokeBorder(Color(uiColor: .separator), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Typing..."))
    }

    private func dotRow(time: Double?) -> some View {
        HStack(spacing: dotSize * 0.6) {
            ForEach(0..<3, id: \.self) { i in
                dot(i, time: time)
            }
        }
    }

    /// time nil: Reduce Motion, the dot is still
    private func dot(_ i: Int, time: Double?) -> some View {
        let wave: Double
        if let t = time {
            // each dot is a little behind the one before it
            wave = (sin(t * 2.4 - Double(i) * 0.5) + 1) / 2
        } else {
            wave = 0
        }
        return Circle()
            .fill(Color(uiColor: .secondaryLabel))
            .frame(width: dotSize, height: dotSize)
            .opacity(time == nil ? 0.6 : 0.35 + 0.65 * wave)
            .offset(y: -dotSize * 0.35 * wave)
    }
}

//isaCloud: what a tap on a quote can say instead of jumping (see ChatView.showQuoteNotice()). A quote without a link explains itself in a balloon over it (onQuoteTap's unlinkedHint)
enum QuoteNotice {
    case unavailable    //linked, but the original is not in the database, was retracted or is too far back
}

//isaCloud: the notice of a tap on a quote whose message cannot be shown (same capsule as JumpHint, text only); it does not take taps
private struct QuoteNoticeHint: View {
    let notice: QuoteNotice

    var body: some View {
        Text("Original message unavailable")
            .font(.footnote)
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(uiColor: .systemBackground), in: Capsule())
            .overlay(Capsule().strokeBorder(Color(uiColor: .separator), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            .padding(.horizontal, 24)
            .allowsHitTesting(false)
    }
}

/// isaCloud: a capsule floating over the top of the chat while a jump to a message settles. Same look as the "Sending..." hint of the input bar
/// (see SendingHint in ChatInputBar.swift), with its own copy so that the input bar stays as it is.
private struct JumpHint: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("Loading…")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(uiColor: .systemBackground), in: Capsule())
        .overlay(Capsule().strokeBorder(Color(uiColor: .separator), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        .allowsHitTesting(false)
    }
}

//isaCloud: the solid eye inside the circle of the "last seen" icon: an almond with a small hole for the pupil (even-odd fill), drawn in the box of the circle
private struct SolidEyeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let halfWidth = w * 0.31
        let curve = w * 0.34
        var path = Path()
        path.move(to: CGPoint(x: center.x - halfWidth, y: center.y))
        path.addQuadCurve(to: CGPoint(x: center.x + halfWidth, y: center.y), control: CGPoint(x: center.x, y: center.y - curve))
        path.addQuadCurve(to: CGPoint(x: center.x - halfWidth, y: center.y), control: CGPoint(x: center.x, y: center.y + curve))
        path.closeSubpath()
        let pupil = w * 0.085
        path.addEllipse(in: CGRect(x: center.x - pupil, y: center.y - pupil, width: pupil * 2, height: pupil * 2))
        return path
    }
}

/// isaCloud: where the "Read up to here" line goes (see ChatView.readMarker)
final class ReadMarker {
    var historyId: NSNumber?
}

/// isaCloud: which message glows after a jump (see ChatView.flashMessage()); observed by the band of every row
final class JumpHighlight: ObservableObject {
    @Published var historyId: NSNumber?
    var generation = 0
}

/// isaCloud: a pink band across the row of the message a jump went to: it comes in quickly and fades out slowly (no animation with Reduce Motion)
struct JumpHighlightBand: View {
    @ObservedObject var highlight: JumpHighlight
    let historyId: NSNumber?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isOn = historyId != nil && highlight.historyId == historyId
        Color("isaCloudPink")
            .opacity(isOn ? 0.25 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .animation(reduceMotion ? nil : .easeInOut(duration: isOn ? 0.15 : 0.8), value: isOn)
            .accessibilityHidden(true)
    }
}

/// isaCloud: the latest scroll offset of the chat list, kept by reference so that scrolling does not redraw the chat (see ChatView.listOffset).
/// The list is upside down: 0 or less means the newest message is in view
final class ListOffset {
    var value: CGFloat = 0
}

/// isaCloud: "Your group history starts from now on": where the readable history of a group begins (old messages that could not be decrypted are hidden)
struct HistoryStartLine: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            Rectangle().fill(Color(uiColor: .systemGray3)).frame(minWidth: 12, maxHeight: 1)
            Text(text)
                .font(.footnote)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            Rectangle().fill(Color(uiColor: .systemGray3)).frame(minWidth: 12, maxHeight: 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// isaCloud: a light gray line with "Read up to here", drawn above the first unread message a group or channel opened at
struct ReadMarkerLine: View {
    var body: some View {
        HStack(spacing: 8) {
            Rectangle().fill(Color(uiColor: .systemGray4)).frame(height: 1)
            Text(NSLocalizedString("Read up to here", comment: "isaCloud: line above the first unread message of a group or channel"))
                .font(.caption)
                .foregroundStyle(Color(uiColor: .systemGray))
                .lineLimit(1)
                .fixedSize()
            Rectangle().fill(Color(uiColor: .systemGray4)).frame(height: 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// isaCloud: turns the error a message bounced with into a sentence people understand (the isaCloud Android shows the server text).
/// MLMessageProcessor stores errorType as "type - condition" (e.g. "cancel - not-acceptable") and errorReason as the <text> of the server,
/// or "No further error description"; the download errors of MLFiletransfer store a label and a localized text instead
enum MessageSendError {
    static func condition(of errorType: String?) -> String? {
        guard let errorType, let range = errorType.range(of: " - ") else {
            return nil
        }
        let condition = errorType[range.upperBound...].trimmingCharacters(in: .whitespaces)
        return condition.isEmpty ? nil : condition
    }

    static func serverText(of errorReason: String?) -> String? {
        guard let text = errorReason?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        if text == "No further error description" || text == NSLocalizedString("No further error description", comment: "") {
            return nil
        }
        return text
    }

    static func describe(errorType: String?, errorReason: String?, isGroup: Bool) -> String {
        let condition = condition(of: errorType)
        let text = serverText(of: errorReason)
        switch condition {
            case "not-acceptable" where isGroup:
                return NSLocalizedString("You are not in this group at the moment. The app is reconnecting to it: try sending again in a few seconds.", comment: "message error: the room did not count us as an occupant (XMPP not-acceptable)")
            case "forbidden":
                return NSLocalizedString("You are not allowed to send messages here.", comment: "message error: XMPP forbidden")
            case "not-authorized":
                return NSLocalizedString("You are not authorized to send this message.", comment: "message error: XMPP not-authorized")
            case "registration-required":
                return NSLocalizedString("Only members of this group can send messages.", comment: "message error: XMPP registration-required")
            case "service-unavailable", "recipient-unavailable":
                return NSLocalizedString("The recipient is unavailable or does not accept messages.", comment: "message error: XMPP service-unavailable / recipient-unavailable")
            case "item-not-found":
                return NSLocalizedString("This address was not found.", comment: "message error: XMPP item-not-found")
            case "jid-malformed":
                return NSLocalizedString("The address of the recipient is invalid.", comment: "message error: XMPP jid-malformed")
            case "remote-server-not-found":
                return NSLocalizedString("The server of the recipient was not found.", comment: "message error: XMPP remote-server-not-found")
            case "remote-server-timeout":
                return NSLocalizedString("The server of the recipient did not answer. Try again later.", comment: "message error: XMPP remote-server-timeout")
            case "resource-constraint":
                return NSLocalizedString("The server is overloaded. Try again later.", comment: "message error: XMPP resource-constraint")
            default:
                if let text {
                    return text
                }
                if let condition {
                    return String(format: NSLocalizedString("The server refused the message (%@).", comment: "message error: an XMPP condition without text from the server"), condition)
                }
                if let errorType, !errorType.isEmpty {
                    return errorType
                }
                return NSLocalizedString("No further error description", comment: "")
        }
    }
}

//isaCloud: kept out of IsaCloudConference.swift, which the unit test target compiles too: MonalAppDelegate exists only in the app
extension IsaCloudConferenceNote {
    /// isaCloud: opens the notes to self of the account (its own chat), from the notice after a conference link is sent
    static func openNotesToSelf(account: xmpp) {
        let ownJid = account.connectionProperties.identity.jid
        let contact = MLContact.createContact(fromJid: ownJid, andAccountID: account.accountID)
        DispatchQueue.main.async {
            (UIApplication.shared.delegate as? MonalAppDelegate)?.activeChats?.presentChat(with: contact)
        }
    }
}
