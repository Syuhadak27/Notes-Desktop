import SwiftUI
import AppKit

/* ============================================================
   RichTextBlockView — an NSTextView bridged into SwiftUI.
   Shows mark-styled text (bold/italic/underline/strike/highlight/
   color/link) while editing plain text, reports selection, grows
   to fit content and supports Enter/backspace hooks.
   ============================================================ */

struct RichTextBlockView: NSViewRepresentable {

    var text: String
    var marks: [Mark]
    var fontName: String
    var fontSize: CGFloat
    var bold = false
    var italic = false
    var monospaced = false
    var baseColor: Color
    var accentColor: Color
    var isEditable = true
    var spellcheck = true
    var shouldFocus = false
    var pendingSelection: NSRange?
    var onFocus: () -> Void = {}
    var onTextChange: (String) -> Void = { _ in }
    var onSelectionChange: (NSRange) -> Void = { _ in }
    var onEnter: (() -> Void)?
    var onEmptyBackspace: (() -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextView {
        let textView = NSTextView()
        textView.isRichText = false
        textView.drawsBackground = false
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = spellcheck
        textView.allowsUndo = false
        textView.delegate = context.coordinator
        textView.insertionPointColor = NSColor(accentColor)
        textView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        context.coordinator.apply(textView: textView, parent: self, force: true)
        return textView
    }

    func updateNSView(_ textView: NSTextView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.apply(textView: textView, parent: self, force: false)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? nsView.bounds.width
        guard width > 0, width.isFinite else { return nil }
        applyContainerWidth(nsView, width: width)
        guard let layout = nsView.layoutManager, let container = nsView.textContainer else { return nil }
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        return CGSize(width: width, height: ceil(used.height) + nsView.textContainerInset.height * 2 + 2)
    }

    private func applyContainerWidth(_ textView: NSTextView, width: CGFloat) {
        let inset = textView.textContainerInset.width * 2
        let target = max(1, width - inset)
        if textView.textContainer?.containerSize.width != target {
            textView.textContainer?.containerSize = NSSize(width: target, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichTextBlockView
        private var applying = false

        init(_ parent: RichTextBlockView) { self.parent = parent }

        func apply(textView: NSTextView, parent: RichTextBlockView, force: Bool) {
            self.parent = parent
            textView.isEditable = parent.isEditable
            textView.isContinuousSpellCheckingEnabled = parent.spellcheck

            let font = Self.font(name: parent.fontName, size: parent.fontSize,
                                 bold: parent.bold, italic: parent.italic,
                                 monospaced: parent.monospaced)

            if textView.string != parent.text {
                let old = textView.selectedRange()
                applying = true
                textView.string = parent.text
                let limit = (parent.text as NSString).length
                textView.setSelectedRange(NSRange(location: min(old.location, limit),
                                                  length: min(old.length, max(0, limit - min(old.location, limit)))))
                applying = false
            }

            // Restore a requested selection (find-in-note / focus handoff).
            if let pending = parent.pendingSelection {
                let limit = (textView.string as NSString).length
                if pending.location <= limit {
                    textView.setSelectedRange(NSRange(location: pending.location,
                                                      length: min(pending.length, limit - pending.location)))
                }
            }

            let attributed = NSMutableAttributedString(string: textView.string)
            let full = NSRange(location: 0, length: attributed.length)
            attributed.addAttributes([
                .font: font,
                .foregroundColor: NSColor(parent.baseColor)
            ], range: full)

            for mark in parent.marks {
                let start = max(0, min(mark.start, attributed.length))
                let end = max(start, min(mark.end, attributed.length))
                guard end > start else { continue }
                let range = NSRange(location: start, length: end - start)
                switch mark.type {
                case .bold:
                    attributed.addAttribute(.font, value: Self.font(name: parent.fontName, size: parent.fontSize,
                                                                     bold: true, italic: parent.italic,
                                                                     monospaced: parent.monospaced), range: range)
                case .italic:
                    attributed.addAttribute(.font, value: Self.font(name: parent.fontName, size: parent.fontSize,
                                                                     bold: parent.bold, italic: true,
                                                                     monospaced: parent.monospaced), range: range)
                case .underline:
                    attributed.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
                case .strike:
                    attributed.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
                case .highlight:
                    if let hex = mark.value { attributed.addAttribute(.backgroundColor, value: nsColor(hex), range: range) }
                case .color:
                    if let hex = mark.value { attributed.addAttribute(.foregroundColor, value: nsColor(hex), range: range) }
                case .link:
                    attributed.addAttribute(.foregroundColor, value: NSColor(parent.accentColor), range: range)
                    attributed.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
                    if let value = mark.value, let url = URL(string: value) {
                        attributed.addAttribute(.link, value: url, range: range)
                    }
                }
            }

            if let storage = textView.textStorage, !storage.isEqual(to: attributed) {
                let selection = textView.selectedRange()
                applying = true
                storage.beginEditing()
                storage.setAttributedString(attributed)
                storage.endEditing()
                textView.setSelectedRange(NSRange(location: min(selection.location, attributed.length),
                                                  length: min(selection.length, max(0, attributed.length - min(selection.location, attributed.length)))))
                applying = false
            }
            textView.typingAttributes = [
                .font: font,
                .foregroundColor: NSColor(parent.baseColor)
            ]
            textView.insertionPointColor = NSColor(parent.accentColor)

            if parent.shouldFocus, let window = textView.window, window.firstResponder != textView {
                DispatchQueue.main.async {
                    window.makeFirstResponder(textView)
                }
            }
        }

        static func font(name: String, size: CGFloat, bold: Bool, italic: Bool, monospaced: Bool) -> NSFont {
            var font: NSFont
            if monospaced {
                font = NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
            } else if name == "serif" {
                font = NSFont(name: "New York", size: size) ?? NSFont(name: "Times New Roman", size: size)
                    ?? NSFont.systemFont(ofSize: size)
            } else {
                font = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
            }
            if bold && !monospaced {
                font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
            }
            if italic {
                font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            }
            return font
        }

        func textDidChange(_ notification: Notification) {
            guard !applying, let textView = notification.object as? NSTextView else { return }
            parent.onTextChange(textView.string)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !applying, let textView = notification.object as? NSTextView else { return }
            parent.onSelectionChange(textView.selectedRange())
        }

        func textDidBeginEditing(_ notification: Notification) {
            parent.onFocus()
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                if let onEnter = parent.onEnter {
                    onEnter()
                    return true
                }
                return false
            }
            if commandSelector == #selector(NSResponder.deleteBackward(_:)) {
                if textView.string.isEmpty, let onEmptyBackspace = parent.onEmptyBackspace {
                    onEmptyBackspace()
                    return true
                }
                return false
            }
            return false
        }
    }
}
