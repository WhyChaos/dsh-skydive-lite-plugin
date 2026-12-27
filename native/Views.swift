import AppKit

let ink = NSColor(calibratedWhite: 0.08, alpha: 0.97)
let guideBlue = NSColor(srgbRed: 0.10, green: 0.42, blue: 1, alpha: 1)
func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .semibold) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: size, weight: weight))
}

final class FloatPanel: NSPanel {
    var takesInput = false
    weak var editorForFocus: Editor?
    override var canBecomeKey: Bool { takesInput }
    override var canBecomeMain: Bool { false }
    override func becomeKey() {
        super.becomeKey()
        editorForFocus?.needsDisplay = true
    }
    override func resignKey() {
        super.resignKey()
        editorForFocus?.needsDisplay = true
    }
    func releaseInput() {
        makeFirstResponder(nil)
        if isKeyWindow { resignKey() }
    }
    init(_ content: NSView, input: Bool = false, clickThrough: Bool = false, shadow: Bool = false) {
        super.init(contentRect: content.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        takesInput = input
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isFloatingPanel = true
        isExcludedFromWindowsMenu = true
        becomesKeyOnlyIfNeeded = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        level = input ? .statusBar : .init(rawValue: NSWindow.Level.statusBar.rawValue - 1)
        ignoresMouseEvents = clickThrough
        hasShadow = shadow
        animationBehavior = .none
        contentView = content
    }
    func display(_ rect: CGRect) {
        if frame != rect { setFrame(rect, display: true) }
        #if !PREVIEW
        if !isVisible { orderFrontRegardless() }
        #endif
    }
}

final class Icon: NSButton {
    var tap: () -> Void = {}
    private var dark = false
    private var isDot = false
    init(_ name: String, _ label: String, size: CGFloat, dark: Bool = false) {
        super.init(frame: .zero)
        isBordered = false
        title = ""
        toolTip = label
        setAccessibilityLabel(label)
        imagePosition = .imageOnly
        image = symbol(name, size: size)
        contentTintColor = dark ? .white : .secondaryLabelColor
        wantsLayer = true
        self.dark = dark
        isDot = name == "circle.fill"
        target = self
        action = #selector(pressed)
        focusRingType = .none
        setButtonType(.momentaryChange)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        if isDot {
            let dot = CGRect(x: bounds.midX - 3.75, y: bounds.midY - 3.75, width: 7.5, height: 7.5)
            NSColor.white.withAlphaComponent(0.82).setFill()
            NSBezierPath(ovalIn: dot.insetBy(dx: -1, dy: -1)).fill()
            ink.setFill()
            NSBezierPath(ovalIn: dot).fill()
            return
        }
        if dark {
            (isEnabled ? ink : NSColor(calibratedWhite: 0.58, alpha: 1)).setFill()
            NSBezierPath(ovalIn: bounds).fill()
        }
        super.draw(dirtyRect)
    }
    @objc func pressed() { tap() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func layout() {
        super.layout()
        layer?.cornerRadius = min(bounds.width, bounds.height) / 2
    }
}

final class Editor: NSTextView {
    var submit: () -> Void = {}
    var cancel: () -> Void = {}
    var didEdit: () -> Void = {}
    var visitPermission: (Bool) -> Bool = { _ in false }
    var hint = "问点什么…" { didSet { needsDisplay = true } }
    private var handlingCandidate = false
    private var changingMarkedText = false
    var placeholderVisible: Bool {
        string.isEmpty && !hasMarkedText() && !changingMarkedText &&
        !(window?.isKeyWindow == true && window?.firstResponder === self)
    }
    var canSubmit: Bool {
        !hasMarkedText() && !changingMarkedText && !handlingCandidate &&
        !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // Query the actual field when AppKit draws. Marked (preedit) text need not
    // produce a delegate textDidChange notification before the first repaint.
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard placeholderVisible else { return }
        (hint as NSString).draw(at: textContainerOrigin, withAttributes: [
            .font: font ?? NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.secondaryLabelColor
        ])
    }
    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        needsDisplay = true
        return accepted
    }
    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        needsDisplay = true
        return accepted
    }
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        changingMarkedText = true
        needsDisplay = true
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        changingMarkedText = false
        didEdit()
    }
    override func unmarkText() {
        super.unmarkText()
        needsDisplay = true
        if !changingMarkedText { didEdit() }
    }
    override func insertText(_ string: Any, replacementRange: NSRange) {
        super.insertText(string, replacementRange: replacementRange)
        needsDisplay = true
        if !changingMarkedText { didEdit() }
    }
    override func keyDown(with event: NSEvent) {
        // The IME can commit a candidate and issue a newline in the same
        // event. Reserve that event for the IME even if the mark is now gone.
        handlingCandidate = hasMarkedText()
        defer {
            let wasCandidate = handlingCandidate
            handlingCandidate = false
            if wasCandidate { didEdit() }
        }
        super.keyDown(with: event)
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }
    // AppKit dispatches this command only after the input method handles Return.
    override func insertNewline(_ sender: Any?) {
        if hasMarkedText() || handlingCandidate || changingMarkedText { return }
        if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { super.insertNewline(sender) }
        else if canSubmit { submit() }
    }
    override func insertTab(_ sender: Any?) {
        if hasMarkedText() || handlingCandidate || !visitPermission(false) { super.insertTab(sender) }
    }
    override func insertBacktab(_ sender: Any?) {
        if hasMarkedText() || handlingCandidate || !visitPermission(true) { super.insertBacktab(sender) }
    }
    override func cancelOperation(_ sender: Any?) {
        if hasMarkedText() {
            // A candidate cancellation never stops the current assistant turn.
            let range = markedRange()
            if range.location != NSNotFound { insertText("", replacementRange: range) }
            return
        }
        if !handlingCandidate && !changingMarkedText { cancel() }
    }
}

private final class Frost: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.withAlphaComponent(0.81).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 22, yRadius: 22).fill()
    }
}

final class Capsule: NSVisualEffectView, NSTextViewDelegate {
    let editor = Editor(frame: .zero)
    private let scroller = NSScrollView()
    private let close = Icon("xmark", "隐藏输入条", size: 11)
    private let send = Icon("arrow.up", "发送 · 回车", size: 14, dark: true)
    private let stop = Icon("stop.fill", "停止", size: 11, dark: true)
    var action: (String) -> Void = { _ in }
    var busy = false { didSet { refresh() } }
    var wanted = CGSize(width: 290, height: 44)
    private var origin: CGPoint?
    private var mouse: CGPoint?
    init() {
        super.init(frame: CGRect(origin: .zero, size: CGSize(width: 290, height: 44)))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("输入和操作")
        wantsLayer = true
        material = .popover
        blendingMode = .behindWindow
        state = .active
        appearance = NSAppearance(named: .aqua)
        layer?.cornerRadius = 22
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.77).cgColor
        editor.isRichText = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.allowsUndo = true
        editor.drawsBackground = false
        editor.font = .systemFont(ofSize: 15)
        editor.textColor = ink
        editor.insertionPointColor = guideBlue
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.textContainerInset = .zero
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainer?.widthTracksTextView = true
        editor.maxSize = NSSize(width: 500, height: CGFloat.greatestFiniteMagnitude)
        editor.delegate = self
        editor.setAccessibilityLabel("向 DeepSeek 提问")
        scroller.drawsBackground = false
        scroller.documentView = editor
        let frost = Frost(frame: bounds)
        frost.autoresizingMask = [.width, .height]
        for v in [frost, scroller, close, send, stop] as [NSView] { addSubview(v) }
        editor.setAccessibilityParent(self)
        close.tap = { [weak self] in self?.action("close") }
        stop.tap = { [weak self] in self?.action("stop") }
        send.tap = { [weak self] in self?.action("submit") }
        editor.submit = send.tap
        editor.cancel = { [weak self] in self?.action("escape") }
        editor.didEdit = { [weak self] in self?.refresh() }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    func textDidChange(_ notification: Notification) {
        refresh()
    }
    func refresh() {
        editor.hint = busy ? "" : "问点什么…"
        stop.isHidden = !busy
        send.isHidden = busy
        send.isEnabled = !busy && editor.canSubmit
        let controls: [NSView] = [editor, busy ? stop : send, close]
        setAccessibilityChildren(controls)
        setAccessibilityChildrenInNavigationOrder(controls)
        let expanded = editor.string.utf16.count > 14 || editor.string.contains("\n")
        let w: CGFloat = expanded ? 380 : 290
        let textWidth = w - 82
        editor.setFrameSize(CGSize(width: textWidth, height: max(editor.frame.height, 21)))
        var h: CGFloat = 21
        if let tc = editor.textContainer, let lm = editor.layoutManager {
            lm.ensureLayout(for: tc)
            h = min(110, max(21, ceil(max(lm.usedRect(for: tc).height, lm.extraLineFragmentRect.maxY))))
        }
        wanted = CGSize(width: w, height: 23 + h)
        scroller.frame = CGRect(x: 37, y: 10, width: textWidth, height: h)
        close.frame = CGRect(x: 7, y: 8, width: 28, height: 28)
        stop.frame = CGRect(x: w - 37, y: 7, width: 30, height: 30)
        send.frame = CGRect(x: w - 37, y: 7, width: 30, height: 30)
        action("resize")
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        origin = window?.frame.origin
        mouse = NSEvent.mouseLocation
    }
    override func mouseDragged(with event: NSEvent) {
        guard let origin, let mouse else { return }
        let p = NSEvent.mouseLocation
        window?.setFrameOrigin(CGPoint(x: origin.x + p.x - mouse.x, y: origin.y + p.y - mouse.y))
        action("drag")
    }
    override func mouseUp(with event: NSEvent) {
        if let mouse, hypot(mouse.x - NSEvent.mouseLocation.x, mouse.y - NSEvent.mouseLocation.y) < 3 {
            window?.makeKey()
            window?.makeFirstResponder(editor)
        }
        action("drag")
        origin = nil
        mouse = nil
    }
}

// This view owns only temporary, mouse-transparent overlay ink. In particular
// a text box is the input to underline(), not a rectangle to be stroked.
final class MarkView: NSView {
    static let tagFont = NSFont.systemFont(ofSize: 14, weight: .medium)
    private var mark: Mark?
    private var a = CGPoint.zero, b = CGPoint.zero
    private var trace: [CGPoint] = []
    private(set) var painted: Payload?
    private var noteSide: NoteSide?

    func configure(_ item: Mark, origin: CGPoint, primaryHeight: CGFloat, note: NoteSide? = nil) {
        func local(_ p: CGPoint) -> CGPoint { CGPoint(x:p.x-origin.x, y:p.y-origin.y) }
        mark = item
        noteSide = note
        a = local(item.point(0,primaryHeight:primaryHeight))
        b = local(item.point(2,primaryHeight:primaryHeight))
        trace = item.points.map { local(item.point($0[0], $0[1], primaryHeight:primaryHeight)) }
        painted = nil
        needsDisplay = true
    }

    static func tagSize(_ text: String, accent: Bool = false) -> CGSize {
        let size = (text as NSString).boundingRect(with: CGSize(width:224, height:500),
            options:[.usesLineFragmentOrigin, .usesFontLeading], attributes:[.font:tagFont]).size
        return CGSize(width: min(248, ceil(size.width) + 24) + (accent ? 9 : 0), height: max(30, ceil(size.height) + 14))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let item = mark else { return }
        #if !PREVIEW
        NSColor.clear.setFill()
        dirtyRect.fill(using:.copy)
        #endif
        let tint = ReplyText.color(String(item.color.dropFirst()))
        if let noteSide {
            let chip = NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:12,yRadius:12)
            let label = item.shape == .label
            ReplyText.color(String((item.background ?? "#16181D").dropFirst())).setFill()
            chip.fill()
            NSColor.black.withAlphaComponent(0.16).setStroke()
            chip.lineWidth = 1
            chip.stroke()
            var textBox = bounds.insetBy(dx:12,dy:6)
            if !label {
                tint.setFill()
                NSBezierPath(roundedRect:CGRect(x:10, y:bounds.midY-7, width:3.5, height:14),xRadius:1.75,yRadius:1.75).fill()
                textBox.origin.x += 9
                textBox.size.width -= 9
            }
            (item.text as NSString).draw(with:textBox,
                options:[.usesLineFragmentOrigin,.usesFontLeading],
                attributes:[.font:Self.tagFont, .foregroundColor:label ? tint : NSColor.white])
            var receipt = item.receipt
            receipt["side"] = noteSide.rawValue
            painted = receipt
            return
        }
        let path = NSBezierPath()
        var stroke: CGFloat = 3
        let region = CGRect(x:min(a.x,b.x), y:min(a.y,b.y), width:abs(b.x-a.x), height:abs(b.y-a.y))
        let outer = region.insetBy(dx:-6, dy:-6)
        func segment(_ from: CGPoint, _ to: CGPoint) { path.move(to:from); path.line(to:to) }
        func horizontal(_ y: CGFloat) {
            segment(CGPoint(x:a.x,y:y), CGPoint(x:b.x,y:y))
        }
        switch item.shape {
        case .underline, .doubleUnderline, .wavyUnderline:
            // AppKit's y axis points upwards. Leave a clear gap below glyphs.
            let edge = b.y - (a.y == b.y ? 0 : 2.5)
            stroke = item.shape == .underline ? 2.4 : 1.9
            if item.shape == .wavyUnderline {
                let n = max(1, min(1000, Int((region.width / 9).rounded())))
                let span = region.width / CGFloat(n)
                let y = edge-1.5
                path.move(to:CGPoint(x:a.x,y:y))
                for i in 0..<n {
                    let x = a.x + CGFloat(i) * span
                    path.curve(to: CGPoint(x:x+span,y:y), controlPoint1: CGPoint(x:x+span/3,y:y+4.6),
                               controlPoint2: CGPoint(x:x+span*2/3,y:y-4.6))
                }
            } else {
                horizontal(edge)
                if item.shape == .doubleUnderline { horizontal(edge-3.7) }
            }
        case .strike:
            stroke = 2
            horizontal(region.midY)
        case .highlight:
            tint.withAlphaComponent(0.32).setFill()
            NSBezierPath(roundedRect:region.insetBy(dx:-2,dy:-1), xRadius:3, yRadius:3).fill()
        case .rect:
            path.appendRoundedRect(outer, xRadius:min(10,outer.height/3), yRadius:min(10,outer.height/3))
        case .circle: path.appendOval(in:outer)
        case .arrow, .line:
            segment(a,b)
            if item.shape == .arrow {
                let angle = atan2(b.y - a.y, b.x - a.x)
                let head = min(13, max(4, hypot(b.x-a.x,b.y-a.y)*0.35))
                for offset: CGFloat in [-0.5,0.5] {
                    segment(b,CGPoint(x:b.x - head*cos(angle+offset), y:b.y - head*sin(angle+offset)))
                }
            }
        case .check, .cross:
            let span = max(5, min(region.width, region.height) * 0.43)
            let x = region.midX, y = region.midY
            stroke = min(5,max(2.6,span*0.26))
            if item.shape == .check {
                path.move(to:CGPoint(x:x-span,y:y))
                path.line(to:CGPoint(x:x-span*0.26,y:y-span*0.66))
                path.line(to:CGPoint(x:x+span,y:y+span*0.8))
            } else {
                let t = span*0.8
                segment(CGPoint(x:x-t,y:y-t),CGPoint(x:x+t,y:y+t))
                segment(CGPoint(x:x-t,y:y+t),CGPoint(x:x+t,y:y-t))
            }
        case .path:
            guard let start = trace.first else { return }
            path.move(to:start)
            for p in trace.dropFirst() { path.line(to:p) }
        case .label: return
        }
        if !path.isEmpty {
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            let light = (tint.redComponent*0.299 + tint.greenComponent*0.587 + tint.blueComponent*0.114) > 0.72
            let halo = light ? NSColor.black.withAlphaComponent(0.56) : NSColor.white.withAlphaComponent(0.93)
            halo.setStroke()
            path.lineWidth = stroke + (stroke < 3 ? 1.4 : 2.6)
            path.stroke()
            tint.setStroke()
            path.lineWidth = stroke
            path.stroke()
        }
        painted = item.receipt
    }
}
