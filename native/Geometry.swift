import AppKit

typealias Payload = [String: Any]

extension CGRect {
    var fields: Payload { ["x": Double(minX), "y": Double(minY), "width": Double(width), "height": Double(height)] }
    var center: CGPoint { CGPoint(x: midX, y: midY) }

    func inside(_ area: CGRect) -> CGRect {
        let w = min(width, area.width), h = min(height, area.height)
        return CGRect(x: min(max(minX, area.minX), area.maxX - w),
                      y: min(max(minY, area.minY), area.maxY - h), width: w, height: h)
    }

    func near(_ other: CGRect, tolerance: CGFloat = 1) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance &&
        abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
}

func rectangle(_ data: Any?) -> CGRect? {
    guard let data = data as? Payload, let x = data["x"] as? Double, let y = data["y"] as? Double,
          let w = data["width"] as? Double, let h = data["height"] as? Double,
          abs(x) < 200000, abs(y) < 200000, w > 0, w < 200000, h > 0, h < 200000 else { return nil }
    return CGRect(x: x, y: y, width: w, height: h)
}

// CGWindow positions and CUA coordinates are in logical points with global y increasing down.
// AppKit uses the bottom-left corner of the primary display, even for screens above it.
struct Mark {
    enum Shape: String, CaseIterable {
        case circle, rect, arrow, label, underline, highlight, strike, line, check, cross, path
        case doubleUnderline = "double_underline", wavyUnderline = "wavy_underline"
        var title: String {
            switch self {
            case .circle: return "圆圈"
            case .rect: return "矩形框"
            case .arrow: return "箭头"
            case .label: return "文字"
            case .underline: return "下划线"
            case .doubleUnderline: return "双下划线"
            case .wavyUnderline: return "波浪线"
            case .strike: return "删除线"
            case .highlight: return "高亮"
            case .line: return "直线"
            case .check: return "对勾"
            case .cross: return "叉号"
            case .path: return "自由折线"
            }
        }
        var isUnderline: Bool { self == .underline || self == .doubleUnderline || self == .wavyUnderline }
    }
    var window: CGRect
    let id: String
    let shape: Shape
    let box: [Double]
    let points: [[Double]]
    let text: String
    let side: NoteSide?
    let color: String
    let background: String?

    static func hex(_ value: Any?, fallback: String) -> String? {
        guard let value else { return fallback }
        guard let s = value as? String, s.utf8.count == 7, s.first == "#", s.dropFirst().allSatisfy({ $0.isHexDigit && $0.isASCII }) else { return nil }
        return s.uppercased()
    }

    init?(_ data: Payload) {
        guard let size = rectangle(data["bounds"]), let id = data["windowId"] as? String, !id.isEmpty,
              let raw = data["shape"] as? String, let shape = Shape(rawValue: raw),
              let color = Self.hex(data["color"], fallback:shape == .label ? "#FFFFFF" : shape == .highlight ? "#FFD43B" : "#1A6BFF"),
              shape == .label || data["background"] == nil else { return nil }
        if shape == .label {
            guard let bg = Self.hex(data["background"], fallback:"#16181D") else { return nil }
            background = bg
        } else { background = nil }
        let title = data["text"] as? String ?? ""
        side = (data["side"] as? String).flatMap(NoteSide.init)
        if data["side"] != nil && (side == nil || title.isEmpty) { return nil }
        guard title.utf16.count <= 80, shape != .label || !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return nil }
        func valid(_ v: Double) -> Bool { v >= 0 && v <= 999 && v.rounded() == v }
        if shape == .path {
            guard data["box"] == nil, let path = data["points"] as? [[Double]], (2...64).contains(path.count),
                  path.allSatisfy({ $0.count == 2 && $0.allSatisfy(valid) }),
                  path.dropFirst().contains(where: { $0 != path[0] }) else { return nil }
            let xs = path.map { $0[0] }, ys = path.map { $0[1] }
            box = [xs.min()!, ys.min()!, xs.max()!, ys.max()!]
            points = path
        } else {
            guard data["points"] == nil, let b = data["box"] as? [Double], b.count == 4,
                  b.allSatisfy(valid) else { return nil }
            if shape == .line || shape == .arrow {
                guard b[0] != b[2] || b[1] != b[3] else { return nil }
            } else if b[0] >= b[2] || b[1] > b[3] || (b[1] == b[3] && !shape.isUnderline) { return nil }
            box = b
            points = []
        }
        self.id = id
        self.window = size
        self.shape = shape
        self.text = title
        self.color = color
    }

    // Only the shape, its actual colours and local geometry are acknowledged.
    // Neither the drawn caption nor window or screen contents are returned.
    var receipt: Payload {
        var data: Payload = ["shape":shape.rawValue, "color":color]
        if let background { data["background"] = background }
        if shape == .path { data["points"] = points } else { data["box"] = box }
        return data
    }

    func point(_ x: Double, _ y: Double, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: window.minX + x * window.width / 1000,
                y: primaryHeight - window.minY - y * window.height / 1000)
    }
    func point(_ i: Int, primaryHeight: CGFloat) -> CGPoint {
        point(box[i], box[i+1], primaryHeight: primaryHeight)
    }
    func target(_ primaryHeight: CGFloat) -> CGRect {
        let a = point(0, primaryHeight: primaryHeight), b = point(2, primaryHeight: primaryHeight)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
                      width: max(1, abs(a.x - b.x)), height: max(1, abs(a.y - b.y)))
    }
}

func placeBubble(size: CGSize, anchor: CGRect, safe: CGRect, avoid: CGRect?) -> CGRect {
    let w = size.width, h = size.height, gap: CGFloat = 13
    let right = anchor.maxX + gap, left = anchor.minX - w - gap
    let aligned = anchor.maxY - h, middle = anchor.midY - h / 2, center = anchor.midX - w / 2
    let y = avoid == nil ? min(middle, aligned + 5) : middle
    let sides = [CGPoint(x: right, y: y), CGPoint(x: left, y: y)]
    let vertical = [CGPoint(x: center, y: anchor.minY - h - gap),
                    CGPoint(x: center, y: anchor.maxY + gap)]
    // Small targets usually sit in a row of adjacent toolbar or menu items.
    let toolbar = avoid != nil && anchor.width < 190 && anchor.height < 64
    let locations = (toolbar ? vertical + sides : sides + vertical)
        + [CGPoint(x: right, y: aligned), CGPoint(x: left, y: aligned)]
    let frames = locations.map { CGRect(origin: $0, size: size).inside(safe) }
    return frames.first { f in
        !f.intersects(anchor.insetBy(dx: -5, dy: -5)) && !(avoid?.intersects(f) ?? false)
    } ?? frames.min { lhs, rhs in
        func collision(_ r: CGRect) -> CGFloat {
            let a = r.intersection(anchor), b = r.intersection(avoid ?? .null)
            return a.width * a.height + b.width * b.height * 4
        }
        return collision(lhs) < collision(rhs)
    }!
}

struct FrontWindow {
    let id: String
    let bounds: CGRect
    let layer: Int
    let name: String?
    var payload: Payload { ["windowId": id, "bounds": bounds.fields] }
}

// Same-process windows, in their original front-to-back order. macOS may put
// WindowSharingSessionButton immediately before its owner on layer zero.
// Never search past a dialog or promote the largest window in the list.
func selectFrontWindow(_ windows: [FrontWindow], focusedWindowId: String? = nil) -> FrontWindow? {
    guard let i = windows.firstIndex(where: { $0.layer == 0 }) else { return windows.first }
    let top = windows[i]
    guard i + 1 < windows.count, windows[i + 1].layer == 0 else { return top }
    let parent = windows[i + 1]
    let button = top.bounds, frame = parent.bounds
    let dx = button.minX - frame.minX, dy = button.minY - frame.minY
    guard frame.width >= 240, frame.height >= 120, frame.contains(button) else { return top }
    guard focusedWindowId != top.id,
          ["", "Window", "WindowSharingSessionButton"].contains(top.name ?? "") else { return top }
    // A conventional control can be recognized without an external hint.
    // A different inset requires the official focus to identify this exact
    // adjacent owner. Never search further down the stack for a matching ID.
    let standard = abs(button.width - 66) <= 1 && abs(button.height - 20) <= 1
        && abs(dx - 6) <= 1 && abs(dy - 6) <= 1
    let confirmed = focusedWindowId == parent.id && dx <= 32 && dy <= 20
        && abs(button.width - 66) <= 0.5 && abs(button.height - 20) <= 0.5
    guard standard || confirmed else { return top }
    return parent
}

func focusHint(_ focus: Payload?, pid: Int) -> String? {
    guard pid > 0, let focus, let given = focus["pid"] as? NSNumber,
          CFGetTypeID(given) != CFBooleanGetTypeID(), given.doubleValue == Double(pid),
          let id = focus["windowId"] as? String, !id.isEmpty else { return nil }
    return id
}

func windowSelectionPayload(_ windows: [FrontWindow], focusedWindowId: String? = nil) -> Payload {
    var result: Payload = ["windows": windows.map(\.payload)]
    guard let selected = selectFrontWindow(windows, focusedWindowId: focusedWindowId) else { return result }
    result["windowId"] = selected.id
    result["bounds"] = selected.bounds.fields
    // The selector advances past the first normal window only when it has
    // positively identified its title-bar control, never for an elevated panel.
    if let first = windows.first(where: { $0.layer == 0 }), first.id != selected.id {
        result["sharingIndicatorId"] = first.id
    }
    return result
}

func frontPayload(id: String, readWindows: Bool, focus: Payload? = nil,
                  markedWindowId: String? = nil) -> Payload {
    var result: Payload = ["type": "front", "id": id, "pid": 0, "bundleId": "", "name": "",
                           "windowId": "", "bounds": NSNull(), "windows": [Payload]()]
    guard readWindows, let app = NSWorkspace.shared.frontmostApplication,
          app.processIdentifier != getpid() else { return result }
    let pid = app.processIdentifier
    result["pid"] = Int(pid)
    result["bundleId"] = app.bundleIdentifier ?? ""
    result["name"] = app.localizedName ?? ""
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                kCGNullWindowID) as? [Payload] else { return result }
    var windows: [FrontWindow] = []
    for item in list {
        guard item[kCGWindowOwnerPID as String] as? Int == Int(pid),
              let layer = item[kCGWindowLayer as String] as? Int, layer >= 0, layer <= 101,
              let number = item[kCGWindowNumber as String] as? Int,
              (item[kCGWindowAlpha as String] as? Double ?? 1) > 0.02,
              let raw = item[kCGWindowBounds as String] as? Payload,
              let r = CGRect(dictionaryRepresentation: raw as CFDictionary), r.width >= 4, r.height >= 4 else { continue }
        windows.append(FrontWindow(id: String(number), bounds: r, layer: layer,
                                   name: item[kCGWindowName as String] as? String))
    }
    // Retain the control as an occluder. Never send window titles to the host.
    let hint = markedWindowId ?? focusHint(focus, pid: Int(pid))
    result.merge(windowSelectionPayload(windows, focusedWindowId: hint)) { _, value in value }
    return result
}

func matchingWindow(_ mark: Mark, snapshot: Payload) -> CGRect? {
    guard let windows = snapshot["windows"] as? [Payload],
          let i = windows.firstIndex(where: { $0["windowId"] as? String == mark.id }),
          let frame = rectangle(windows[i]["bounds"]) else { return nil }
    var moved = mark
    moved.window = frame
    let target = moved.target(0)
    for row in windows.prefix(i) {
        guard let r = rectangle(row["bounds"]) else { continue }
        let cover = CGRect(x: r.minX, y: -r.maxY, width: r.width, height: r.height)
        if cover.contains(target.center) { return nil }
    }
    return frame
}

#if FRONT_WINDOW_TESTS
// Offline: swiftc -parse-as-library -D FRONT_WINDOW_TESTS Geometry.swift -o /tmp/front-test
@main enum FrontWindowTests {
    static func main() {
        let frame = CGRect(x: 386, y: 244, width: 740, height: 440)
        let parent = FrontWindow(id: "parent", bounds: frame, layer: 0, name: nil)
        let box = CGRect(x: 392, y: 250, width: 66, height: 20)
        func small(_ r: CGRect, _ name: String? = nil, _ layer: Int = 0) -> FrontWindow {
            FrontWindow(id: "small", bounds: r, layer: layer, name: name)
        }
        let button = small(box, "WindowSharingSessionButton")
        let popup = small(CGRect(x: 460, y: 276, width: 160, height: 90))
        let rows = [button, parent]
        precondition(selectFrontWindow(rows)?.id == "parent")
        precondition(selectFrontWindow([small(box, "Window"), parent])?.id == "parent")
        precondition(selectFrontWindow([small(box.offsetBy(dx: 0, dy: 10), "Window"), parent])?.id == "small")
        precondition(selectFrontWindow([small(box), parent])?.id == "parent")
        precondition(selectFrontWindow([small(box, "Find"), parent])?.id == "small")
        precondition(selectFrontWindow([small(box.offsetBy(dx: 80, dy: 0)), parent])?.id == "small")
        precondition(selectFrontWindow([small(box.offsetBy(dx: 0, dy: 120)), parent])?.id == "small")
        precondition(selectFrontWindow([small(box.insetBy(dx: -12, dy: -4)), parent])?.id == "small")
        precondition(selectFrontWindow([popup, parent])?.id == "small")
        precondition(selectFrontWindow([button, popup, parent])?.id == "small")
        precondition(selectFrontWindow([button, small(box, nil, 3), parent])?.id == "small")
        precondition(selectFrontWindow([button])?.id == "small")
        precondition(selectFrontWindow([]) == nil)
        let snapshot: Payload = ["windows": rows.map(\.payload)]
        func match(_ coords: [Double]) -> CGRect? {
            let mark = Mark(["windowId":"parent", "bounds":frame.fields, "shape":"rect", "box":coords])!
            return matchingWindow(mark, snapshot: snapshot)
        }
        precondition(match([15, 20, 40, 40]) == nil)
        precondition(match([400, 400, 600, 600]) == frame)
        let owner = FrontWindow(id: "3087", bounds: CGRect(x: 0, y: 33, width: 1512, height: 865),
                                layer: 0, name: nil)
        let inset = CGRect(x: 17, y: 43, width: 66, height: 20)
        let hint: Payload = ["pid": 567, "windowId": owner.id]
        let valid = focusHint(hint, pid: 567)
        precondition(valid == owner.id)
        precondition(focusHint(hint, pid: 568) == nil)
        precondition(focusHint(nil, pid: 567) == nil)
        precondition(focusHint(["pid":true,"windowId":owner.id], pid: 1) == nil)
        precondition(focusHint(["pid":"567","windowId":owner.id], pid: 567) == nil)
        precondition(focusHint(["pid":567,"windowId":""], pid: 567) == nil)
        precondition(selectFrontWindow(rows, focusedWindowId: "small")?.id == "small")
        precondition(selectFrontWindow(rows, focusedWindowId: "unknown")?.id == "parent")
        for name: String? in [nil, "", "Window", "WindowSharingSessionButton"] {
            let control = FrontWindow(id: "3179", bounds: inset, layer: 0, name: name)
            let pair = [control, owner]
            precondition(selectFrontWindow(pair, focusedWindowId: valid)?.id == owner.id)
            precondition(selectFrontWindow(pair)?.id == control.id)
            precondition(selectFrontWindow(pair, focusedWindowId: focusHint(hint,pid: 568))?.id == control.id)
            precondition(selectFrontWindow(pair, focusedWindowId: control.id)?.id == control.id)
            precondition(selectFrontWindow(pair, focusedWindowId: "other")?.id == control.id)
            precondition(selectFrontWindow([control, popup, owner], focusedWindowId: valid)?.id == control.id)
            for legal in [inset.offsetBy(dx: 5, dy: 2), inset.offsetBy(dx: -7, dy: -1)] {
                precondition(selectFrontWindow([small(legal,name),owner],focusedWindowId:valid)?.id == owner.id)
                precondition(selectFrontWindow([small(legal,name),owner])?.id == "small")
            }
            for wrong in [inset.offsetBy(dx: 80, dy: 0), inset.offsetBy(dx: 0, dy: 35),
                          inset.insetBy(dx: 1, dy: 1)] {
                precondition(selectFrontWindow([small(wrong,name),owner],focusedWindowId:valid)?.id == "small")
            }
            let visible = windowSelectionPayload(pair, focusedWindowId: valid)
            precondition(visible["sharingIndicatorId"] as? String == control.id)
            precondition(visible["windowId"] as? String == owner.id)
            precondition((visible["windows"] as? [Payload])?.count == 2)
            precondition(windowSelectionPayload(pair)["sharingIndicatorId"] == nil)
            precondition(windowSelectionPayload([popup,owner],focusedWindowId:valid)["sharingIndicatorId"] == nil)
            let elevated = small(inset, nil, 3)
            precondition(windowSelectionPayload([elevated,owner],focusedWindowId:valid)["sharingIndicatorId"] == nil)
            precondition(windowSelectionPayload([elevated]+pair,focusedWindowId:valid)["sharingIndicatorId"] as? String == control.id)
            func hit(_ coords: [Double]) -> CGRect? {
                let mark = Mark(["windowId":owner.id, "bounds":owner.bounds.fields, "shape":"rect", "box":coords])!
                return matchingWindow(mark, snapshot: visible)
            }
            precondition(hit([15, 18, 40, 26]) == nil)
            precondition(hit([100, 100, 150, 150]) == owner.bounds)
        }
        precondition(selectFrontWindow([small(inset, "Find"),owner],focusedWindowId:valid)?.id == "small")
        print("Front-window selection and retained occlusion checks passed")
    }
}
#endif
