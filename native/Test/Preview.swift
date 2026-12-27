import AppKit
// Compile with -D PREVIEW. No screen sampling or CUA. Optional receipt tests use transparent mark panels.
func runPreview() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let overlay = Overlay()
    let display = overlay.screen(.zero)!
    let bar = CGRect(x: display.midX - 145, y: display.maxY - 84, width: 290, height: 44)
    overlay.bindControls()
    precondition(!overlay.visible)
    receive(["type":"show"], overlay: overlay)
    precondition(overlay.visible)
    receive(["type":"toggle"], overlay: overlay)
    precondition(!overlay.visible)
    receive(["type":"toggle"], overlay: overlay)
    precondition(overlay.visible)
    overlay.location = CGPoint(x: bar.midX, y: bar.maxY)
    func render(_ path: String, panels: [FloatPanel], target: CGRect? = nil, crop: CGRect? = nil, multi: Bool = false) {
        let viewport = crop ?? CGRect(x: bar.midX - 360, y: bar.maxY - (target == nil ? 96 : 260),
                                     width: 720, height: target == nil ? 148 : 312)
        let scale = multi ? 1 : 2
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(viewport.width) * scale,
            pixelsHigh: Int(viewport.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        image.size = viewport.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        let outer = CGRect(origin: .zero, size: viewport.size)
        NSGradient(starting: NSColor(srgbRed: 0.91, green: 0.93, blue: 0.96, alpha: 1),
                   ending: NSColor(srgbRed: 0.96, green: 0.97, blue: 0.99, alpha: 1))!.draw(in: outer, angle: -65)
        if multi {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current!.cgContext.translateBy(x:(outer.width-1280)/2, y:(outer.height-820)/2)
            drawSampleWorkspace()
            NSGraphicsContext.restoreGraphicsState()
        }
        if let target {
            let center = target.offsetBy(dx: -viewport.minX, dy: -viewport.minY)
            let strip = CGRect(x: 42, y: center.midY - 28, width: 636, height: 56)
            NSColor.white.setFill()
            NSBezierPath(roundedRect: strip, xRadius: 14, yRadius: 14).fill()
            for (i, title) in ["开始", "插入", "页面布局", "公式", "数据", "审阅", "视图"].enumerated() {
                let text = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: ink])
                text.draw(at: CGPoint(x: center.midX + CGFloat(i-1)*88 - text.size().width/2, y: center.midY - text.size().height/2))
            }
        }
        for panel in panels {
            precondition(!panel.isVisible)
            let view = panel.contentView!
            view.layoutSubtreeIfNeeded()
            let rect = panel.frame.offsetBy(dx: -viewport.minX, dy: -viewport.minY)
            if panel === overlay.input || panel === overlay.message {
                NSGraphicsContext.saveGraphicsState()
                let shadow = NSShadow()
                shadow.shadowOffset = NSSize(width: 0, height: -4)
                shadow.shadowBlurRadius = 9
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.17)
                shadow.set()
                (panel === overlay.message ? ink : NSColor.white).setFill()
                if panel === overlay.input {
                    for child in [overlay.capsule, overlay.permissionCard] as [NSView] where !child.isHidden {
                        let area = child.frame.offsetBy(dx: rect.minX, dy: rect.minY)
                        let radius: CGFloat = child === overlay.capsule ? 22 : 19
                        NSBezierPath(roundedRect: area, xRadius: radius, yRadius: radius).fill()
                    }
                } else {
                    NSBezierPath(roundedRect: rect, xRadius: 18, yRadius: 18).fill()
                }
                NSGraphicsContext.restoreGraphicsState()
            }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current!.cgContext.translateBy(x: rect.minX, y: rect.minY)
            if panel === overlay.input || panel === overlay.history || panel === overlay.pageControls || view.isFlipped {
                view.displayIgnoringOpacity(view.bounds, in: NSGraphicsContext.current!)
            } else {
                view.draw(view.bounds)
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        NSGraphicsContext.restoreGraphicsState()
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true).appendingPathComponent(path + ".png")
        try! image.representation(using: .png, properties: [:])!.write(to: output)
    }
    overlay.say(["text":"Hi!", "final":true])
    precondition(!overlay.input.frame.intersects(overlay.message.frame))
    render("reply", panels:[overlay.input, overlay.message, overlay.history])
    let field = overlay.capsule.editor
    let implicitRange = NSRange(location: NSNotFound, length: 0)
    let originalAction = overlay.capsule.action
    var keystrokes: [String] = []
    overlay.capsule.action = { if $0 != "resize" { keystrokes.append($0) } }
    precondition(field.placeholderVisible)
    field.setMarkedText("ni hao", selectedRange: NSRange(location: 6, length: 0), replacementRange: implicitRange)
    precondition(field.hasMarkedText() && !field.placeholderVisible && !field.canSubmit)
    render("ime", panels:[overlay.input])
    field.insertNewline(nil)
    precondition(keystrokes.isEmpty)
    field.cancelOperation(nil)
    precondition(!field.hasMarkedText() && field.string.isEmpty && field.placeholderVisible && keystrokes.isEmpty)
    field.setMarkedText("nihao", selectedRange: NSRange(location: 5, length: 0), replacementRange: implicitRange)
    field.insertText("你好", replacementRange: implicitRange)
    precondition(field.canSubmit && !field.hasMarkedText() && field.string == "你好")
    field.insertNewline(nil)
    precondition(keystrokes == ["submit"])
    field.string = ""
    keystrokes.removeAll()
    overlay.update(["busy":true, "text":"正在查找…"])
    precondition(overlay.capsule.busy && overlay.message.ignoresMouseEvents)
    precondition(!overlay.history.ignoresMouseEvents && !overlay.input.ignoresMouseEvents)
    precondition(overlay.caption.isEmpty && field.hint.isEmpty)
    render("busy", panels:[overlay.input])
    overlay.say(["text":"普通助手回复", "final":false])
    precondition(overlay.caption.isEmpty)
    overlay.say(["text":"我来找一下。", "final":true])
    precondition(overlay.capsule.busy && overlay.caption == "我来找一下。")
    precondition(overlay.reply.storage.string == overlay.caption)
    overlay.update(["busy":true, "text":"不展示的内部进度"])
    precondition(overlay.caption == "我来找一下。")
    field.insertText("换成红色", replacementRange: implicitRange)
    field.setMarkedText("ba", selectedRange: NSRange(location: 2, length: 0), replacementRange: implicitRange)
    precondition(!field.placeholderVisible && !field.canSubmit)
    field.cancelOperation(nil)
    precondition(keystrokes.isEmpty && overlay.capsule.busy && field.string == "换成红色")
    render("steer", panels:[overlay.input, overlay.message, overlay.history])
    field.insertNewline(nil)
    precondition(keystrokes == ["submit"])
    overlay.capsule.action = originalAction
    field.string = ""
    overlay.capsule.refresh()
    let request: Payload = ["type":"permission","id":"a","kind":"app","title":"允许操作「WPS Office」吗？",
        "detail":"仅本次会话。允许 Harness 启动、读取、截图并操作此应用。","allow":"本会话允许","deny":"拒绝"]
    let second: Payload = ["type":"permission","id":"b","kind":"system","title":"允许智能体直接控制你的键盘和鼠标吗？",
        "detail":"允许后，智能体可直接输入按键、移动和点击鼠标，可能会打断你当前的操作。授权仅在当前会话内有效，关闭会话或重启 DeepSeek Harness 后自动失效。","allow":"本会话允许","deny":"拒绝"]
    let permissions = [overlay.input]
    let approvalCrop = CGRect(x: bar.midX - 292, y: bar.maxY - 319, width: 584, height: 359)
    var decisions: [String] = []
    overlay.gate.report = { id, choice in decisions.append(id + "-" + choice.rawValue) }
    receive(request, overlay: overlay)
    precondition(overlay.permissionCard.window === overlay.input && field.window === overlay.input)
    precondition(!overlay.input.isKeyWindow && !overlay.input.canBecomeMain)
    precondition(overlay.input.styleMask.contains(.nonactivatingPanel) && overlay.input.defaultButtonCell == nil)
    precondition(!overlay.permissionCard.frame.intersects(overlay.capsule.frame))
    precondition(!overlay.permissionCard.isHidden && overlay.barFrame == bar)
    precondition(overlay.input.contentView!.bounds.contains(overlay.permissionCard.frame))
    let groups = overlay.input.accessibilityChildren() as? [NSView]
    precondition(groups?.first === overlay.permissionCard && groups?.last === overlay.capsule)
    precondition((overlay.input.accessibilityChildrenInNavigationOrder()?.first as? NSView) === overlay.permissionCard)
    let barControls = overlay.capsule.accessibilityChildren() as! [NSView]
    precondition(barControls[0] === field && barControls[1].accessibilityLabel() == "停止")
    let controls = overlay.permissionCard.accessibilityChildren() as! [NSView]
    precondition(controls.count == 4 && controls[0].accessibilityLabel() == request["title"] as? String)
    precondition(controls[1].accessibilityLabel() == request["detail"] as? String)
    precondition(controls[2].accessibilityLabel() == "拒绝" && controls[3].accessibilityLabel() == "本会话允许")
    precondition(controls[2].acceptsFirstResponder && controls[3].acceptsFirstResponder)
    precondition(!controls[3].accessibilityPerformPress())
    precondition(overlay.input.makeFirstResponder(field))
    field.insertTab(nil)
    precondition(overlay.input.firstResponder === controls[2])
    precondition(overlay.input.makeFirstResponder(field))
    field.insertBacktab(nil)
    precondition(overlay.input.firstResponder === controls[3])
    let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
        isARepeat: false, keyCode: 36)!
    controls[3].keyDown(with: enter)
    precondition(decisions.isEmpty)
    precondition(overlay.input.makeFirstResponder(field))
    precondition(overlay.gate.pending?.id == "a" && decisions.isEmpty)
    precondition(!overlay.avoid(["bounds":bar.fields]))
    field.insertNewline(nil)
    precondition(decisions.isEmpty && overlay.gate.pending?.id == "a")
    render("permission", panels:permissions, crop:approvalCrop)
    field.insertText("草稿保留", replacementRange: implicitRange)
    let selection = field.selectedRange()
    let responder = overlay.input.firstResponder
    overlay.layout()
    precondition(field.string == "草稿保留" && selection == field.selectedRange())
    precondition(overlay.input.firstResponder === responder)
    receive(["type":"decision","id":"a","choice":"allow"], overlay: overlay)
    precondition(decisions.isEmpty)
    receive(request, overlay: overlay)
    receive(["type":"permissionEnd","id":"z"], overlay: overlay)
    precondition(decisions.isEmpty && overlay.gate.pending?.id == "a")
    receive(second, overlay: overlay)
    precondition(approvalCrop.contains(overlay.input.frame.insetBy(dx: -10, dy: -10)))
    render("system", panels:permissions, crop:approvalCrop)
    precondition(decisions == ["a-dismiss"] && overlay.gate.pending?.id == "b")
    overlay.gate.resolve("a", .allow)
    receive(["type":"permissionEnd","id":"b"], overlay: overlay)
    precondition(overlay.permissionCard.isHidden && overlay.input.frame == bar)
    precondition(overlay.input.accessibilityChildren()?.count == 1 && field.string == "草稿保留")
    field.string = ""
    overlay.capsule.refresh()
    overlay.gate.resolve("b", .allow)
    receive(second, overlay: overlay)
    precondition(decisions == ["a-dismiss"] && overlay.gate.pending == nil)
    var third = request
    third["id"] = "c"
    receive(third, overlay: overlay)
    overlay.gate.resolve("c", .deny)
    overlay.gate.resolve("c", .allow)
    precondition(decisions == ["a-dismiss", "c-deny"])
    third["id"] = "d"
    receive(third, overlay: overlay)
    overlay.gate.resolve("d", .allow)
    overlay.gate.resolve("d", .allow)
    precondition(decisions == ["a-dismiss", "c-deny", "d-allow"])
    third["id"] = "e"
    receive(third, overlay: overlay)
    receive(["type":"hide"], overlay: overlay)
    overlay.gate.resolve("e", .allow)
    third["id"] = "hidden"
    receive(third, overlay: overlay)
    precondition(decisions.suffix(2) == ["e-dismiss", "hidden-dismiss"])
    receive(["type":"show"], overlay: overlay)
    overlay.location = CGPoint(x: bar.midX, y: bar.maxY)
    overlay.update(["busy":true, "text":"正在查找…"])
    third["id"] = "cancel"
    receive(third, overlay: overlay)
    overlay.update(["busy":false, "text":""])
    overlay.gate.resolve("cancel", .allow)
    precondition(decisions.last == "cancel-dismiss" && overlay.gate.pending == nil)
    third["id"] = "control"
    third["kind"] = "unsupported"
    receive(third, overlay: overlay)
    precondition(decisions.last == "control-dismiss" && overlay.gate.pending == nil)
    overlay.update(["busy":true, "text":"正在查找…"])
    let global = CGRect(x: bar.minX, y: overlay.primaryHeight - bar.maxY, width: bar.width, height: bar.height)
    overlay.say(["text":"准备点击", "final":true])
    precondition(overlay.avoid(["bounds":global.fields]))
    precondition(!overlay.input.frame.intersects(bar) && overlay.caption.isEmpty && overlay.capsule.busy)
    var duringGesture = second
    duringGesture["id"] = "during-gesture"
    let reserved = overlay.blocked
    receive(duringGesture, overlay: overlay)
    precondition(overlay.blocked == reserved && !overlay.input.frame.intersects(bar))
    overlay.gate.resolve("during-gesture", .allow)
    receive(["type":"permissionEnd", "id":"during-gesture"], overlay: overlay)
    precondition(overlay.blocked == reserved && !overlay.input.frame.intersects(bar))
    let underneath = CGRect(x: bar.minX, y: global.maxY + 75, width: bar.width, height: 50)
    precondition(overlay.avoid(["bounds":underneath.fields]))
    duringGesture["id"] = "below-bar"
    receive(duringGesture, overlay: overlay)
    precondition(!overlay.permissionCard.isHidden && !overlay.input.frame.intersects(overlay.blocked!))
    receive(["type":"permissionEnd","id":"below-bar"], overlay: overlay)
    precondition(overlay.permissionCard.isHidden && overlay.barFrame == bar)
    precondition(overlay.avoid(["bounds":global.fields]))
    overlay.say(["text":"已选中目标", "final":true])
    precondition(overlay.capsule.busy && overlay.reply.storage.string == "已选中目标")
    precondition(!overlay.message.frame.intersects(bar))
    overlay.update(["busy":false, "text":"不要覆盖刚才的文字"])
    precondition(!overlay.capsule.busy && overlay.caption == "已选中目标")
    overlay.update(["busy":true, "text":"…"])
    precondition(overlay.caption.isEmpty)
    precondition(!overlay.avoid(["bounds": display.fields]))
    overlay.update(["busy":false, "text":""])
    precondition(overlay.blocked == nil && overlay.caption.isEmpty)
    overlay.capsule.editor.string = "查一下怎么插入形状，然后告诉我该点哪里。"
    overlay.capsule.refresh()
    precondition(overlay.capsule.wanted.width == 380)
    overlay.capsule.editor.string = ""
    overlay.capsule.refresh()
    let target = CGRect(x: bar.midX - 209, y: bar.midY - 157, width: 56, height: 30)
    let window = CGRect(x: target.minX, y: overlay.primaryHeight - target.maxY, width: 112, height: 60)
    let marker = Mark(["windowId":"1","shape":"circle","bounds":window.fields,
                       "text":"先点这里","box":[0.0,0.0,500.0,500.0]])!
    overlay.update(["busy":true, "text":"…"])
    overlay.say(["text":"即将标出按钮", "final":true])
    overlay.showMarks([marker], group:nil)
    precondition(overlay.input.accessibilityHelp()?.contains("圆圈") == true)
    precondition(overlay.caption.isEmpty && overlay.notes.count == 1 && overlay.marks[0].text == "先点这里")
    render("guide", panels:[overlay.input, overlay.drawings[0], overlay.notes[0]!], target:target)
    overlay.say(["text":"接着打开形状菜单", "final":true])
    precondition(overlay.mark != nil && overlay.caption == "接着打开形状菜单" && overlay.notes.count == 1)
    overlay.clear()
    precondition(overlay.mark == nil && overlay.caption == "接着打开形状菜单")
    precondition(overlay.input.accessibilityHelp() == nil)
    overlay.showMarks([Mark(["windowId":"1","shape":"rect","bounds":window.fields,
                           "text":"","box":[0.0,0.0,500.0,500.0]])!], group:nil)
    precondition(overlay.caption.isEmpty && overlay.mark != nil)
    overlay.clear()
    precondition(overlay.caption.isEmpty)
    overlay.showMarks([marker], group:nil)
    overlay.update(["busy":false])
    precondition(overlay.notes.count == 1 && overlay.marks[0].text == "先点这里")
    for shape in ["arrow","rect","label"] {
        let box = shape == "arrow" ? [500.0,500.0,0.0,0.0] : [0.0,0.0,500.0,500.0]
        let mark = Mark(["windowId":"1","shape":shape,"bounds":window.fields,
                         "text":"先点这里","box":box])!
        precondition(mark.target(overlay.primaryHeight) == target)
    }
    overlay.clear()
    let windows = [overlay.input, overlay.message, overlay.history]
    let viewport = CGRect(x: 80, y: 40, width: 1280, height: 820)
    let demo = FrontWindow(id:"demo",bounds:viewport, layer:0, name:nil)
    let snapshot: Payload = ["windowId":"demo","windows":[demo.payload]]
    let boxes: [[Double]] = [[33,71,115,106],[686,583,753,618],[34,627,92,660]]
    let entries: [Payload] = boxes.map { ["shape":"circle","box":$0,"text":"单个标记"] }
    var notices: [Payload] = []
    overlay.markNotice = { notices.append($0) }
    let group: Payload = ["windowId":"demo","bounds":viewport.fields,"group":"1"]
    overlay.location = CGPoint(x:viewport.midX,y:viewport.maxY-20)
    overlay.update(["busy":true])
    for (i, row) in entries.enumerated() {
        precondition(overlay.applyMark(group.merging(row) { _, value in value }, snapshot:snapshot))
        precondition(overlay.marks.count == i+1 && overlay.drawings.count == i+1)
        precondition(overlay.notes.count == i+1 && overlay.caption.isEmpty)
        overlay.checkMarks(snapshot, now:ProcessInfo.processInfo.systemUptime)
    }
    var batch = group
    batch["marks"] = entries
    precondition(overlay.applyMark(batch, snapshot:snapshot))
    precondition(overlay.marks.count == 3 && notices.isEmpty)
    precondition(Set(overlay.drawings.map(ObjectIdentifier.init)).count == 3)
    precondition(overlay.input.accessibilityHelp()?.contains("3 个圆圈") == true)
    overlay.markDeadline = 1
    let now = ProcessInfo.processInfo.systemUptime
    overlay.say(["text":"这三个入口都圈出来了。","final":true])
    precondition(overlay.markDeadline >= now + 40)
    overlay.update(["busy":false])
    overlay.update(["busy":true])
    overlay.update(["busy":false])
    overlay.checkMarks(snapshot, now:now+39.99)
    precondition(overlay.marks.count == 3 && overlay.caption == "这三个入口都圈出来了。")
    for (index, panel) in overlay.drawings.enumerated() {
        precondition(panel.ignoresMouseEvents && !panel.canBecomeKey)
        precondition(panel.frame.near(overlay.marks[index].target(overlay.primaryHeight).insetBy(dx:-16,dy:-16), tolerance:1))
        precondition(!panel.frame.intersects(overlay.input.frame) && !panel.frame.intersects(overlay.message.frame))
        precondition(!overlay.drawings.contains { $0 !== panel && $0.frame.intersects(panel.frame) })
    }
    render("multi", panels:overlay.drawings + Array(overlay.notes.values) + windows, crop:viewport, multi:true)
    batch["group"] = "2"
    precondition(overlay.applyMark(batch,snapshot:snapshot) && overlay.drawings.count == 3)
    precondition(notices.count == 1 && notices[0]["group"] as? String == "1")
    receive(["type":"clear","group":"1"],overlay:overlay)
    precondition(overlay.marks.count == 3)
    var excess = batch
    excess["marks"] = Array(repeating:entries[0],count:33)
    precondition(!overlay.applyMark(excess,snapshot:snapshot) && overlay.drawings.count == 3)
    overlay.checkMarks(snapshot, now:overlay.markDeadline)
    precondition(overlay.marks.isEmpty && overlay.drawings.isEmpty && notices.last?["reason"] as? String == "expired")
    precondition(overlay.input.accessibilityHelp() == nil)
    precondition(overlay.applyMark(batch,snapshot:snapshot))
    var moved = snapshot
    moved["windows"] = [FrontWindow(id:"demo",bounds:viewport.offsetBy(dx:10,dy:10),layer:0,name:nil).payload]
    overlay.checkMarks(moved,now:now)
    precondition(overlay.marks.allSatisfy { $0.window.minX == 90 && $0.window.minY == 50 })
    moved["windowId"] = "other"
    overlay.checkMarks(moved,now:now)
    precondition(overlay.drawings.isEmpty && notices.last?["reason"] as? String == "window")
    precondition(overlay.applyMark(batch,snapshot:snapshot))
    overlay.clear("click")
    precondition(overlay.drawings.isEmpty && notices.last?["reason"] as? String == "click")
    precondition(overlay.applyMark(batch,snapshot:snapshot))
    overlay.act("stop")
    precondition(overlay.drawings.isEmpty && notices.last?["reason"] as? String == "stop")
    precondition(overlay.applyMark(batch,snapshot:snapshot))
    overlay.hide()
    precondition(overlay.drawings.isEmpty && notices.last?["reason"] as? String == "hide")
    overlay.show()
    let all: [Payload] = (0..<32).map { i in
        let x = 40.0 + Double(i % 8) * 110, y = 150.0 + Double(i / 8) * 170
        return ["shape":"rect", "box":[x,y,x+45,y+28]]
    }
    batch["marks"] = all
    batch["group"] = "3"
    precondition(overlay.applyMark(batch, snapshot:snapshot) && overlay.drawings.count == 32)
    batch["marks"] = [entries[0]]
    precondition(!overlay.applyMark(batch, snapshot:snapshot) && overlay.drawings.count == 32)
    precondition(overlay.input.accessibilityHelp()?.contains("32 个矩形框") == true)
    overlay.clear("scroll")
    precondition(overlay.drawings.isEmpty && notices.last?["reason"] as? String == "scroll")
    overlay.location = CGPoint(x:bar.midX, y:bar.maxY)
    let tagged = ##"<font color="#1E6FFF">中文</font>也能直接显示颜色。"##
    overlay.say(["text":tagged, "final":true])
    let parsed = overlay.reply.storage
    precondition(parsed.string == "中文也能直接显示颜色。")
    let blue = parsed.attribute(.foregroundColor, at: 0, effectiveRange: nil) as! NSColor
    precondition(abs(blue.redComponent - 30.0/255) < 0.0001 && abs(blue.greenComponent - 111.0/255) < 0.0001)
    precondition(parsed.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? NSColor == .white)
    let literal = "<img src='file:///no-image'><font color='red' style='x'>text</font>"
    precondition(ReplyText.parse(literal, streaming: false).string == literal)
    precondition(ReplyText.parse("你好<fOnT co", streaming: true).string == "你好")
    precondition(ReplyText.parse("<FONT Color='#A2f'>色</FONT>", streaming: false).string == "色")
    render("color", panels:windows, crop:CGRect(x: bar.minX - 40, y: bar.minY - 46, width: 650, height: 136))

    let long = [
        "在 WPS 表格里冻结首行",
        "",
        "1. 先打开需要修改的表格，确认第一行是你需要保留的标题。如果标题前面还有空行，请先整理表格。",
        "",
        "2. 切换到「视图」，找到「冻结窗格」。如果窗口较窄，可以在工具栏右侧的更多菜单里查找。",
        "",
        "3. 打开下拉菜单，选择「冻结首行」。然后向下滚动几行，检查第一行是否仍然显示。👇",
        "",
        "如果需要保留前两行，可以选中第 3 行开头的单元格 A3，再从同一个下拉菜单选择「冻结窗格」。",
        "",
        "还可以同时冻结第一行和第一列。选中 B2 后再冻结窗格，向右滚动检查第一列是否固定。",
        "",
        "想要恢复原来的滚动方式时，在「视图」里选择「取消冻结窗格」就可以了。"
    ].joined(separator: "\n")
    let reply = overlay.reply
    let safe = overlay.safe(display)
    overlay.location = CGPoint(x: display.midX, y: display.maxY)
    reply.prepare(long, maxWidth:374, maxHeight:340, tail:true)
    precondition(reply.pageCount >= 2 && reply.index == reply.pageCount-1)
    overlay.say(["text":long, "final":true])
    precondition(reply.index == 0)
    let crop = CGRect(x: bar.minX - 32, y: display.maxY - 409, width: 770, height: 409)
    var end = 0
    for index in 0..<reply.pageCount {
        precondition(reply.index == index)
        let page = reply.pages[index]
        precondition(page.glyphs.location == end)
        end = NSMaxRange(page.glyphs)
        precondition(reply.naturalSize.height >= page.rect.height + Reply.footer + 20)
        precondition(overlay.message.frame.size == reply.naturalSize)
        precondition(overlay.message.frame.contains(overlay.pageControls.frame))
        precondition(crop.contains(overlay.message.frame.insetBy(dx: -14, dy: -14)))
        for window in windows { precondition(safe.contains(window.frame)) }
        render("long-\(index+1)", panels:windows + [overlay.pageControls], crop:crop)
        overlay.pager.onStep(1)
    }
    precondition(end == reply.manager.numberOfGlyphs)
    overlay.pager.onStep(-1)
    precondition(reply.index == reply.pageCount-2)
    for location in [CGPoint(x: 0, y: 0), CGPoint(x: 1440, y: 40), CGPoint(x: 1440, y: 900)] {
        overlay.location = location
        overlay.layout()
        precondition(!overlay.message.frame.intersects(overlay.input.frame))
        for panel in windows { precondition(safe.contains(panel.frame)) }
    }
    render("edge", panels:windows + [overlay.pageControls], crop:CGRect(x: 670, y: 491, width: 770, height: 409))
    let stress = String(String(repeating: "中英 A 👩🏽‍💻 #é 123\n", count: 3000).prefix(32000))
    overlay.say(["text":stress, "final":true])
    precondition(reply.pageCount > 100)
    var cursor = 0
    for page in reply.pages {
        precondition(page.glyphs.location == cursor)
        precondition(ceil(page.rect.height) + 24 + Reply.footer <= 340)
        cursor = NSMaxRange(page.glyphs)
    }
    precondition(cursor == reply.manager.numberOfGlyphs)
    precondition(reply.storage.string == stress)
    overlay.update(["busy":true, "text":"正在查找…"])
    receive(["type":"toggle"], overlay: overlay)
    precondition(!overlay.visible && !overlay.capsule.busy)
    precondition(!overlay.input.isVisible && !overlay.history.isVisible)
    inkPreview(overlay,gallery:true)
    inkPreview(overlay,gallery:false)
    verifyPlacement(overlay) {
        render("placement", panels:overlay.drawings + Array(overlay.notes.values) + windows, crop:display, multi:true)
    }
    print("Hidden AppKit layout tests passed")
}

// Synthetic 1280 × 820 workspace. There is no screen capture or personal data.
private func drawSampleWorkspace() {
    let gray = NSColor(calibratedWhite:0.42,alpha:1)
    let light = NSColor(calibratedWhite:0.95,alpha:1)
    let cool = NSColor(srgbRed:0.96, green:0.97, blue:0.985, alpha:1)
    let accent = NSColor(srgbRed:0.28, green:0.40, blue:0.61, alpha:1)
    func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ c:NSColor,_ r:CGFloat = 0) {
        c.setFill()
        NSBezierPath(roundedRect:CGRect(x:x,y:820-y-h,width:w,height:h),xRadius:r,yRadius:r).fill()
    }
    func text(_ s:String,_ x:CGFloat,_ y:CGFloat,_ sz:CGFloat = 14,_ c:NSColor = ink,_ bold:Bool = false) {
        let item = NSAttributedString(string:s,attributes:[.font:NSFont.systemFont(ofSize:sz, weight:bold ? .semibold : .regular),.foregroundColor:c])
        item.draw(at:CGPoint(x:x,y:820-y-item.size().height))
    }
    box(0,0,1280,820,cool)
    box(0,0,246,820,.white)
    box(246,0,1,820,light)
    text("演示工作区",52,62,18,ink,true)
    text("工作台",52,132,12,gray,true)
    for (i,title) in ["项目概览","我的任务","团队日历","文件"].enumerated() {
        let y:CGFloat = 176 + CGFloat(i)*44
        if i == 0 { box(36,y-12,178,42,cool,10) }
        text(title,54,y-1,15,i == 0 ? accent : gray,i == 0)
    }
    box(42,395,160,1,light)
    text("快捷入口",52,430,12,gray,true)
    text("收藏夹",52,475,15,gray)
    text("全部任务",52,517,15,ink,true)
    text("归档",52,560,15,gray)
    text("项目概览",300,126,26,ink,true)
    text("本周工作进度",302,171,15,gray)
    for (i,s) in ["已完成","进行中","待处理"].enumerated() {
        let x:CGFloat = 300 + CGFloat(i)*316
        box(x,222,298,116,.white,15)
        text(s,x+24,243,14,gray)
        text(["12","5","3"][i],x+24,272,29,ink,true)
    }
    box(300,365,930,395,.white,15)
    text("任务列表",326,391,18,ink,true)
    for (i,s) in ["插画草稿","配色方案","页面排版","内容校对","交付检查"].enumerated() {
        let y:CGFloat = 483 + CGFloat(i)*55
        box(326,y-18,875,1,light)
        box(333,y,16,16,cool,4)
        text(s,368,y,15)
        text(i < 2 ? "已完成" : "进行中",647,y,14,gray)
        text("查看详情",893,y,14,accent,true)
    }
}
