import AppKit

enum NoteSide: String, CaseIterable {
    case above, below, left, right

    func origin(near r: CGRect, size: CGSize) -> CGPoint {
        let x = r.midX - size.width/2, y = r.midY - size.height/2
        switch self {
        case .above: return CGPoint(x:x, y:r.maxY + 15)
        case .below: return CGPoint(x:x, y:r.minY - size.height - 15)
        case .left: return CGPoint(x:r.minX - size.width - 15, y:y)
        case .right: return CGPoint(x:r.maxX + 15, y:y)
        }
    }

    static func actual(_ r: CGRect, relativeTo t: CGRect) -> NoteSide {
        if r.maxY <= t.minY { return .below }
        if r.minY >= t.maxY { return .above }
        return r.maxX <= t.minX ? .left : .right
    }
}

// Try a requested side first, then nearby alternatives. Keep every target
// and earlier note protected, even if this one belongs to a different mark.
func beside(_ r: CGRect, size: CGSize, side: NoteSide?, in area: CGRect,
            avoiding reserved: [CGRect]) -> CGRect? {
    guard size.width <= area.width, size.height <= area.height else { return nil }
    var order: [NoteSide] = [.below, .right, .above, .left]
    if let side { order.removeAll { $0 == side }; order.insert(side, at:0) }
    let candidates = order.map { CGRect(origin:$0.origin(near:r, size:size), size:size).inside(area) }
    func fits(_ frame: CGRect) -> Bool { !reserved.contains { $0.intersects(frame) } }
    if let choice = candidates.first(where: fits) { return choice }
    let nearest = freeFrame(candidates[0], in:area, avoiding:reserved)
    guard fits(nearest) else { return nil }
    return nearest
}

enum BubblePlacement {
    case auto, bar, target(Int, NoteSide?), screen(CGPoint, String?)
    static let presets: [String:CGPoint] = [
        "top_left":.init(x:0,y:0), "top_center":.init(x:0.5,y:0), "top_right":.init(x:1,y:0),
        "center_left":.init(x:0,y:0.5), "center":.init(x:0.5,y:0.5), "center_right":.init(x:1,y:0.5),
        "bottom_left":.init(x:0,y:1), "bottom_center":.init(x:0.5,y:1), "bottom_right":.init(x:1,y:1)
    ]
    init?(_ data: Payload) {
        guard ["position","point","mark"].filter({data[$0] != nil}).count <= 1 else { return nil }
        if data["mark"] != nil {
            guard let n = data["mark"] as? Int, (1...32).contains(n) else { return nil }
            let side = (data["side"] as? String).flatMap(NoteSide.init)
            guard data["side"] == nil || side != nil else { return nil }
            self = .target(n-1, side)
            return
        }
        guard data["side"] == nil else { return nil }
        if data["point"] != nil {
            guard let xy = data["point"] as? [Int], xy.count == 2,
                  xy.allSatisfy({ (0...999).contains($0) }) else { return nil }
            self = .screen(CGPoint(x:CGFloat(xy[0])/1000, y:CGFloat(xy[1])/1000), nil)
        } else if data["position"] != nil {
            guard let name = data["position"] as? String else { return nil }
            if name == "bar" { self = .bar; return }
            guard let point = Self.presets[name] else { return nil }
            self = .screen(point, name)
        } else { self = .auto }
    }

    // Presets align to the usable edges. For an arbitrary point, center the
    // actual bubble body (the extra 24 points are a separate history button).
    static func requested(_ unit: CGPoint, preset: Bool, size: CGSize, in area: CGRect) -> CGRect {
        let w = size.width - 24
        let x = area.minX + unit.x * area.width - w * (preset ? unit.x : 0.5)
        let y = area.maxY - unit.y * area.height - size.height * (preset ? 1-unit.y : 0.5)
        return CGRect(origin:CGPoint(x:x, y:y),size:size)
    }

    static func point(_ body: CGRect, in area: CGRect) -> [Int] {
        func unit(_ value: CGFloat) -> Int { max(0, min(999, Int((value*1000).rounded()))) }
        return [unit((body.midX-area.minX)/area.width), unit((area.maxY-body.midY)/area.height)]
    }
}
