import SwiftUI
import AppKit

final class SubmitTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var onMoveDown: (() -> Bool)?
    var onMoveUp: (() -> Bool)?
    var onEscape: (() -> Bool)?

    override func insertNewline(_ sender: Any?) {
        if hasMarkedText() || NSEvent.modifierFlags.contains(.shift) {
            super.insertNewline(sender)
            return
        }
        onSubmit?()
    }

    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) {
        onSubmit?()
    }

    override func moveDown(_ sender: Any?) {
        if !hasMarkedText(), onMoveDown?() == true { return }
        super.moveDown(sender)
    }

    override func moveUp(_ sender: Any?) {
        if !hasMarkedText(), onMoveUp?() == true { return }
        super.moveUp(sender)
    }

    override func cancelOperation(_ sender: Any?) {
        if onEscape?() == true { return }
        super.cancelOperation(sender)
    }
}

struct SourceTextEditor: NSViewRepresentable {
    @Binding var text: String
    var onSubmit: () -> Void
    var onMoveDown: (() -> Bool)? = nil
    var onMoveUp: (() -> Bool)? = nil
    var onEscape: (() -> Bool)? = nil
    var onUserEdit: ((String) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = SubmitTextView()
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.font = NSFont.systemFont(ofSize: 15)
        textView.textColor = NSColor.labelColor
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 4, height: 8)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.onSubmit = onSubmit
        textView.onMoveDown = onMoveDown
        textView.onMoveUp = onMoveUp
        textView.onEscape = onEscape
        textView.string = text
        textView.setAccessibilityLabel("原文输入框")
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? SubmitTextView else { return }
        context.coordinator.parent = self
        textView.onSubmit = onSubmit
        textView.onMoveDown = onMoveDown
        textView.onMoveUp = onMoveUp
        textView.onEscape = onEscape
        if textView.string != text {
            let selected = textView.selectedRange()
            textView.string = text
            let length = (text as NSString).length
            let location = min(selected.location, length)
            let lengthSafe = min(selected.length, length - location)
            textView.setSelectedRange(NSRange(location: location, length: lengthSafe))
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SourceTextEditor
        init(_ parent: SourceTextEditor) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            if parent.text != textView.string {
                parent.onUserEdit?(textView.string)
                parent.text = textView.string
            }
        }
    }
}
