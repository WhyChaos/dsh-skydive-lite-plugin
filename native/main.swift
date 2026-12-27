import AppKit

func emit(_ payload: Payload) {
    guard var data = try? JSONSerialization.data(withJSONObject: payload) else { return }
    data.append(10)
    do { try FileHandle.standardOutput.write(contentsOf: data) } catch { exit(0) }
}

func decode(_ line: String) -> Payload? {
    guard line.utf8.count <= 2_000_000 else { return nil }
    return (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? Payload
}

func selfTest() {
    let json = #"{"shape":"rect","windowId":"17","bounds":{"x":-1000,"y":-500,"width":1000,"height":500},"box":[0,100,500,700],"text":"点这里"}"#
    let data = decode(json)!
    let mark = Mark(data)!
    precondition(mark.target(900) == CGRect(x: -1000, y: 1050, width: 500, height: 300))
    var invalid = data
    invalid["box"] = [0.0, 1, 1000, 3]
    precondition(Mark(invalid) == nil)
    let safe = CGRect(x: 0, y: 0, width: 1280, height: 700)
    let anchor = CGRect(x: 1180, y: 630, width: 90, height: 60)
    let frame = placeBubble(size: CGSize(width: 140, height: 50), anchor: anchor, safe: safe, avoid: nil)
    precondition(frame.maxX < anchor.minX && safe.contains(frame))
    let sample: Payload = ["windows": [["windowId":"17","bounds":mark.window.fields]]]
    precondition(matchingWindow(mark, snapshot: sample) == mark.window)
    precondition(matchingWindow(mark, snapshot: [:]) == nil)
    precondition(decode("not json") == nil)
    for shape in Mark.Shape.allCases {
        var item = data
        item["color"] = "#CB1234"
        item["shape"] = shape.rawValue
        if shape == .path {
            item.removeValue(forKey:"box")
            item["points"] = [[500.0, 100], [300, 250], [0, 700]]
        }
        let m = Mark(item)!
        precondition(m.target(900) == mark.target(900))
        precondition(m.receipt["color"] as? String == "#CB1234" && m.receipt["shape"] as? String == shape.rawValue)
        precondition(m.receipt["text"] == nil)
        item["color"] = "not-a-color"
        precondition(Mark(item) == nil)
    }
    print("SkydiveLite geometry and protocol tests passed")
}

final class Overlay: NSObject {
    let capsule = Capsule(), reply = Reply(frame: .zero)
    let dot = Icon("circle.fill", "回看上一条或收起回复", size: 8)
    let pager = Pager()
    let gate = PermissionGate()
    let permissionCard = PermissionCard()
    // The nonactivating input panel is the only interactive window exposed
    // during authorization. Keep the same editor and first responder alive.
    lazy var input: FloatPanel = {
        let root = NSView(frame: capsule.frame)
        root.autoresizesSubviews = false
        permissionCard.isHidden = true
        root.addSubview(permissionCard)
        root.addSubview(capsule)
        let panel = FloatPanel(root, input: true, shadow: true)
        panel.editorForFocus = capsule.editor
        panel.title = "Skydive Lite Plugin"
        panel.setAccessibilityElement(true)
        panel.setAccessibilityIdentifier("skydive.input")
        panel.setAccessibilityChildren([capsule])
        panel.setAccessibilityChildrenInNavigationOrder([capsule])
        capsule.setAccessibilityParent(panel)
        permissionCard.setAccessibilityParent(panel)
        return panel
    }()
    private var presentedID: String?
    var barFrame: CGRect {
        capsule.frame.offsetBy(dx: input.frame.minX, dy: input.frame.minY)
    }
    lazy var message = FloatPanel(reply, clickThrough: true, shadow: true)
    var drawings: [FloatPanel] = []
    var notes: [Int:FloatPanel] = [:]
    lazy var history = FloatPanel(dot)
    lazy var pageControls = FloatPanel(pager)
    var statusItem: NSStatusItem?
    var visible = false, reviewing = false
    var location: CGPoint?
    private(set) var speech = ""
    private var previous = ""
    var placement: BubblePlacement = .auto
    private var previousPlacement: BubblePlacement = .bar
    private var bubbleDetails: Payload = [:]
    var caption: String {
        if reviewing && !previous.isEmpty { return previous }
        return speech
    }
    var marks: [Mark] = []
    var mark: Mark? { marks.first }
    var markGroup: String?
    var markRevision: UInt64 = 0
    var markDeadline: TimeInterval = 0
    var markNotice: (Payload) -> Void = emit
    var blocked: CGRect?
    var timer: Timer?
    var monitor: Any?
    #if PREVIEW
    // Deterministic, independent of a connected physical display.
    var primaryHeight: CGFloat { 900 }
    func screen(_ p: CGPoint) -> CGRect? { CGRect(x: 0, y: 0, width: 1440, height: 900) }
    func safe(_ screen: CGRect) -> CGRect {
        var area = screen
        area.size.height -= 28 // Synthetic menu bar, even in the edge test.
        return area.insetBy(dx: 14, dy: 12)
    }
    #else
    var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
    var screens: [NSScreen] { NSScreen.screens }
    func screen(_ p: CGPoint) -> NSScreen? { screens.first { $0.frame.contains(p) } }
    func safe(_ screen: NSScreen) -> CGRect {
        let inset = screen.safeAreaInsets
        let safeFrame = CGRect(x: screen.frame.minX + inset.left, y: screen.frame.minY + inset.bottom,
                               width: screen.frame.width - inset.left - inset.right,
                               height: screen.frame.height - inset.top - inset.bottom)
        return screen.visibleFrame.intersection(safeFrame).insetBy(dx: 14, dy: 12)
    }
    #endif

    func bindControls() {
        permissionCard.editor = capsule.editor
        capsule.editor.visitPermission = { [weak self] backwards in
            guard let self, self.gate.pending != nil else { return false }
            return self.permissionCard.navigate(backwards: backwards)
        }
        permissionCard.choose = { [weak self] id, choice in
            guard let self, self.visible, self.input.isVisible, self.presentedID == id,
                  self.gate.pending?.id == id, !self.permissionCard.isHidden else { return }
            self.displayInput(bar: self.barFrame)
            self.gate.resolve(id, choice)
            self.layout()
        }
        capsule.action = { [weak self] in self?.act($0) }
        dot.contentTintColor = ink
        dot.tap = { [weak self] in self?.page() }
        pager.onStep = { [weak self] delta in
            self?.reply.step(delta)
            self?.layout()
        }
        pageControls.level = .statusBar
    }

    func start() {
        bindControls()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem?.button?.image = symbol("bubble.left.and.bubble.right", size: 14)
        statusItem?.button?.toolTip = "Skydive Lite Plugin"
        let menu = NSMenu()
        for (name, action) in [("显示输入条", #selector(show)), ("隐藏输入条", #selector(hide)), ("退出 Skydive Lite Plugin", #selector(close))] {
            let item = menu.addItem(withTitle: name, action: action, keyEquivalent: "")
            item.target = self
        }
        statusItem?.menu = menu
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }
    @objc func screenChanged() { clear("screen"); location = nil; layout() }
    @objc func show() {
        visible = true
        location = nil
        layout()
        emit(["type":"visibility","visible":true])
    }
    @objc func hide() {
        visible = false
        let shouldStop = capsule.busy || gate.pending != nil
        gate.dismiss()
        input.releaseInput()
        blocked = nil
        capsule.busy = false
        clear("hide")
        for panel in [input, message, history, pageControls] { panel.orderOut(nil) }
        if presentedID != nil { displayInput(bar: barFrame) }
        if shouldStop { emit(["type":"stop"]) }
        emit(["type":"visibility","visible":false])
    }
    @objc func close() {
        gate.dismiss()
        invalidateMarks("close")
        emit(["type":"close"])
        exit(0)
    }
    func act(_ name: String) {
        switch name {
        case "drag":
            location = CGPoint(x: barFrame.midX, y: barFrame.maxY)
            layout()
        case "resize": layout()
        case "submit":
            let value = capsule.editor.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard visible, capsule.editor.canSubmit, !value.isEmpty else { return }
            let before = presentation()
            gate.dismiss()
            resetCaption()
            blocked = nil
            clear("submit")
            capsule.editor.string = ""
            capsule.editor.undoManager?.removeAllActions()
            capsule.busy = true
            input.releaseInput()
            emit(["type":"submit", "text":value, "before":before])
        case "escape":
            if capsule.busy || gate.pending != nil { act("stop") }
            else { clear(); input.releaseInput() }
        case "stop":
            gate.dismiss()
            clear("stop")
            capsule.busy = false
            emit(["type":"stop"])
        case "close": hide()
        default: break
        }
    }

    func resetCaption() {
        if !speech.isEmpty {
            previous = speech
            if case .screen = placement { previousPlacement = placement }
            else { previousPlacement = .bar }
        }
        speech = ""
        placement = .auto
        bubbleDetails = [:]
        reviewing = false
        reply.reset()
    }

    // Status of our own windows only. No text, pixels, user input or inferred reading.
    func presentation() -> Payload {
        let shown = visible && gate.pending == nil && message.isVisible && reply.hasContent && !caption.isEmpty && !bubbleDetails.isEmpty
        func painted(_ panel: FloatPanel) -> Payload? {
            guard panel.isVisible, let view = panel.contentView as? MarkView else { return nil }
            // A layer-backed NSPanel may have been ordered in without having
            // drawn its content yet. Force this view's draw(_:) before reading
            // its receipt. A missing paint must never count as a success.
            panel.displayIfNeeded()
            if view.painted == nil { view.display() }
            return view.painted
        }
        // A stroke with a note counts only after both panels have painted.
        var rendered: [Payload] = []
        if visible {
            for (i,panel) in drawings.enumerated() {
                guard var entry = painted(panel) else { continue }
                if !marks[i].text.isEmpty && marks[i].shape != .label {
                    guard let note = notes[i], let side = painted(note)?["side"] as? String else { continue }
                    entry["side"] = side
                }
                rendered.append(entry)
            }
        }
        var result: Payload = ["page":shown ? reply.index + 1 : 0,
                               "pages":shown ? reply.pageCount : 0, "prior":shown && reviewing,
                               "marks":rendered.count, "rendered":rendered]
        if shown { result.merge(bubbleDetails) { _, new in new } }
        else { result["anchor"] = "none" }
        return result
    }
    func markReceipt(_ accepted: Bool) -> Payload {
        if accepted { drawings.forEach { $0.display() }; notes.values.forEach { $0.display() } }
        var status = presentation()
        let count = accepted ? (status["marks"] as? Int ?? 0) : 0
        status["ok"] = accepted && count > 0 && count == marks.count
        status["count"] = count
        return status
    }

    @discardableResult
    func say(_ data: Payload) -> Bool {
        // This is the tool's complete caption, not the end of the agent turn.
        // Do not let legacy incremental assistant text replace a tool caption.
        guard data["final"] as? Bool == true, let requested = BubblePlacement(data) else { return false }
        if case let .target(index,_) = requested {
            #if !PREVIEW
            if let id = mark?.id {
                checkMarks(frontPayload(id:"", readWindows:true, markedWindowId:id), now:ProcessInfo.processInfo.systemUptime)
            }
            #endif
            guard marks.indices.contains(index), let group = data["group"] as? String,
                  group == markGroup, ProcessInfo.processInfo.systemUptime < markDeadline else { return false }
        }
        resetCaption()
        placement = requested
        speech = String((data["text"] as? String ?? "").prefix(32000))
        if !marks.isEmpty { markDeadline = ProcessInfo.processInfo.systemUptime + 40 }
        layout()
        return !bubbleDetails.isEmpty
    }

    func update(_ data: Payload) {
        let busy = data["busy"] as? Bool == true
        if busy && !capsule.busy && marks.isEmpty { resetCaption() }
        if !busy { blocked = nil; gate.dismiss() }
        capsule.busy = busy
        layout()
    }

    // Reserve the entire gesture and retire its old caption, including the pager.
    // Keep the exclusion until the next action or a non-busy status arrives.
    func avoid(_ data: Payload) -> Bool {
        guard visible, gate.pending == nil, let r = rectangle(data["bounds"]) else { return false }
        resetCaption()
        blocked = CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
            .insetBy(dx: -12, dy: -12)
        clear("gesture")
        guard let blocked else { return false }
        return !input.frame.intersects(blocked) && (!history.isVisible || !history.frame.intersects(blocked))
            && (!pageControls.isVisible || !pageControls.frame.intersects(blocked))
    }

    func ask(_ data: Payload) {
        gate.request(data, visible: visible)
        // Permission can be requested inside an already admitted gesture. Keep
        // its no-click region reserved when the card closes and input resumes.
        if gate.pending != nil { clear("permission") }
        else { layout() }
    }

    private func displayInput(bar: CGRect, card: CGRect? = nil, prompt: Permission? = nil) {
        let panelFrame = card.map { bar.union($0) } ?? bar
        func local(_ rect: CGRect) -> CGRect {
            rect.offsetBy(dx: -panelFrame.minX, dy: -panelFrame.minY)
        }
        let panel = input
        if card == nil && !permissionCard.isHidden { permissionCard.leaveControls() }
        capsule.frame = local(bar)
        if let card { permissionCard.frame = local(card) }
        permissionCard.isHidden = card == nil
        if visible { panel.display(panelFrame) }
        guard presentedID != prompt?.id else { return }
        presentedID = prompt?.id
        let groups: [NSView] = prompt == nil ? [capsule] : [permissionCard, capsule]
        panel.title = prompt?.title ?? "Skydive Lite Plugin"
        panel.setAccessibilityTitle(panel.title)
        panel.setAccessibilityChildren(groups)
        panel.setAccessibilityChildrenInNavigationOrder(groups)
        #if !PREVIEW
        NSAccessibility.post(element: panel, notification: .layoutChanged)
        if let prompt {
            NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested, userInfo: [
                .announcement: prompt.title + " " + prompt.detail,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ])
        }
        #endif
    }

    func presentPermission(_ prompt: Permission, bar: CGRect, area: CGRect) -> Bool {
        let gap: CGFloat = 12
        let below = bar.minY - area.minY - gap
        let above = area.maxY - bar.maxY - gap
        guard let size = permissionCard.configure(prompt, width: min(398, area.width),
                maxHeight: min(490, max(below, above))) else { return false }
        var anchors = [bar]
        // A target can sit below the editor without overlapping the editor
        // itself. Try the other safe corners before declining the request.
        if blocked != nil {
            for y in [area.maxY - bar.height, area.minY] {
                for x in [area.minX, area.maxX - bar.width] {
                    anchors.append(CGRect(origin: CGPoint(x: x, y: y), size: bar.size))
                }
            }
        }
        for anchor in anchors {
            for y in [anchor.minY - gap - size.height, anchor.maxY + gap] {
                for x in [anchor.midX - size.width/2, anchor.minX, anchor.maxX - size.width] {
                    let rect = CGRect(x: x, y: y, width: size.width, height: size.height).inside(area)
                    guard !rect.intersects(anchor), !(blocked?.intersects(rect.union(anchor)) ?? false) else { continue }
                    for panel in [message, history, pageControls] { panel.orderOut(nil) }
                    displayInput(bar: anchor, card: rect, prompt: prompt)
                    return true
                }
            }
        }
        return false
    }

    func page() {
        if previous.isEmpty && !capsule.busy {
            if message.isVisible { message.orderOut(nil); pageControls.orderOut(nil) }
            else { layout() }
            return
        }
        reviewing.toggle()
        layout()
    }

    func layout() {
        bubbleDetails = [:]
        #if PREVIEW
        guard visible, let display = screen(.zero) else { return }
        #else
        guard visible, let display = location.flatMap({ screen($0) }) ?? screen(NSEvent.mouseLocation) ?? NSScreen.main else {
            gate.dismiss()
            input.orderOut(nil)
            return
        }
        #endif
        let safeArea = safe(display)
        let base = location ?? CGPoint(x: safeArea.midX, y: safeArea.maxY - 4)
        location = base
        let size = capsule.wanted
        var bar = CGRect(x: base.x - size.width/2, y: base.y - size.height, width: size.width, height: size.height).inside(safeArea)
        let targets = marks.map { $0.target(primaryHeight) }
        var reserved = targets.map { $0.insetBy(dx:-13, dy:-13) }
        if !reserved.isEmpty { bar = freeFrame(bar, in: safeArea, avoiding: reserved) }
        if let blocked, blocked.intersects(bar) {
            let corners = [CGPoint(x: safeArea.minX, y: safeArea.maxY - bar.height),
                           CGPoint(x: safeArea.maxX - bar.width, y: safeArea.maxY - bar.height),
                           CGPoint(x: bar.minX, y: safeArea.minY),
                           CGPoint(x: safeArea.minX, y: safeArea.minY),
                           CGPoint(x: safeArea.maxX - bar.width, y: safeArea.minY)]
            if let candidate = corners.map({ CGRect(origin: $0, size: bar.size) })
                .first(where: { !$0.intersects(blocked) }) {
                bar = candidate
            }
        }
        if let prompt = gate.pending {
            if presentPermission(prompt, bar: bar, area: safeArea) { return }
            gate.dismiss()
        }
        displayInput(bar: bar)
        reserved.append(bar.insetBy(dx:-6,dy:-6))
        if let blocked { reserved.append(blocked) }
        if !marks.isEmpty && !drawMarks(targets:targets, avoiding:&reserved) {
            clear("space")
            return
        }
        var place = reviewing ? previousPlacement : placement
        if case .auto = place {
            place = marks.count == 1 && marks[0].text.isEmpty ? .target(0,nil) : .bar
        }
        var area = safeArea
        if case let .target(i,_) = place, targets.indices.contains(i),
           let monitor = screen(targets[i].center) { area = safe(monitor) }
        let words = caption
        if words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            message.orderOut(nil)
            pageControls.orderOut(nil)
            if previous.isEmpty || blocked != nil || capsule.busy || !marks.isEmpty { history.orderOut(nil); return }
            history.display(CGRect(x: bar.maxX+4, y: bar.midY-11, width: 22, height: 22).inside(area))
            return
        }
        let maxHeight = min(area.height, max(110, min(area.height * 0.48, 340)))
        let maxWidth = min(area.width - 24, 374)
        guard maxWidth >= 150, maxHeight >= 95 else {
            for panel in [message, history, pageControls] { panel.orderOut(nil) }
            return
        }
        reply.prepare(words, maxWidth: maxWidth, maxHeight: maxHeight, tail: false)
        let block = CGSize(width: reply.naturalSize.width + 24, height: reply.naturalSize.height)
        let frame: CGRect
        var details: Payload
        switch place {
        case .screen(let unit, let name):
            let desired = BubblePlacement.requested(unit, preset:name != nil, size:block, in:area)
            let ideal = desired.inside(area)
            frame = freeFrame(ideal, in:area, avoiding:reserved)
            details = ["anchor":"screen", "adjusted":!frame.near(name == nil ? desired : ideal)]
            if let name { details["position"] = name }
        case .target(let index, let side):
            guard targets.indices.contains(index),
                  let attached = beside(targets[index], size:block, side:side, in:area, avoiding:reserved) else {
                for panel in [message,history,pageControls] { panel.orderOut(nil) }
                return
            }
            frame = attached
            details = ["anchor":"target", "mark":index+1,
                       "side":NoteSide.actual(frame, relativeTo:targets[index]).rawValue]
        case .auto, .bar:
            let preferred = placeBubble(size:block,anchor:bar,safe:area,avoid:blocked)
            frame = freeFrame(preferred, in:area, avoiding:reserved)
            details = ["anchor":"bar"]
        }
        if reserved.contains(where: { $0.intersects(frame) }) {
            for panel in [message,history,pageControls] { panel.orderOut(nil) }
            return
        }
        message.display(CGRect(x: frame.minX, y: frame.minY, width: frame.width - 24, height: frame.height))
        if case .screen = place { details["point"] = BubblePlacement.point(message.frame, in:area) }
        bubbleDetails = details
        if reply.pageCount > 1 {
            pager.set(reply.index, total: reply.pageCount)
            pageControls.display(CGRect(x: message.frame.midX - 72, y: message.frame.minY,
                                        width: 144, height: Reply.footer))
        } else {
            pageControls.orderOut(nil)
        }
        history.display(CGRect(x: frame.maxX - 23, y: frame.maxY - 30, width: 22, height: 22))
    }
}

private var headlessVisible = false, headlessBusy = false
private let headlessGate = PermissionGate()
func receive(_ data: Payload, overlay: Overlay?) {
    guard let type = data["type"] as? String else { return }
    switch type {
    case "say":
        let accepted = overlay?.say(data) ?? false
        if let id = data["id"] as? String {
            if let panel = overlay, panel.visible && panel.message.isVisible {
                panel.message.displayIfNeeded()
            }
            var status = overlay?.presentation() ?? Payload()
            status["type"] = "said"
            status["id"] = id
            status["ok"] = accepted && (status["page"] as? Int ?? 0) > 0
            emit(status)
        }
    case "permission":
        if let overlay { overlay.ask(data) }
        else { headlessGate.request(data, visible: false) }
    case "permissionEnd":
        if let id = data["id"] as? String, let overlay {
            overlay.gate.end(id)
            overlay.layout()
        }
    case "status":
        if let overlay { overlay.update(data) }
        else { headlessBusy = data["busy"] as? Bool == true }
    case "show", "toggle", "hide":
        let visible = type == "toggle" ? !(overlay?.visible ?? headlessVisible) : type == "show"
        if let overlay {
            if visible { overlay.show() } else { overlay.hide() }
        } else {
            if !visible && headlessBusy {
                headlessBusy = false
                emit(["type":"stop"])
            }
            headlessVisible = visible
            emit(["type":"visibility","visible":visible])
        }
    case "avoid":
        let ok = overlay?.avoid(data) ?? false
        if let id = data["id"] { emit(["type":"avoided", "id":id, "ok":ok]) }
    case "mark":
        let ok = overlay?.applyMark(data, snapshot:frontPayload(id:"", readWindows:overlay != nil,
                                     markedWindowId:data["windowId"] as? String)) ?? false
        if let id = data["id"] {
            var status = overlay?.markReceipt(ok) ?? ["ok":false, "count":0]
            status["type"] = "marked"
            status["id"] = id
            emit(status)
        }
    case "front": emit(frontPayload(id: data["id"] as? String ?? "", readWindows: overlay != nil,
                                    focus: data["focus"] as? Payload))
    case "clear":
        if let group = data["group"] as? String, group != overlay?.markGroup { return }
        overlay?.clear()
    case "quit": overlay?.gate.dismiss(); overlay?.invalidateMarks("quit"); exit(0)
    default: break
    }
}

#if PREVIEW
runPreview()
#else
if CommandLine.arguments.contains("--self-test") {
    selfTest()
} else if CommandLine.arguments.contains("--headless") {
    emit(["type":"ready"])
    while let line = readLine() {
        if let data = decode(line) { receive(data, overlay: nil) }
    }
} else {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let overlay = Overlay()
    DispatchQueue.main.async {
        overlay.start()
        emit(["type":"ready"])
        DispatchQueue.global(qos: .userInitiated).async {
            while let line = readLine() {
                guard let data = decode(line) else { continue }
                DispatchQueue.main.async { receive(data, overlay: overlay) }
            }
            DispatchQueue.main.async { exit(0) }
        }
    }
    app.run()
}
#endif
