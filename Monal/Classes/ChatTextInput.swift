//
//  ChatTextInput.swift
//  Monal
//
//  isaCloud: the text field of the chat input bar, a UITextView. Unlike TextField(axis: .vertical), it grows up to maxLines
//  lines and then scrolls, and it keeps the cursor visible while typing (with a TextField the cursor could be out of view).
//

import SwiftUI
import UIKit

struct ChatTextInput: UIViewRepresentable {
    @Binding var text: String
    /// shown while the input is empty (UITextView has no placeholder of its own)
    var placeholder: String
    /// the height limit, in lines of the body font: above it the text scrolls
    var maxLines: Int = 6
    /// isaCloud: each new value (above 0) puts the focus in the field and brings the keyboard up (e.g. when a reply starts)
    var focusToken: Int = 0

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> ChatPlaceholderTextView {
        let textView = ChatPlaceholderTextView()
        textView.delegate = context.coordinator
        textView.placeholder = placeholder
        textView.text = text
        textView.updatePlaceholder()
        return textView
    }

    func updateUIView(_ uiView: ChatPlaceholderTextView, context: Context) {
        context.coordinator.parent = self
        uiView.placeholder = placeholder
        if focusToken != context.coordinator.lastFocusToken {
            context.coordinator.lastFocusToken = focusToken
            if focusToken > 0 && !uiView.isFirstResponder {
                //not during the SwiftUI update itself: the keyboard changes the layout
                DispatchQueue.main.async {
                    uiView.becomeFirstResponder()
                }
            }
        }
        // only a change that came from outside is written: the text typed by the person is already in the view, and
        // writing it again would move the cursor. An open composition (dictation, accents) is left alone too.
        if uiView.text != text && uiView.markedTextRange == nil {
            context.coordinator.isApplyingExternalText = true
            uiView.text = text
            // an outside change (cleared, sent, edit loaded, mention inserted) leaves the cursor at the end
            uiView.selectedRange = NSRange(location: (text as NSString).length, length: 0)
            context.coordinator.isApplyingExternalText = false
            uiView.updatePlaceholder()
            uiView.requestCaretScroll()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ChatPlaceholderTextView, context: Context) -> CGSize? {
        let lineHeight = ceil(uiView.font?.lineHeight ?? 20)
        let width = proposal.width ?? uiView.bounds.width
        guard width > 0 else {
            return CGSize(width: 0, height: lineHeight)
        }
        // one line at least, and maxLines lines at most; above that the text scrolls inside the view
        let contentHeight = uiView.contentHeight(forWidth: width)
        let height = min(max(contentHeight, lineHeight), lineHeight * CGFloat(maxLines))
        return CGSize(width: width, height: height)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ChatTextInput
        /// true while SwiftUI's text is written into the view, so that the change is not sent back
        var isApplyingExternalText = false
        /// the last focusToken handled (a new one moves the focus to the field)
        var lastFocusToken = 0

        init(parent: ChatTextInput) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !isApplyingExternalText, let view = textView as? ChatPlaceholderTextView else {
                return
            }
            parent.text = textView.text
            view.updatePlaceholder()
            view.requestCaretScroll()
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !isApplyingExternalText, let view = textView as? ChatPlaceholderTextView else {
                return
            }
            view.requestCaretScroll()
        }
    }
}

/// isaCloud: a UITextView with a placeholder: a label drawn over the text while the text is empty. Its accessibility value
/// is the placeholder while the input is empty, and the text otherwise.
final class ChatPlaceholderTextView: UITextView {
    private let placeholderLabel = UILabel()
    /// strong reference to the storage of the TextKit 1 stack (the layout manager keeps its storage weakly)
    private let textStorageRef: NSTextStorage
    /// set when the caret must be brought into view on the next layout pass
    private var needsCaretScroll = false
    private var lastBoundsHeight: CGFloat = 0

    var placeholder: String = "" {
        didSet {
            placeholderLabel.text = placeholder
            updatePlaceholder()
        }
    }

    init() {
        // isaCloud: TextKit 1 on purpose. With TextKit 2 the height of the paragraphs outside the visible area is only
        // estimated, so the contentSize changes with each edit and the offset of the scroll jumps. TextKit 1 lays out the
        // whole text, and the height and the caret can be measured exactly.
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        layoutManager.allowsNonContiguousLayout = false
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        storage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(container)
        textStorageRef = storage
        super.init(frame: .zero, textContainer: container)
        font = UIFont.preferredFont(forTextStyle: .body)
        adjustsFontForContentSizeCategory = true
        textColor = .label
        backgroundColor = .clear
        textContainerInset = .zero
        isScrollEnabled = true
        alwaysBounceVertical = false
        // the default behavior of the system input stays: autocorrection, spelling, smart quotes, keyboard type, Enter as a line break

        placeholderLabel.font = font
        placeholderLabel.adjustsFontForContentSizeCategory = true
        placeholderLabel.textColor = .placeholderText
        placeholderLabel.numberOfLines = 1
        placeholderLabel.isUserInteractionEnabled = false
        placeholderLabel.isAccessibilityElement = false
        addSubview(placeholderLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("ChatPlaceholderTextView is only created in code")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // the same left and right position as the text (the line fragment padding of the text container)
        let x = textContainerInset.left + textContainer.lineFragmentPadding
        let width = max(0, bounds.width - x - textContainerInset.right - textContainer.lineFragmentPadding)
        let height = placeholderLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        placeholderLabel.frame = CGRect(x: x, y: textContainerInset.top, width: width, height: height)

        // the caret is brought into view here, after the size of the view is known, and again when the height changes
        let heightChanged = bounds.height != lastBoundsHeight
        lastBoundsHeight = bounds.height
        guard needsCaretScroll || heightChanged else {
            return
        }
        needsCaretScroll = false
        scrollCaretIntoView()
    }

    /// isaCloud: asks for the caret to be brought into view on the next layout pass (not right away, the height is not final yet)
    func requestCaretScroll() {
        needsCaretScroll = true
        setNeedsLayout()
    }

    private func scrollCaretIntoView() {
        // the whole text is laid out first, so the contentSize below is the final one
        layoutManager.ensureLayout(for: textContainer)
        // a text that fits the view has nothing to scroll
        guard contentSize.height > bounds.height else {
            contentOffset = .zero
            return
        }
        guard let range = selectedTextRange else {
            return
        }
        var caret = caretRect(for: range.end)
        // a little space below the caret, so the line is not cut at the bottom edge
        caret.size.height += textContainerInset.bottom + 2
        scrollRectToVisible(caret, animated: false)
    }

    /// isaCloud: the height the text needs at this width, insets included. It is measured on a copy of the text with its own
    /// TextKit 1 stack, so the view on the screen is not laid out again while SwiftUI works out the size.
    func contentHeight(forWidth width: CGFloat) -> CGFloat {
        let measureStorage = NSTextStorage(attributedString: textStorage)
        let measureLayout = NSLayoutManager()
        measureLayout.allowsNonContiguousLayout = false
        let measureContainer = NSTextContainer(size: CGSize(
            width: max(0, width - textContainerInset.left - textContainerInset.right),
            height: .greatestFiniteMagnitude
        ))
        measureContainer.lineFragmentPadding = textContainer.lineFragmentPadding
        measureStorage.addLayoutManager(measureLayout)
        measureLayout.addTextContainer(measureContainer)
        return withExtendedLifetime(measureStorage) { () -> CGFloat in
            measureLayout.ensureLayout(for: measureContainer)
            // the empty line after a line break at the end of the text counts too (the bottom of the extra line fragment);
            // the larger bottom is taken, so that line is never counted twice
            var height = measureLayout.usedRect(for: measureContainer).maxY
            let extraLine = measureLayout.extraLineFragmentRect
            if !extraLine.isEmpty {
                height = max(height, extraLine.maxY)
            }
            return ceil(height) + textContainerInset.top + textContainerInset.bottom
        }
    }

    /// shows the placeholder only while the text is empty, and keeps the accessibility value in step with it
    func updatePlaceholder() {
        let isEmpty = text.isEmpty
        placeholderLabel.isHidden = !isEmpty
        accessibilityLabel = placeholder
        accessibilityValue = isEmpty ? placeholder : text
    }
}
