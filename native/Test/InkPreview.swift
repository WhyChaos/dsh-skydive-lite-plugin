import AppKit

func verifyPlacement(_ o: Overlay, render: () -> Void) {
    o.show()
    let area = o.safe(o.screen(.zero)!)
    let bar = o.barFrame
    let hello: Payload = ["text":"你好！","final":true]
    func say(_ args: Payload) -> Bool { o.say(hello.merging(args){ _,v in v }) }
    for key in BubblePlacement.presets.keys {
        precondition(say(["position":key]))
        precondition(o.barFrame == bar && !o.message.frame.intersects(bar))
        precondition(area.contains(o.message.frame) && area.contains(o.history.frame))
        if key.hasPrefix("bottom") { precondition(abs(o.message.frame.minY - area.minY)<1) }
    }
    precondition(say(["position":"bottom_center"]))
    precondition(abs(o.message.frame.midX-area.midX) < 1)
    let bottom = o.message.frame
    o.location = CGPoint(x:260,y:700)
    o.layout()
    precondition(o.message.frame == bottom && o.barFrame != bar)
    o.location = CGPoint(x:bar.midX,y:bar.maxY)
    precondition(say(["point":[273,645]]))
    let center = BubblePlacement.point(o.message.frame, in:area)
    precondition(abs(center[0]-273)<=1 && abs(center[1]-645)<=1)
    for xy in [[0,0],[999,0],[999,999],[0,999],[500,10]] {
        precondition(say(["point":xy]))
        precondition(area.contains(o.message.frame) && area.contains(o.history.frame))
        precondition(!o.message.frame.intersects(o.input.frame) && !o.history.frame.intersects(o.input.frame))
    }
    precondition(!say(["mark":1]) && !say(["point":[1000,20]]) && !say(["position":"bottom_center","mark":1]))
    precondition(say(["position":"bottom_center","text":String(repeating:"这一段测试底部气泡的换行和分页。",count:32)]))
    precondition(o.reply.pageCount>1 && o.message.frame.contains(o.pageControls.frame))
    o.pager.onStep(1)
    precondition(o.reply.index==1 && o.message.frame.minY==area.minY)
    precondition(say(["position":"bar"]) && o.message.frame.minY>area.midY)
    o.resetCaption()
    let canvas=CGRect(x:80,y:40,width:1280,height:820)
    let window=FrontWindow(id:"demo",bounds:canvas,layer:0,name:nil)
    let snapshot: Payload=["windowId":"demo","windows":[window.payload]]
    func line(_ y:Double, _ color:String,_ text:String) -> Payload {
        func unit(_ v:Double) -> Double { (v/820*1000).rounded() }
        return ["shape":"underline","color":color,"box":[287.0,unit(y),335.0,unit(y+18)],"text":text,"side":"right"]
    }
    let rows=[line(483,"#10A568","已定稿"), line(593,"#1A6BFF","先调整页边距"), line(648,"#8853F5","再复核标题")]
    var request:Payload=["group":"abc","windowId":"demo","bounds":canvas.fields,"marks":rows,"replace":true]
    precondition(o.applyMark(request,snapshot:snapshot))
    precondition(o.notes.count==3 && o.drawings.count==3)
    let overview:Payload=["text":"下一步，先检查页面排版。","position":"bottom_center"]
    precondition(say(overview))
    precondition(o.message.frame.minY==area.minY && abs(o.message.frame.midX-area.midX)<1 && o.barFrame==bar)
    for (i,note) in o.notes {
        precondition(note.ignoresMouseEvents && !note.canBecomeKey && !note.isVisible)
        precondition(note.frame.minX>o.marks[i].target(o.primaryHeight).maxX)
        precondition(!o.notes.contains { $0.key != i && $0.value.frame.intersects(note.frame) })
        precondition(!note.frame.intersects(o.message.frame) && !note.frame.intersects(bar))
    }
    render()
    for side in NoteSide.allCases {
        precondition(say(["mark":1,"group":"abc","side":side.rawValue]))
        let actual=NoteSide.actual(o.message.frame,relativeTo:o.marks[0].target(o.primaryHeight))
        precondition(side == .right ? actual != .right : actual == side)
        precondition(!o.notes.values.contains { $0.frame.intersects(o.message.frame) })
    }
    // The third line sits less than a bubble height below the second one.
    precondition(say(["mark":2,"group":"abc","side":"below"]))
    precondition(NoteSide.actual(o.message.frame,relativeTo:o.marks[1].target(o.primaryHeight)) != .below)
    precondition(!o.marks.contains { $0.target(o.primaryHeight).intersects(o.message.frame) })
    precondition(!say(["mark":1,"group":"stale"]) && !say(["mark":4,"group":"abc"]))
    let old=o.notes[1]!.frame, oldBubble=o.message.frame
    let moved=FrontWindow(id:"demo",bounds:canvas.offsetBy(dx:10,dy:12),layer:0,name:nil)
    o.checkMarks(["windowId":"demo","windows":[moved.payload]],now:ProcessInfo.processInfo.systemUptime)
    precondition(o.notes[1]!.frame.near(old.offsetBy(dx:10,dy:-12)))
    precondition(o.message.frame.near(oldBubble.offsetBy(dx:10,dy:-12)))
    o.clear("scroll")
    precondition(o.caption.isEmpty && o.notes.isEmpty && !say(["group":"abc","mark":1]))
    // One target touches the right edge. A second would overlap its preferred note.
    var edge = rows[0]; edge["box"] = [910.0,210,999,235]
    var adjacent = rows[1]; adjacent["box"] = [910.0,239,999,264]
    request["marks"] = [edge,adjacent]
    precondition(o.applyMark(request,snapshot:snapshot))
    precondition(o.notes.count==2 && !o.notes[0]!.frame.intersects(o.notes[1]!.frame))
    for panel in o.notes.values {
        precondition(area.contains(panel.frame) && !o.marks.contains{ $0.target(o.primaryHeight).intersects(panel.frame) })
    }
    request["marks"]=rows
    precondition(o.applyMark(request,snapshot:snapshot) && say(overview))
    if CommandLine.arguments.contains("--verify-receipts") {
        let panels = o.drawings + Array(o.notes.values) + [o.message]
        for p in panels {
            precondition(p.ignoresMouseEvents && !p.canBecomeKey)
            p.alphaValue=0
            p.orderFrontRegardless()
        }
        let result=o.markReceipt(true)
        precondition(result["ok"] as? Bool == true && result["count"] as? Int == 3)
        let rendered=result["rendered"] as! [Payload]
        precondition(rendered.allSatisfy { $0["side"] as? String == "right" && $0["text"]==nil })
        precondition(result["anchor"] as? String=="screen" && result["position"] as? String=="bottom_center")
        precondition((result["point"] as! [Int])[0]==500)
        precondition(say(["mark":1,"side":"above","group":"abc"]))
        let selected=o.presentation()
        precondition(selected["mark"] as? Int==1 && selected["side"] as? String=="above")
        o.notes[0]!.orderOut(nil)
        precondition(o.markReceipt(true)["ok"] as? Bool == false)
        panels.forEach { $0.orderOut(nil) }
        o.message.alphaValue=1
    }
    o.clear()
    print("Placement verified: nine positions, point, pagination, three notes, target sides, movement and receipts.")
}

// Use the actual panel layout and NSView drawing path on a synthetic document.
// No foreground application or model is needed, and no panel is ordered in.
func inkPreview(_ overlay: Overlay, gallery: Bool) {
    let width: CGFloat = 854, height: CGFloat = gallery ? 486 : 312
    let canvas = CGRect(x:185, y:96, width:width, height:height)
    let demo = FrontWindow(id:"preview",bounds:canvas,layer:0,name:nil)
    let snapshot: Payload = ["windowId":demo.id,"windows":[demo.payload]]
    let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(width)*2,pixelsHigh:Int(height)*2,
        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    image.size = canvas.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:image)
    let dark = ReplyText.color("171C29"), secondary = ReplyText.color("58677D")
    let grey = ReplyText.color("E4E9F0")
    func paint(_ rect:CGRect,_ color:NSColor){
        color.setFill()
        CGRect(x:rect.minX,y:height-rect.maxY,width:rect.width,height:rect.height).fill()
    }
    @discardableResult
    func words(_ text:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat=17,_ color:NSColor?=nil,
               _ weight:NSFont.Weight = .regular) -> CGRect {
        let label=NSAttributedString(string:text,attributes:[.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color ?? dark])
        let size=label.size()
        label.draw(at:CGPoint(x:x,y:height-y-size.height))
        return CGRect(origin:CGPoint(x:x,y:y),size:size)
    }
    func pt(_ x:CGFloat,_ y:CGFloat)->[Double]{
        [(x/width*1000).rounded(),(y/height*1000).rounded()]
    }
    func box(_ r:CGRect)->[Double]{pt(r.minX,r.minY)+pt(r.maxX,r.maxY)}
    var rows:[Payload]=[]
    func add(_ shape:String,_ region:CGRect,_ color:String) {
        rows.append(["shape":shape,"box":box(region),"color":color])
    }
    paint(CGRect(origin:.zero,size:canvas.size),.white)
    words(gallery ? "桌面标注样式" : "七处下划线",36,25,24,dark,.semibold)
    words("Skydive Lite Plugin   /   0.1.0",660,33,14,secondary,.medium)
    paint(CGRect(x:36,y:76,width:782,height:1),grey)
    if gallery {
        for i in 0..<3 {
            let x=CGFloat(i)*265+42
            let title=["文字标注","区域与指向","符号与标签"][i]
            words(title,x,98,14,secondary,.medium)
        }
        let entries:[(String,String,String)] = [
            ("underline","下划线","#1A6BFF"), ("double_underline","双下划线","#8853F5"),
            ("wavy_underline","波浪线","#ED3349"),("highlight","荧光高亮","#FFD43B"),("strike","删除线","#F43E97")]
        for (index,entry) in entries.enumerated() {
            let y:CGFloat=145+CGFloat(index)*64
            words(entry.1,42,y,16)
            let text=words("Harness",146,y,18,dark,.medium)
            add(entry.0,text,entry.2)
        }
        words("椭圆",307,145,16)
        add("circle",words("格式",445,145,17,dark,.medium).insetBy(dx:-12,dy:-2),"#10A568")
        words("圆角框",307,209,16)
        add("rect",words("插入",445,209,17,dark,.medium).insetBy(dx:-10,dy:-2),"#1A6BFF")
        words("箭头",307,273,16)
        rows.append(["shape":"arrow","box":pt(416,295)+pt(508,271),"color":"#FF851B"])
        words("直线",307,337,16)
        rows.append(["shape":"line","box":pt(416,348)+pt(508,348),"color":"#009B98"])
        words("自由折线",307,401,16)
        rows.append(["shape":"path","points":[pt(416,422),pt(444,405),pt(467,417),pt(500,394),pt(508,398)],"color":"#8853F5"])
        words("对勾",572,145,16)
        add("check",CGRect(x:713,y:140,width:31,height:31),"#10A568")
        words("叉号",572,209,16)
        add("cross",CGRect(x:713,y:204,width:31,height:31),"#ED3349")
        words("文字标签",572,273,16)
        rows.append(["shape":"label","box":box(CGRect(x:711,y:255,width:35,height:2)),"color":"#FFFFFF","background":"#16181D","text":"点这里"])
        words("自定义配色",572,337,16)
        rows.append(["shape":"label","box":box(CGRect(x:711,y:319,width:35,height:2)),"color":"#155241","background":"#C7F6E3","text":"已完成"])
        words("十六进制",572,401,16)
        add("underline",words("#C026D3",685,401,18,dark,.medium),"#C026D3")
        paint(CGRect(x:278,y:99,width:1,height:338),grey)
        paint(CGRect(x:545,y:99,width:1,height:338),grey)
    } else {
        func row(_ x:CGFloat,_ y:CGFloat,_ parts:[String],size:CGFloat=17,weight:NSFont.Weight = .regular){
            var left=x
            for (i,part) in parts.enumerated(){
                if i>0 {
                    let word=words("Harness",left,y,size,dark,weight)
                    add("underline",word,"#1A6BFF")
                    left=word.maxX
                }
                left=words(part,left,y,size,dark,weight).maxX
            }
        }
        row(36,101,["与 "," 的配合"],size:21,weight:.semibold)
        row(36,154,["打开 DeepSeek ","，在 "," 的侧栏选择插件。"])
        row(36,201,["Lite 会使用 "," 的电脑操作能力，权限确认仍由 "," 处理。"])
        row(36,248,["可以在 "," 中继续对话，也可以收起悬浮栏，回到 "," 主窗口。"])
    }
    var request:Payload=["group":"inks","windowId":demo.id,"bounds":canvas.fields,"marks":rows,"replace":true]
    overlay.clear()
    overlay.show()
    overlay.update(["busy":true])
    // This deliberately reuses the same panels, first for boxes, then underlines.
    if !gallery {
        var boxed=request
        boxed["marks"]=rows.map { v -> Payload in var m=v; m["shape"]="rect"; return m }
        precondition(overlay.applyMark(boxed,snapshot:snapshot))
        precondition(overlay.drawings.count==7 && overlay.marks.allSatisfy{$0.shape == .rect})
    }
    precondition(overlay.applyMark(request,snapshot:snapshot))
    precondition(overlay.marks.count==rows.count && overlay.drawings.count==rows.count)
    if gallery { precondition(Set(overlay.marks.map(\.shape)) == Set(Mark.Shape.allCases)) }
    else { precondition(overlay.marks.allSatisfy{$0.shape == .underline}) }
    let origin=CGPoint(x:canvas.minX,y:overlay.primaryHeight-canvas.maxY)
    for (index,panel) in overlay.drawings.enumerated() {
        precondition(!panel.isVisible && panel.ignoresMouseEvents)
        let view=panel.contentView as! MarkView
        let r=panel.frame.offsetBy(dx:-origin.x,dy:-origin.y)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current!.cgContext.translateBy(x:r.minX,y:r.minY)
        view.draw(view.bounds)
        NSGraphicsContext.restoreGraphicsState()
        precondition(view.painted?["shape"] as? String == rows[index]["shape"] as? String)
        precondition(view.painted?["color"] as? String == rows[index]["color"] as? String)
        precondition(view.painted?["background"] as? String == rows[index]["background"] as? String)
    }
    NSGraphicsContext.restoreGraphicsState()
    let url=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        .appendingPathComponent(gallery ? "mark-styles.png":"seven-underlines.png")
    try! image.representation(using:.png,properties:[:])!.write(to:url)
    // A single flat run under each word. Any blue edge above, beside, or
    // enclosing the word fails, even if the tool received the right shape.
    if !gallery {
        let bytes=image.bitmapData!
        let stride=image.bytesPerRow
        var columns=Array(repeating:Set<Int>(),count:rows.count)
        let regions=rows.map { row -> CGRect in
            let b=row["box"] as! [Double]
            return CGRect(x:b[0]*width/1000,y:b[3]*height/1000,width:(b[2]-b[0])*width/1000,height:6)
        }
        for y in 0..<image.pixelsHigh {
            for x in 0..<image.pixelsWide {
                let p=bytes.advanced(by:y*stride+x*4)
                guard p[2]>235 && p[0]<90 && p[1]<155 else { continue }
                let sample=CGPoint(x:Double(x)/2,y:Double(y)/2)
                let i=regions.firstIndex(where: { $0.insetBy(dx:-2,dy:0).contains(sample) })
                precondition(i != nil, "ink outside a bottom strip")
                columns[i!].insert(x)
            }
        }
        for (i,cols) in columns.enumerated() {
            precondition(cols.count >= Int(regions[i].width*1.95) && cols.count == cols.max()!-cols.min()!+1)
        }
        print("Seven continuous native underline strokes, no sides or top.")
    }
    // Exercise NSWindow's real display scheduling independently of the
    // offscreen bitmap above. The only windows ordered in are fully transparent,
    // nonactivating and click-through. They are removed before this test returns.
    if CommandLine.arguments.contains("--verify-receipts") {
        overlay.layout()
        for panel in overlay.drawings {
            precondition(panel.ignoresMouseEvents && !panel.canBecomeKey)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
        }
        let receipt=overlay.markReceipt(true)
        let rendered=receipt["rendered"] as! [Payload]
        precondition(receipt["ok"] as? Bool == true && receipt["count"] as? Int == rows.count)
        precondition(rendered.count==rows.count)
        for (index,entry) in rendered.enumerated() {
            precondition(entry["shape"] as? String == rows[index]["shape"] as? String)
            precondition(entry["color"] as? String == rows[index]["color"] as? String)
            precondition(entry["text"] == nil)
        }
        overlay.layout()
        precondition(overlay.presentation()["marks"] as? Int == rows.count)
        overlay.drawings[0].orderOut(nil)
        precondition(overlay.markReceipt(true)["ok"] as? Bool == false)
        precondition(overlay.markReceipt(false)["ok"] as? Bool == false)
        overlay.drawings.forEach { $0.orderOut(nil) }
        print("AppKit receipt verified for",rows.count,"panels, including missing-panel rejection.")
    }
    request["marks"]=[["shape":"unknown","box":[1,2,3,4]]]
    precondition(!overlay.applyMark(request,snapshot:snapshot))
    precondition(overlay.marks.count == rows.count)
    overlay.clear()
}
