import AppKit
import GoatolaLook
import SwiftUI

/// Every change goes straight to `Recording`, which saves it. Nothing else on the screen touches the cursor.
struct RoughNotesEditor: NSViewRepresentable {
    let recording: Recording
    let scale: CGFloat

    func makeNSView(context: Context) -> NSScrollView {
        let notes = NotesTextView(scale: scale)
        notes.string = recording.notesText
        notes.styleLines()
        notes.setSelectedRange(NSRange(location: notes.string.utf16.count, length: 0))
        notes.onChange = { [recording] in recording.notesText = $0 }

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = notes
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let notes = scroll.documentView as? NotesTextView else { return }
        if notes.scale != scale {
            notes.scale = scale
            notes.styleLines()
        }
        // The two differ only when something other than typing changed the notes.
        if !notes.hasMarkedText(), notes.string != recording.notesText {
            let selection = notes.selectedRange()
            notes.string = recording.notesText
            notes.styleLines()
            let length = notes.string.utf16.count
            notes.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
        }
    }
}

/// Plain text where each leading tab is one indent, the way `RoughNotes` reads it.
final class NotesTextView: NSTextView {
    var onChange: (String) -> Void = { _ in }
    var scale: CGFloat
    private var hasTakenFocus = false

    /// Room for the cursor at the start of a line.
    static let cursorRoom: CGFloat = 2
    private static let style = LookTextStyle.roughNote
    private static let placeholder = "Type rough notes here"

    init(scale: CGFloat) {
        self.scale = scale
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        container.widthTracksTextView = true
        container.lineFragmentPadding = Self.cursorRoom
        super.init(frame: .zero, textContainer: container)

        autoresizingMask = [.width]
        isVerticallyResizable = true
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        drawsBackground = false
        isRichText = false
        allowsUndo = true
        insertionPointColor = Palette.ink.nsColor
        // Notes stay exactly as typed.
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        setAccessibilityLabel("Rough notes")
        setAccessibilityPlaceholderValue(Self.placeholder)
        setAccessibilityHelp("Tab indents a line, Shift Tab moves it back and Control Tab leaves the notes.")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    // MARK: Focus

    /// Takes the cursor once, when the screen opens, and never again.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard !hasTakenFocus, window != nil else { return }
        hasTakenFocus = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            window?.makeFirstResponder(self)
            scrollRangeToVisible(selectedRange())
        }
    }

    /// Keeps the cursor in view when a message or the first saved screen makes the notes shorter.
    override func resize(withOldSuperviewSize oldSize: NSSize) {
        super.resize(withOldSuperviewSize: oldSize)
        guard let height = superview?.frame.height, height < oldSize.height else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            scrollRangeToVisible(selectedRange())
        }
    }

    // MARK: Typing

    override func didChangeText() {
        super.didChangeText()
        styleLines()
        onChange(string)
    }

    override func insertTab(_ sender: Any?) { shiftLines { "\t" + $0 } }

    override func insertBacktab(_ sender: Any?) { shiftLines(Self.outdented) }

    /// A new line keeps the indent. Return on an empty indented line moves it back instead.
    override func insertNewline(_ sender: Any?) {
        let text = string as NSString
        let selection = selectedRange()
        let line = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let before = text.substring(with: NSRange(location: line.location, length: selection.location - line.location))
        let indent = String(before.prefix { $0 == "\t" })
        let whole = text.substring(with: line).trimmingCharacters(in: .newlines)
        if selection.length == 0, !indent.isEmpty, whole == indent {
            insertBacktab(sender)
        } else {
            insertText("\n" + indent, replacementRange: selection)
        }
    }

    private static func outdented(_ line: String) -> String {
        if line.hasPrefix("\t") { return String(line.dropFirst()) }
        return line.hasPrefix("  ") ? String(line.dropFirst(2)) : line
    }

    private func shiftLines(_ shift: (String) -> String) {
        let selection = selectedRange()
        let range = (string as NSString).lineRange(for: selection)
        var lines = (string as NSString).substring(with: range).components(separatedBy: "\n")
        // The text after a final line break belongs to the next line.
        let last = lines.count > 1 && lines.last?.isEmpty == true ? lines.count - 1 : lines.count
        let firstLength = lines[0].utf16.count
        for index in 0..<last where last == 1 || !lines[index].isEmpty { lines[index] = shift(lines[index]) }
        let new = lines.joined(separator: "\n")

        let firstChange = lines[0].utf16.count - firstLength
        let change = new.utf16.count - range.length
        guard change != 0, shouldChangeText(in: range, replacementString: new) else { return }
        breakUndoCoalescing()
        textStorage?.replaceCharacters(in: range, with: new)
        let start = max(range.location, selection.location + firstChange)
        let end = max(start, NSMaxRange(selection) + change)
        setSelectedRange(NSRange(location: start, length: selection.length == 0 ? 0 : end - start))
        didChangeText()
    }

    // MARK: Looks

    /// Only changes how the text looks, so words still being composed are left alone.
    func styleLines() {
        guard let textStorage else { return }
        let text = textStorage.string as NSString
        let font = Self.style.nsFont(scale: scale)
        let base: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: Palette.ink.nsColor,
            .kern: Self.style.size * Self.style.tightness * scale,
        ]
        var lines: [(range: NSRange, indent: Int)] = []
        var location = 0
        while location < text.length {
            let range = text.lineRange(for: NSRange(location: location, length: 0))
            lines.append((range, text.substring(with: range).prefix { $0 == "\t" }.count))
            location = NSMaxRange(range)
        }
        textStorage.beginEditing()
        textStorage.addAttributes(base, range: NSRange(location: 0, length: text.length))
        for (index, line) in lines.enumerated() {
            let startsGroup = index > 0 && index + 1 < lines.count && lines[index + 1].indent > line.indent && line.indent == 0
            textStorage.addAttribute(
                .paragraphStyle, value: paragraph(indent: line.indent, startsGroup: startsGroup), range: line.range)
        }
        textStorage.endEditing()
        let lastIndent = text.hasSuffix("\n") ? 0 : lines.last?.indent ?? 0
        defaultParagraphStyle = paragraph(indent: 0, startsGroup: false)
        typingAttributes = base.merging([.paragraphStyle: paragraph(indent: lastIndent, startsGroup: false)]) { $1 }
        needsDisplay = true
    }

    private func paragraph(indent: Int, startsGroup: Bool) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = Self.style.lineHeight * scale
        paragraph.maximumLineHeight = Self.style.lineHeight * scale
        paragraph.paragraphSpacing = 10 * scale
        paragraph.paragraphSpacingBefore = startsGroup ? 16 * scale : 0
        paragraph.tabStops = []
        paragraph.defaultTabInterval = 28 * scale
        paragraph.headIndent = CGFloat(indent) * 28 * scale
        return paragraph
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty else { return }
        var attributes = typingAttributes
        attributes[.foregroundColor] = Palette.gray.nsColor
        NSAttributedString(string: Self.placeholder, attributes: attributes)
            .draw(at: NSPoint(x: Self.cursorRoom, y: 0))
    }
}
