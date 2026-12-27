import AppKit

struct Permission {
    enum Kind: String { case app, system, notice }
    let id: String
    let kind: Kind
    let title: String
    let detail: String
    let allow: String
    let deny: String

    init?(_ data: Payload) {
        guard let id = data["id"] as? String, !id.isEmpty, id.utf8.count <= 256,
              let label = data["kind"] as? String, let kind = Kind(rawValue: label),
              let title = data["title"] as? String, !title.isEmpty, title.count <= 512,
              let detail = data["detail"] as? String, detail.count <= 16000,
              let allow = data["allow"] as? String, let deny = data["deny"] as? String,
              !allow.isEmpty, !deny.isEmpty, allow != deny, allow.count <= 64, deny.count <= 64,
              !allow.contains(where: { $0.isNewline }), !deny.contains(where: { $0.isNewline }) else { return nil }
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
        self.allow = allow
        self.deny = deny
    }
}

// A host withdrawal has no response. Every other terminal transition consumes
// the request first, preventing a late button release from answering twice.
final class PermissionGate {
    enum Choice: String { case allow, deny, dismiss }
    private(set) var pending: Permission?
    private var recent: [String] = []
    var report: (String, Choice) -> Void = { id, choice in
        emit(["type":"decision", "id":id, "choice":choice.rawValue])
    }
    func request(_ data: Payload, visible: Bool) {
        guard let id = data["id"] as? String, !id.isEmpty, !recent.contains(id) else { return }
        dismiss()
        recent.append(id)
        if recent.count > 256 { recent.removeFirst() }
        guard visible, let prompt = Permission(data) else { report(id, .dismiss); return }
        pending = prompt
    }
    func end(_ id: String) {
        if pending?.id == id { pending = nil }
    }
    func resolve(_ id: String, _ choice: Choice) {
        guard pending?.id == id else { return }
        pending = nil
        report(id, choice)
    }
    func dismiss() {
        if let id = pending?.id { resolve(id, .dismiss) }
    }
}

// No key equivalent, default button, target/action, or IPC command can accept a
// prompt. Only a down/up pair within this control for the same request can do so.
final class ConsentButton: NSView {
    private let primary: Bool
    private var title = ""
    private var id = ""
    private var trackingID: String?
    private var pressed = false { didSet { needsDisplay = true } }
    var choose: (String) -> Void = { _ in }
    var navigate: (Bool) -> Void = { _ in }
    var reject: () -> Void = {}
    static let font = NSFont.systemFont(ofSize: 14, weight: .medium)

    init(primary: Bool) {
        self.primary = primary
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityIdentifier(primary ? "permission.allow" : "permission.deny")
        setAccessibilityHelp(primary ? "需要点击此按钮确认，回车不会授权。" : "按 Esc 或空格键拒绝。")
    }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func accessibilityPerformPress() -> Bool {
        guard !primary, window?.isVisible == true, !isHiddenOrHasHiddenAncestor else { return false }
        reject()
        return true
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 48: navigate(event.modifierFlags.contains(.shift))
        case 53: reject()
        case 49 where !primary: reject()
        case 36, 49, 76: break // Return, Space and keypad Enter never allow access.
        default: super.keyDown(with: event)
        }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    func configure(id: String, title: String) {
        if self.id != id { trackingID = nil; pressed = false }
        self.id = id
        self.title = title
        setAccessibilityLabel(title)
        needsDisplay = true
    }
    private func inside(_ event: NSEvent) -> Bool {
        guard let window, window.isVisible, event.window === window else { return false }
        return bounds.contains(convert(event.locationInWindow, from: nil))
    }
    override func mouseDown(with event: NSEvent) {
        guard event.type == .leftMouseDown, inside(event), !id.isEmpty else { return }
        trackingID = id
        pressed = true
    }
    override func mouseDragged(with event: NSEvent) { pressed = trackingID == id && inside(event) }
    override func mouseUp(with event: NSEvent) {
        let accepted = event.type == .leftMouseUp && trackingID == id && pressed && inside(event)
        trackingID = nil
        pressed = false
        if accepted { choose(id) }
    }
    override func draw(_ dirtyRect: NSRect) {
        let color = primary ? NSColor(srgbRed: 0.10, green: 0.36, blue: 0.88, alpha: 1)
                            : NSColor(calibratedWhite: 0.935, alpha: 1)
        (pressed ? color.shadow(withLevel: 0.18) ?? color : color).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 11, yRadius: 11).fill()
        if window?.firstResponder === self && window?.isKeyWindow == true {
            (primary ? NSColor.white : guideBlue).setStroke()
            let focus = NSBezierPath(roundedRect: bounds.insetBy(dx: 3, dy: 3), xRadius: 8, yRadius: 8)
            focus.lineWidth = 2
            focus.stroke()
        }
        let text = NSAttributedString(string: title, attributes: [
            .font: Self.font, .foregroundColor: primary ? NSColor.white : ink
        ])
        let size = text.size()
        text.draw(at: CGPoint(x: round(bounds.midX - size.width/2), y: round(bounds.midY - size.height/2)))
    }
}

private final class PermissionBody: NSView {
    override var isFlipped: Bool { true }
}

// All strings are plain text supplied by the host's authorization request.
// The assistant's output and guide_mark never become consent controls.
final class PermissionCard: NSView {
    private let header = NSTextField(labelWithString: "")
    private let icon = NSImageView()
    private let title = NSTextField(wrappingLabelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let scroller = NSScrollView()
    private let body = PermissionBody()
    private let deny = ConsentButton(primary: false)
    private let allow = ConsentButton(primary: true)
    private var lastID = ""
    var choose: (String, PermissionGate.Choice) -> Void = { _, _ in }
    weak var editor: Editor?

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityIdentifier("permission")
        appearance = NSAppearance(named: .aqua)
        icon.contentTintColor = guideBlue
        header.font = .systemFont(ofSize: 13, weight: .medium)
        header.textColor = .secondaryLabelColor
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        title.textColor = ink
        detail.font = .systemFont(ofSize: 14)
        detail.textColor = NSColor(calibratedWhite: 0.29, alpha: 1)
        scroller.drawsBackground = false
        scroller.scrollerStyle = .overlay
        scroller.hasVerticalScroller = true
        scroller.autohidesScrollers = true
        scroller.documentView = body
        for field in [title, detail] {
            field.isEditable = false
            field.isSelectable = false
            field.maximumNumberOfLines = 0
            body.addSubview(field)
        }
        for view in [header, icon, scroller, deny, allow] as [NSView] { addSubview(view) }
        let fields = [title, detail, deny, allow] as [NSView]
        for field in fields {
            field.setAccessibilityElement(true)
            field.setAccessibilityParent(self)
        }
        setAccessibilityChildren(fields)
        setAccessibilityChildrenInNavigationOrder(fields)
        for button in [deny, allow] {
            button.reject = { [weak self] in
                guard let self, !self.isHidden, !self.lastID.isEmpty else { return }
                self.choose(self.lastID, .deny)
            }
        }
        deny.navigate = { [weak self] backwards in
            guard let self else { return }
            self.window?.makeFirstResponder(backwards ? self.editor : self.allow)
        }
        allow.navigate = { [weak self] backwards in
            guard let self else { return }
            self.window?.makeFirstResponder(backwards ? self.deny : self.editor)
        }
        deny.choose = { [weak self] id in self?.choose(id, .deny) }
        allow.choose = { [weak self] id in self?.choose(id, .allow) }
    }
    required init?(coder: NSCoder) { fatalError() }
    func navigate(backwards: Bool) -> Bool {
        guard !isHidden else { return false }
        return window?.makeFirstResponder(backwards ? allow : deny) == true
    }
    func leaveControls() {
        if window?.firstResponder === deny || window?.firstResponder === allow {
            window?.makeFirstResponder(editor)
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 19, yRadius: 19).fill()
    }
    func configure(_ prompt: Permission, width w: CGFloat, maxHeight: CGFloat) -> CGSize? {
        let inner = w - 36
        let symbolName: String
        switch prompt.kind {
        case .app: header.stringValue = "DeepSeek Harness · 应用授权"; symbolName = "hand.raised.fill"
        case .system: header.stringValue = "DeepSeek Harness · 系统输入授权"; symbolName = "keyboard.fill"
        case .notice: header.stringValue = "DeepSeek Harness · 操作确认"; symbolName = "exclamationmark.shield.fill"
        }
        icon.image = symbol(symbolName, size: 16)
        setAccessibilityLabel(header.stringValue)
        setAccessibilityHelp("可按 Tab 查看请求，按 Esc 拒绝。批准需要明确点击。")
        title.stringValue = prompt.title
        detail.stringValue = prompt.detail
        title.setAccessibilityLabel(prompt.title)
        detail.setAccessibilityLabel(prompt.detail)
        let measure = CGRect(x: 0, y: 0, width: inner - 8, height: 100_000)
        let titleHeight = ceil(title.cell?.cellSize(forBounds: measure).height ?? 22) + 2
        let detailHeight = prompt.detail.isEmpty ? 0 : ceil(detail.cell?.cellSize(forBounds: measure).height ?? 18) + 2
        let bodyHeight = titleHeight + 6 + detailHeight
        let buttonWidth = max((prompt.allow as NSString).size(withAttributes: [.font: ConsentButton.font]).width,
                              (prompt.deny as NSString).size(withAttributes: [.font: ConsentButton.font]).width)
        let stacked = buttonWidth + 18 > (inner - 10)/2
        let footer: CGFloat = stacked ? 116 : 70
        let h = min(maxHeight, 46 + bodyHeight + footer)
        guard w >= 280, buttonWidth + 18 <= inner, h - 46 - footer >= min(bodyHeight, 54) else { return nil }
        header.frame = CGRect(x: 42, y: h - 35, width: w - 54, height: 19)
        icon.frame = CGRect(x: 17, y: h - 35, width: 20, height: 20)
        title.frame = CGRect(x: 0, y: 0, width: measure.width, height: titleHeight)
        detail.frame = CGRect(x: 0, y: titleHeight + 6, width: measure.width, height: detailHeight)
        body.frame = CGRect(x: 0, y: 0, width: inner, height: bodyHeight)
        scroller.frame = CGRect(x: 16, y: footer, width: inner, height: h - 46 - footer)
        if lastID != prompt.id { scroller.contentView.scroll(to: .zero) }
        lastID = prompt.id
        let bw = stacked ? inner : (inner - 10)/2
        deny.frame = CGRect(x: 18, y: 16, width: bw, height: 36)
        allow.frame = CGRect(x: stacked ? 18 : w-18-bw, y: stacked ? 62 : 16, width: bw, height: 36)
        deny.configure(id: prompt.id, title: prompt.deny)
        allow.configure(id: prompt.id, title: prompt.allow)
        return CGSize(width: w, height: h)
    }
}
