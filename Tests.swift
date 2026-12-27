import AppKit

func exercise(_ app: App) throws {
    func snapshot(_ name:String) throws {
        guard let folder = ProcessInfo.processInfo.environment["NOTEFLOAT_SNAPSHOTS"] else {return}
        let v = app.surface
        let hover = app.editor.hovered
        v.layoutSubtreeIfNeeded()
        app.editor.needsDisplay = true
        v.needsDisplay = true
        v.displayIfNeeded()
        CATransaction.flush()
        let rep = v.bitmapImageRepForCachingDisplay(in:v.bounds)!
        app.editor.setHover(hover)
        let context = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x:CGFloat(rep.pixelsWide)/v.bounds.width,y:CGFloat(rep.pixelsHigh)/v.bounds.height)
        // Composite the transparent editor separately, as the window does. Flattening
        // the two layers into one drawing pass would erase the surface under the text.
        let editor = app.editor
        let showEditor = !app.scroll.isHidden
        if showEditor { app.scroll.isHidden = true }
        v.displayIgnoringOpacity(v.bounds,in:context)
        if showEditor {
            app.scroll.isHidden = false
            let visible = editor.visibleRect
            let target = editor.convert(visible, to:v)
            let text = editor.bitmapImageRepForCachingDisplay(in:visible)!
            editor.setHover(hover)
            editor.cacheDisplay(in:visible, to:text)
            context.cgContext.draw(text.cgImage!, in:NSRect(x:target.minX, y:v.bounds.height-target.maxY,
                                                          width:target.width, height:target.height))
        }
        NSGraphicsContext.restoreGraphicsState()
        if showEditor {
            let x = rep.pixelsWide - 20, y = rep.pixelsHigh / 2
            precondition(rep.colorAt(x:x,y:y)!.alphaComponent > 0.7, "Missing surface behind editor")
        }
        // Catch a blank document even if all text layout metrics look correct.
        let scale = CGFloat(rep.pixelsHigh)/v.bounds.height
        let inset = Int(scale * 34)
        var foreground = 0
        let light = app.note.gray > 0.49
        for y in inset..<(rep.pixelsHigh-inset) {
            for x in Int(44*scale)..<Int((v.bounds.width-30)*scale) {
                guard let c = rep.colorAt(x:x,y:y)?.usingColorSpace(.deviceRGB), c.alphaComponent > 0.6 else {continue}
                if light ? c.redComponent < 0.3 : c.redComponent > 0.7 {foreground += 1}
            }
        }
        precondition(foreground > 30, "No visible text in " + name)
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:folder).appendingPathComponent(name+".png"))
    }
    precondition(!app.panel.isVisible)
    try snapshot("template")
    try exerciseSections(app)
    try snapshot("sections")
    exerciseCaret(app)
    let text = "- [ ] 写 **两行** Swift 🐈\n- [x] 复习\n# 标题\n- [ ] 完成报告"
    app.editor.insertText(text,replacementRange:NSRange(location:0,length:app.editor.string.utf16.count))
    let rows = app.editor.rows
    precondition(rows.count == 4 && rows[1].done && rows[2].heading == 1)
    let a = app.editor.marker(rows[3])
    func escapeKey() {
        let e = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:app.panel.windowNumber,context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53)!
        app.panel.sendEvent(e)
    }
    func checkButtons() {
        app.surface.layoutSubtreeIfNeeded()
        let buttons = app.bar.subviews.compactMap { $0 as? NSButton }
        let left = buttons.filter { $0.frame.minX < 80 }
        precondition(left.count == 1 && left[0] is CloseButton)
        precondition(left[0].acceptsFirstMouse(for:nil) && left[0].frame.width >= 26)
        precondition(left[0].action == #selector(App.hideNote))
        precondition(!app.panel.styleMask.contains(.miniaturizable))
        for type:NSWindow.ButtonType in [.closeButton,.miniaturizeButton,.zoomButton] {
            precondition(app.panel.standardWindowButton(type)?.isHidden != false)
        }
        for b in buttons {
            precondition(app.bar.bounds.contains(b.frame))
            precondition(!buttons.contains { $0 !== b && $0.frame.intersects(b.frame) })
        }
        for x in [40,60] {
            precondition(!buttons.contains { $0.frame.contains(NSPoint(x:x,y:17)) })
        }
    }
    checkButtons()
    try snapshot("edit")
    let initialFrame = app.panel.frame
    let close = app.bar.subviews.first { $0 is CloseButton } as! NSButton
    app.windowDidMove(Notification(name:NSWindow.didMoveNotification))
    close.performClick(nil)
    precondition(app.moveSave == nil && app.statusMenu().items.first?.action == #selector(App.show))
    precondition(!app.panel.isMiniaturized && app.panel.animationBehavior == .default)
    let hiddenNote = try JSONDecoder().decode(Note.self,from:Data(contentsOf:app.file))
    precondition(hiddenNote.text == text && hiddenNote.frame == NSStringFromRect(initialFrame))
    let originalPanel = app.panel
    let useDefaultReopen = app.applicationShouldHandleReopen(NSApp,hasVisibleWindows:false)
    precondition(!useDefaultReopen && app.panel === originalPanel)
    precondition(app.panel.frame == initialFrame && app.editor.string == text)
    precondition(app.statusMenu().items.first?.action == #selector(App.hideNote))
    let cmdW = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:0,windowNumber:app.panel.windowNumber,context:nil,characters:"w",charactersIgnoringModifiers:"w",isARepeat:false,keyCode:13)!
    precondition(app.panel.performKeyEquivalent(with:cmdW))
    precondition(app.statusMenu().items.first?.action == #selector(App.show))
    _ = app.applicationShouldHandleReopen(NSApp,hasVisibleWindows:false)
    precondition(app.statusMenu().items.first?.action == #selector(App.hideNote))
    precondition(app.panel === originalPanel && app.editor.string == text)
    print("PASS: Dock reopen after close button and Command-W reuses the original note")
    print("PASS: single close button, inactive clicks, hide and restore, Command-W, saved frame")

    escapeKey()
    precondition(app.reading)
    escapeKey()
    precondition(app.note.editing && app.editor.isEditable)
    escapeKey()
    func checkPinned() {
        precondition(app.panel.styleMask.contains(.nonactivatingPanel))
        precondition(app.panel.level == .floating && app.panel.isFloatingPanel)
        precondition(!app.panel.hidesOnDeactivate && app.panel.canBecomeKey)
        precondition(app.panel.collectionBehavior.contains([.managed,.canJoinAllSpaces,.canJoinAllApplications,.fullScreenAuxiliary]))
    }
    checkPinned()
    precondition(!app.panel.collectionBehavior.contains(.stationary) && app.panel.animationBehavior == .default)
    print("PASS: Escape in both directions, native Mission Control participation")
    precondition(app.reading && app.bar.isHidden && app.scroll.contentView.bounds.origin == .zero)
    precondition(app.editor.marker(rows[3]) == a)
    try snapshot("read")
    let frame = app.panel.frame
    for _ in 0..<30 {
        app.windowDidMove(Notification(name:NSWindow.didMoveNotification))
        app.resize()
        precondition(app.panel.frame == frame)
    }
    precondition(app.moveSave != nil)
    app.note.autoSize = false
    app.panel.setContentSize(NSSize(width:270,height:186))
    app.resize()
    checkButtons()
    precondition(app.statusMenu().item(withTitle:"适应内容")?.action == #selector(App.fit))
    precondition(app.editor.marker(rows[3]) == a)
    let e = app.editor
    let targets = e.targets
    precondition(targets.count == 5)
    let body = targets.last!
    precondition(!body.check && body.rect.width < 110)
    let p = NSPoint(x:body.rect.midX,y:body.rect.midY)
    let hover = NSEvent.mouseEvent(with:.mouseMoved,location:e.convert(p,to:nil),modifierFlags:[],timestamp:0,windowNumber:app.panel.windowNumber,context:nil,eventNumber:1,clickCount:0,pressure:0)!
    e.mouseMoved(with:hover)
    try snapshot("hover")
    precondition(e.hovered?.row.range == rows[3].range)
    precondition(e.target(at:NSPoint(x:body.rect.maxX+9,y:p.y))?.check == false)
    precondition(e.target(at:NSPoint(x:250,y:p.y)) == nil)
    precondition(e.target(at:NSPoint(x:a.midX,y:a.midY))?.check == true)
    let click = NSEvent.mouseEvent(with:.leftMouseDown,location:hover.locationInWindow,modifierFlags:[],timestamp:1,windowNumber:app.panel.windowNumber,context:nil,eventNumber:2,clickCount:1,pressure:1)!
    e.mouseDown(with:click)
    precondition(app.note.session?.start != nil && app.clock?.isValid == true)
    escapeKey()
    precondition(app.reading && app.clock == nil)
    app.select(rows[3],false)
    print("PASS: hover and hit bounds, immediate timer start, Escape from focus")
    precondition(!app.focus.isHidden && app.focus.label == "完成报告")
    try snapshot("focus")
    let f = app.focus
    func clickTimer(_ dx:CGFloat,_ dy:CGFloat,_ count:Int) {
        let point = f.convert(NSPoint(x:f.center.x+dx,y:f.center.y+dy),to:nil)
        let down = NSEvent.mouseEvent(with:.leftMouseDown,location:point,modifierFlags:[],timestamp:f.enteredAt+0.05*Double(count),windowNumber:app.panel.windowNumber,context:nil,eventNumber:count,clickCount:count,pressure:1)!
        f.mouseDown(with:down)
    }
    precondition(!f.isPaused && f.acceptsFirstMouse(for:nil))
    clickTimer(12,17,1)
    precondition(f.isPaused && app.clock == nil)
    try snapshot("paused")
    clickTimer(12,17,2)
    precondition(!f.isPaused && app.clock?.isValid == true)
    clickTimer(39,38,3)
    precondition(f.isPaused && app.clock == nil)
    print("PASS: timer button, rapid resume, edge click and paused display")
    let restored = try JSONDecoder().decode(Note.self,from:Data(contentsOf:app.file))
    precondition(restored.session?.index == rows[3].range.location && restored.session?.start == nil && restored.text == text)
    clickTimer(0,0,1)
    precondition(app.clock?.isValid == true)
    app.focusAction(2)
    precondition(app.editor.rows[3].done && app.reading)
    app.pin()
    precondition(app.panel.level == .normal && !app.panel.isFloatingPanel)
    precondition(app.panel.collectionBehavior == [.managed] && app.panel.animationBehavior == .default)
    app.pin()
    checkPinned()
    precondition(app.panel === originalPanel)
    print("PASS: nonactivating panel, full-screen auxiliary, unpin and re-pin")
    app.mode()
    precondition(!app.bar.isHidden && app.editor.isEditable)
    print("PASS: Unicode Markdown, stable layout, focus, pause, persistence, completion, pin, edit")
    func replace(_ text:String) {
        precondition(app.note.editing)
        e.insertText(text,replacementRange:NSRange(location:0,length:(e.string as NSString).length))
        precondition(app.note.text == text)
    }
    func pressReturn() {
        precondition(app.textView(e,doCommandBy:#selector(NSResponder.insertNewline(_:))))
    }
    replace("")
    app.insertTask()
    precondition(e.string == "- [ ] ")
    app.insertTask()
    precondition(e.string == "")
    replace("  * [X] 写作 🖋")
    pressReturn()
    precondition(e.string == "  * [X] 写作 🖋\n  * [ ] ")
    pressReturn()
    precondition(e.string == "  * [X] 写作 🖋\n")
    replace("- 项目")
    app.insertTask()
    precondition(e.string == "- [ ] 项目")
    print("PASS: checkbox toggle, bullet conversion, nested tasks, empty Return")
    let manager = e.undoManager!
    manager.removeAllActions()
    let wasGrouped = manager.groupsByEvent
    if manager.groupingLevel == 0 { manager.groupsByEvent = false }
    manager.beginUndoGrouping()
    e.setSelectedRange(NSRange(location:(e.string as NSString).length,length:0))
    e.insertText("A",replacementRange:e.selectedRange())
    e.breakUndoCoalescing()
    manager.endUndoGrouping()
    escapeKey()
    manager.beginUndoGrouping()
    app.toggle(e.rows[0])
    manager.endUndoGrouping()
    precondition(e.string == "- [x] 项目A")
    escapeKey()
    manager.undoNestedGroup()
    precondition(e.string == "- [ ] 项目A" && app.note.text == e.string)
    manager.undoNestedGroup()
    precondition(e.string == "- [ ] 项目" && app.note.text == e.string)
    manager.removeAllActions()
    manager.groupsByEvent = wasGrouped
    print("PASS: task undo preserves earlier typing history")

    let longText = (0..<75).map { "- [ ] 第 \($0) 条待办" }.joined(separator:"\n")
    replace(longText)
    app.fit()
    precondition(app.panel.frame.height <= 630 && app.statusMenu().item(withTitle:"适应内容") == nil)
    app.scroll.contentView.scroll(to:NSPoint(x:0,y:520))
    let scrolled = app.scroll.contentView.bounds.origin
    precondition(scrolled.y > 0)
    let selection = e.selectedRange()
    let manualFrame = app.panel.frame
    for _ in 0..<5 {
        app.hideNote()
        app.show()
        precondition(e.selectedRange() == selection && e.string == longText)
        precondition(app.panel.frame == manualFrame && app.scroll.contentView.bounds.origin == scrolled)
    }
    print("PASS: repeated hide and restore on a 75-task document")
    escapeKey()
    precondition(app.scroll.contentView.bounds.origin == scrolled)
    let edge = NSRect(x:1440-app.panel.frame.width,y:180,width:app.panel.frame.width,height:app.panel.frame.height)
    app.panel.setFrame(edge,display:false)
    app.select(e.rows[23],false)
    precondition(app.panel.frame.maxX <= 1440)
    let running = app.note.session!.start!
    app.hideNote()
    precondition(app.clock == nil)
    app.show()
    precondition(app.note.session?.start == running && app.clock?.isValid == true)
    escapeKey()
    precondition(app.panel.frame == edge && app.scroll.contentView.bounds.origin == scrolled)
    escapeKey()
    replace("- [ ] 短任务")
    precondition(app.scroll.contentView.bounds.origin == .zero)
    let editBounds = e.convert(e.marker(e.rows[0]),to:app.surface)
    escapeKey()
    precondition(e.convert(e.marker(e.rows[0]),to:app.surface) == editBounds)
    precondition(app.scroll.contentView.documentVisibleRect.contains(e.marker(e.rows[0])))
    print("PASS: scroll restore, right-edge focus, hidden timer, visible text anchor")

    let slow = Session(index:0,elapsed:3,start:Date(timeIntervalSince1970:100))
    var session = slow
    session.toggle(Date(timeIntervalSince1970:105))
    precondition(session.seconds(Date(timeIntervalSince1970:110)) == 8)
    session.toggle(Date(timeIntervalSince1970:120))
    precondition(session.seconds(Date(timeIntervalSince1970:122)) == 10)
    app.note.session = Session(index:9999)
    app.refresh()
    precondition(app.reading && app.focus.isHidden && app.clock == nil)
    let saved = try JSONDecoder().decode(Note.self,from:Data(contentsOf:app.file))
    precondition(saved.text == e.string && saved.frame == NSStringFromRect(app.panel.frame))
    print("PASS: pause/resume elapsed time, stale task recovery, saved contents")

    let slider = NSSlider(value:0.92,minValue:0,maxValue:1,target:nil,action:nil)
    slider.tag = 0
    app.slide(slider)
    slider.tag = 1
    slider.doubleValue = 0.81
    app.slide(slider)
    precondition(app.ink == NSColor.black)
    escapeKey()
    exerciseCaret(app)
    replace("- [ ] 第一行\n- [ ] 拍照 📷  **记录**\n- [X] 整理")
    try snapshot("light-edit")
    let before = app.surface.fill
    escapeKey()
    let first = e.targets[1]
    e.setHover(first)
    try snapshot("light")
    app.select(first.row,false)
    precondition(before == NSColor(white:0.92,alpha:0.81) && app.surface.fill == before)
    escapeKey()
    let reloaded = try JSONDecoder().decode(Note.self,from:Data(contentsOf:app.file))
    precondition(reloaded.opacity == 0.81 && reloaded.gray == 0.92 && !reloaded.editing)
    let mixed = Row.parse("- [ ] Read\r\n\t* [X] 完成\r\n- [ ]     ")
    precondition(mixed.count == 3 && mixed[1].done && !mixed[2].canFocus)
    print("PASS: grayscale, opacity persistence, mixed line endings, blank task guard")
}
