import AppKit

// Only an exact <font color="#RRGGBB"> (or #RGB) and its closing tag can set
// foreground color. Everything else is plain text. No HTML importer or web view.
enum ReplyText {
    private static let tag = try! NSRegularExpression(
        pattern: #"<font\s+color\s*=\s*(["']?)#([a-f0-9]{6}|[a-f0-9]{3})\1\s*>|</font\s*>"#,
        options: .caseInsensitive)
    private static let partial = try! NSRegularExpression(
        pattern: #"</?(?:f(?:o(?:n(?:t(?:\s+[^<>]{0,48})?)?)?)?)?$"#, options: .caseInsensitive)
    static func color(_ hex: String) -> NSColor {
        let digits = hex.count == 3 ? hex.map { String(repeating: $0, count: 2) }.joined() : hex
        let n = Int(digits, radix: 16) ?? 0xffffff
        return NSColor(srgbRed: CGFloat(n >> 16) / 255, green: CGFloat((n >> 8) & 255) / 255,
                       blue: CGFloat(n & 255) / 255, alpha: 1)
    }
    static func parse(_ text: String, streaming: Bool) -> NSAttributedString {
        let raw = text as NSString
        var length = raw.length
        if streaming, let suffix = partial.firstMatch(in: text, range: NSRange(
            location: max(0, length - 60), length: min(60, length))) {
            length = suffix.range.location
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.alignment = .left
        let font = NSFont.systemFont(ofSize: 15, weight: .medium)
        let answer = NSMutableAttributedString()
        var cursor = 0
        var colors = [NSColor.white]
        func append(through end: Int) {
            guard end > cursor else { return }
            let part = raw.substring(with: NSRange(location: cursor, length: end - cursor))
            answer.append(NSAttributedString(string: part, attributes: [
                .font: font, .foregroundColor: colors.last!, .paragraphStyle: paragraph
            ]))
        }
        tag.enumerateMatches(in: text, range: NSRange(location: 0, length: length)) { hit, _, _ in
            guard let hit else { return }
            let hex = hit.range(at: 2)
            if hex.location == NSNotFound && colors.count == 1 { return }
            append(through: hit.range.location)
            if hex.location == NSNotFound { colors.removeLast() }
            else { colors.append(color(raw.substring(with: hex))) }
            cursor = NSMaxRange(hit.range)
        }
        append(through: length)
        if answer.length == 0 {
            answer.append(NSAttributedString(string: "…", attributes: [.font: font, .foregroundColor: NSColor.white]))
        }
        return answer
    }
}

// The same TextKit layout supplies page boundaries and on-screen glyphs. Reflowing
// substrings with a second, slightly different width can drop part of the last row.
final class Reply: NSView {
    struct Page {
        var glyphs: NSRange
        var rect: CGRect
    }
    let storage = NSTextStorage()
    let manager = NSLayoutManager()
    private let container = NSTextContainer(containerSize: .zero)
    private(set) var pages: [Page] = []
    private(set) var index = 0
    private var source = ""
    private var previousWidth: CGFloat = 0, previousHeight: CGFloat = 0
    private var streaming = false, manual = false
    private var width: CGFloat = 0
    private var insetY: CGFloat = 10
    private let insetX: CGFloat = 16
    static let footer: CGFloat = 34
    var pageCount: Int { pages.count }
    var hasContent: Bool {
        pages.indices.contains(index) && !storage.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var naturalSize: CGSize {
        guard pages.indices.contains(index) else { return .zero }
        let height = ceil(pages[index].rect.height) + 2 * insetY + (pages.count > 1 ? Reply.footer : 0)
        return CGSize(width: width, height: max(38, height))
    }
    override var isFlipped: Bool { true }
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        storage.addLayoutManager(manager)
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        manager.addTextContainer(container)
    }
    required init?(coder: NSCoder) { fatalError() }

    func step(_ delta: Int) {
        guard pages.indices.contains(index + delta) else { return }
        index += delta
        manual = true
        needsDisplay = true
    }

    func reset() {
        source = ""
        manual = false
        index = 0
    }

    func prepare(_ text: String, maxWidth: CGFloat, maxHeight: CGFloat, tail: Bool) {
        guard source != text || previousWidth != maxWidth || previousHeight != maxHeight || streaming != tail else { return }
        if source != text && !(streaming && !source.isEmpty && text.hasPrefix(source)) {
            manual = false
            index = 0
        }
        source = text
        previousWidth = maxWidth
        previousHeight = maxHeight
        streaming = tail
        let attributed = ReplyText.parse(text, streaming: tail)
        storage.setAttributedString(attributed)
        container.containerSize = CGSize(width: max(20, maxWidth - 2 * insetX), height: 2_000_000)
        manager.ensureLayout(for: container)
        let glyphs = NSRange(location: 0, length: manager.numberOfGlyphs)
        let plain = storage.string as NSString
        var lines: [Page] = []
        manager.enumerateLineFragments(forGlyphRange: glyphs) { rect, used, _, range, _ in
            let characters = self.manager.characterRange(forGlyphRange: range, actualGlyphRange: nil)
            // Paragraph separators count for glyph continuity, but should not
            // consume a line at the top or bottom of a page.
            if !lines.isEmpty && plain.substring(with: characters)
                .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let i = lines.count - 1
                lines[i].glyphs = NSUnionRange(lines[i].glyphs, range)
                return
            }
            let extent = self.manager.boundingRect(forGlyphRange: range, in: self.container)
            let content = used.union(extent)
            let line = CGRect(x: content.minX, y: min(content.minY, rect.minY),
                              width: content.width, height: max(content.maxY, rect.maxY) - min(content.minY, rect.minY))
            lines.append(Page(glyphs: range, rect: line))
        }
        guard let first = lines.first, let last = lines.last else {
            pages = []
            needsDisplay = true
            return
        }
        insetY = lines.count > 1 ? 12 : 9
        let needsPager = ceil(last.rect.maxY - first.rect.minY) + 2 * insetY > maxHeight
        let budget = floor(maxHeight - 2 * insetY - (needsPager ? Reply.footer : 0))
        var current = first
        pages.removeAll(keepingCapacity: true)
        for line in lines.dropFirst() {
            let next = current.rect.union(line.rect)
            if ceil(next.height) > budget {
                pages.append(current)
                current = line
            } else {
                current.rect = next
                current.glyphs = NSUnionRange(current.glyphs, line.glyphs)
            }
        }
        pages.append(current)
        let lineWidth = pages.map { $0.rect.width }.max() ?? 0
        let minWidth: CGFloat = pages.count > 1 ? 150 : 42
        width = min(maxWidth, max(minWidth, ceil(lineWidth) + 2 * insetX))
        if !manual { index = tail ? pages.count - 1 : 0 }
        index = min(index, pages.count - 1)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard pages.indices.contains(index) else { return }
        let page = pages[index]
        ink.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 18, yRadius: 18).fill()
        let textHeight = bounds.height - (pages.count > 1 ? Reply.footer : 0)
        let top = round((textHeight - page.rect.height) / 2)
        let at = CGPoint(x: insetX - page.rect.minX, y: top - page.rect.minY)
        manager.drawBackground(forGlyphRange: page.glyphs, at: at)
        manager.drawGlyphs(forGlyphRange: page.glyphs, at: at)
        if pages.count > 1 {
            NSColor.white.withAlphaComponent(0.16).setFill()
            CGRect(x: 14, y: textHeight, width: max(0, bounds.width - 28), height: 1).fill()
        }
    }
}

// Only this small strip accepts clicks. The text remains fully click-through.
final class Pager: NSView {
    private let back = Icon("chevron.left", "上一页", size: 12)
    private let next = Icon("chevron.right", "下一页", size: 12)
    private let count = NSTextField(labelWithString: "")
    var onStep: (Int) -> Void = { _ in }
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 144, height: Reply.footer))
        count.alignment = .center
        count.textColor = .white
        count.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        count.frame = CGRect(x: 32, y: 9, width: 80, height: 16)
        back.frame = CGRect(x: 0, y: 1, width: 32, height: 32)
        next.frame = CGRect(x: 112, y: 1, width: 32, height: 32)
        for button in [back, next] {
            button.contentTintColor = .white
            addSubview(button)
        }
        addSubview(count)
        back.tap = { [weak self] in self?.onStep(-1) }
        next.tap = { [weak self] in self?.onStep(1) }
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ current: Int, total: Int) {
        count.stringValue = "\(current + 1) / \(total)"
        back.isEnabled = current > 0
        next.isEnabled = current + 1 < total
    }
}
