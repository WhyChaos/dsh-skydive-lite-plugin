import AppKit

// An incoming batch is atomic. Individual entries cannot override the trusted
// window geometry or group. No group means the original replace-one protocol.
struct AnnotationRequest {
    static let limit = 32
    let group: String?
    let entries: [Mark]
    let replace: Bool
    init?(_ data: Payload) {
        group = data["group"] as? String
        replace = data["replace"] as? Bool ?? false
        if data["group"] != nil && (group?.isEmpty != false || (group?.utf8.count ?? 0) > 256) { return nil }
        if let raw = data["marks"] {
            guard let rows = raw as? [Payload], (1...Self.limit).contains(rows.count) else { return nil }
            var parsed: [Mark] = []
            for var row in rows {
                row["bounds"] = data["bounds"]
                row["windowId"] = data["windowId"]
                guard let item = Mark(row) else { return nil }
                parsed.append(item)
            }
            entries = parsed
        } else {
            guard let item = Mark(data) else { return nil }
            entries = [item]
        }
    }

    func combine(with current: [Mark], group prior: String?) -> [Mark]? {
        let ref = entries[0]
        let append = !replace && group != nil && group == prior && current.first?.id == ref.id
            && current.first?.window.size == ref.window.size
        var next = append ? current : []
        for item in entries {
            if let index = next.firstIndex(where: { $0.box == item.box && $0.points == item.points }) {
                next[index] = item
            } else {
                guard next.count < Self.limit else { return nil }
                next.append(item)
            }
        }
        return next
    }
}

// Preserve target coordinates. Only move the editor or caption. Candidate
// origins are the edges of the display and of each protected region.
func freeFrame(_ preferred: CGRect, in safe: CGRect, avoiding targets: [CGRect]) -> CGRect {
    guard targets.contains(where: { $0.intersects(preferred) }) else { return preferred }
    let w = preferred.width, h = preferred.height
    var xs = [preferred.minX, safe.minX, safe.maxX-w]
    var ys = [preferred.minY, safe.minY, safe.maxY-h]
    for t in targets where safe.intersects(t) {
        xs += [t.minX-w-1, t.maxX+1]
        ys += [t.minY-h-1, t.maxY+1]
    }
    var best = preferred, score = CGFloat.infinity
    for x in xs where x >= safe.minX && x+w <= safe.maxX {
        for y in ys where y >= safe.minY && y+h <= safe.maxY {
            let d = hypot(x-preferred.minX, y-preferred.minY)
            if d >= score { continue }
            let f = CGRect(x:x, y:y, width:w, height:h)
            if !targets.contains(where: { $0.intersects(f) }) { best = f; score = d }
        }
    }
    return best
}

extension Overlay {
    func invalidateMarks(_ reason: String, notify: Bool = true) {
        markRevision &+= 1
        timer?.invalidate()
        timer = nil
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        let oldGroup = markGroup
        let hadMarks = !marks.isEmpty
        marks.removeAll()
        markGroup = nil
        markDeadline = 0
        if case .target = placement { resetCaption() }
        for panel in drawings { panel.orderOut(nil) }
        drawings.removeAll()
        for panel in notes.values { panel.orderOut(nil) }
        notes.removeAll()
        input.setAccessibilityHelp(nil)
        if hadMarks && notify {
            markNotice(["type":"marksCleared", "group":oldGroup ?? "", "reason":reason, "count":0])
        }
    }

    func clear(_ reason: String = "clear") {
        invalidateMarks(reason)
        layout()
    }

    func showMarks(_ next: [Mark], group: String?) {
        guard !next.isEmpty else { return }
        let append = group != nil && group == markGroup && mark?.id == next[0].id
        if !append && !marks.isEmpty { invalidateMarks("replaced", notify: group != markGroup) }
        if !append, case .auto = placement { resetCaption() }
        if case .target = placement { resetCaption() }
        blocked = nil
        marks = next
        markGroup = group
        let shape = next[0].shape.title
        let kind = next.allSatisfy { $0.shape == next[0].shape } ? shape : ""
        let announcement = "屏幕上已显示 \(next.count) 个\(kind)标注。"
        input.setAccessibilityHelp(announcement)
        #if !PREVIEW
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested, userInfo: [
            .announcement: announcement, .priority: NSAccessibilityPriorityLevel.medium.rawValue
        ])
        #endif
        markDeadline = ProcessInfo.processInfo.systemUptime + 40
        layout()
    }

    func applyMark(_ data: Payload, snapshot: Payload) -> Bool {
        guard visible, gate.pending == nil, let incoming = AnnotationRequest(data),
              let next = incoming.combine(with: marks, group: markGroup),
              snapshot["windowId"] as? String == next.first?.id,
              let actual = matchingWindow(next[0], snapshot: snapshot),
              actual.near(incoming.entries[0].window) else { return false }
        var live = next
        for index in live.indices {
            live[index].window = actual
            guard matchingWindow(live[index], snapshot: snapshot) != nil,
                  screen(live[index].target(primaryHeight).center) != nil else { return false }
        }
        showMarks(live, group: incoming.group)
        guard marks.count == live.count else { return false }
        #if !PREVIEW
        guard drawings.count == live.count, drawings.allSatisfy({ $0.isVisible }),
              notes.values.allSatisfy({ $0.isVisible }) else { clear("unavailable"); return false }
        if timer == nil {
            let generation = markRevision
            let clock = Timer(timeInterval: 0.22, repeats: true) { [weak self] _ in
                guard let self, self.markRevision == generation else { return }
                self.checkMarks(frontPayload(id:"", readWindows:true, markedWindowId:self.mark?.id),
                                now:ProcessInfo.processInfo.systemUptime)
            }
            timer = clock
            RunLoop.main.add(clock, forMode: .common)
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel]) {
                [weak self] event in
                guard let self, self.markRevision == generation else { return }
                self.clear(event.type == .scrollWheel ? "scroll" : "click")
            }
        }
        #endif
        return true
    }

    func checkMarks(_ snapshot: Payload, now: TimeInterval) {
        guard let first = marks.first else { return }
        guard now < markDeadline else { clear("expired"); return }
        guard visible, snapshot["windowId"] as? String == first.id,
              let current = matchingWindow(first, snapshot:snapshot), current.size == first.window.size else {
            clear("window"); return
        }
        let moved = first.window != current
        for index in marks.indices {
            marks[index].window = current
            guard matchingWindow(marks[index], snapshot:snapshot) != nil,
                  screen(marks[index].target(primaryHeight).center) != nil else { clear("obscured"); return }
        }
        if moved { layout() }
    }

    func drawMarks(targets: [CGRect], avoiding reserved: inout [CGRect]) -> Bool {
        func makePanel() -> FloatPanel {
            let p = FloatPanel(MarkView(frame:.zero), clickThrough:true)
            p.setAccessibilityElement(false)
            return p
        }
        // Lay out the whole batch before ordering any panels in. Text next to
        // a stroke has its own panel and never replaces the main reply.
        var captions: [Int:(CGRect,NoteSide)] = [:]
        for (i,m) in marks.enumerated() where !m.text.isEmpty {
            let target = targets[i]
            let size = MarkView.tagSize(m.text, accent:m.shape != .label)
            guard let display = screen(target.center),
                  let rect = beside(target, size:size, side:m.side, in:safe(display), avoiding:reserved) else { return false }
            captions[i] = (rect, NoteSide.actual(rect, relativeTo:target))
            reserved.append(rect.insetBy(dx:-6,dy:-6))
        }
        while drawings.count > marks.count { drawings.removeLast().orderOut(nil) }
        while drawings.count < marks.count { drawings.append(makePanel()) }
        for i in Array(notes.keys) where captions[i] == nil || marks[i].shape == .label {
            notes.removeValue(forKey:i)?.orderOut(nil)
        }
        for (index, m) in marks.enumerated() {
            func show(_ panel: FloatPanel, _ frame: CGRect, _ side: NoteSide? = nil) {
                let view = panel.contentView as! MarkView
                view.configure(m, origin:frame.origin, primaryHeight:primaryHeight, note:side)
                panel.display(frame)
                view.needsDisplay = true
            }
            if m.shape != .label { show(drawings[index], targets[index].insetBy(dx:-16,dy:-16)) }
            if let (rect,side) = captions[index] {
                if m.shape == .label { show(drawings[index],rect,side) }
                else {
                    let note = notes[index] ?? makePanel()
                    notes[index] = note
                    show(note,rect,side)
                }
            }
        }
        return true
    }
}
