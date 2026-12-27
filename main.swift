import AppKit

private extension JSONEncoder {
    static let sorted:JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()
}

final class App:NSObject, NSApplicationDelegate, NSTextViewDelegate, NSWindowDelegate {
    #if FULLSCREEN_TEST
    let file = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("test-note.json")
    #elseif TEST
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    #else
    let file = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("NoteFloat/note.json")
    #endif
    var note = Note()
    // Set nonactivatingPanel at creation. Changing that mask later can break keyboard focus.
    let panel = Panel(contentRect:NSRect(x:0,y:0,width:360,height:140),
                      styleMask:[.titled,.resizable,.closable,.fullSizeContentView,.nonactivatingPanel],
                      backing:.buffered,defer:false)
    let surface = Surface()
    let scroll = NSScrollView()
    let editor = Editor(frame:NSRect(x:0,y:0,width:500,height:300))
    let bar = Surface()
    let focus = Focus()
    let pop = NSPopover()
    var pinButton = NSButton()
    var item:NSStatusItem!
    var clock:Timer?
    private var noteHidden = false
    private func syncClock() {
        focus.session = note.session
        focus.needsDisplay = true
        guard !noteHidden, note.session?.start != nil else {
            clock?.invalidate()
            clock = nil
            return
        }
        guard clock == nil else {return}
        let timer = Timer(timeInterval:1/20,repeats:true) { [weak self] _ in
            self?.focus.needsDisplay = true
        }
        RunLoop.main.add(timer,forMode:.common)
        clock = timer
    }
    var ready = false
    var appliedPin:Bool?
    var moveSave:DispatchWorkItem?
    var lastSaved:Data?
    private var listOrigin: NSPoint?
    private var listFrame: NSRect?
    private var focusFrame: NSRect?
    private var usableScreen: NSRect? {
        #if TEST
        // The isolated test process has no WindowServer displays.
        return NSRect(x:0,y:0,width:1440,height:900)
        #else
        return (panel.screen ?? NSScreen.main)?.visibleFrame
        #endif
    }
    private func restoreScroll(_ point:NSPoint) {
        let clip = scroll.contentView
        let p = NSPoint(x:max(0,min(point.x,editor.bounds.width-clip.bounds.width)),
                        y:max(0,min(point.y,editor.bounds.height-clip.bounds.height)))
        if clip.bounds.origin != p {
            clip.scroll(to:p)
            scroll.reflectScrolledClipView(clip)
        }
    }
    func configurePin() {
        guard appliedPin != note.pinned else {return}
        appliedPin = note.pinned
        panel.isFloatingPanel = note.pinned
        panel.level = note.pinned ? .floating : .normal
        panel.collectionBehavior = note.pinned
            ? [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .managed]
            : [.managed]
    }
    var ink:NSColor {note.gray < 0.49 ? .white : .black}
    var reading:Bool { !note.editing && note.session == nil }

    func applicationDidFinishLaunching(_ notification:Notification) {
        if FileManager.default.fileExists(atPath:file.path) {
            do { note = try JSONDecoder().decode(Note.self,from:Data(contentsOf:file)) }
            catch { NSAlert(error:error).runModal(); NSApp.terminate(nil); return }
        }
        panel.title = "NoteFloat"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.titlebarSeparatorStyle = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = false
        panel.isMovable = true
        panel.minSize = NSSize(width:268,height:108)
        for type:NSWindow.ButtonType in [.closeButton,.miniaturizeButton,.zoomButton] {
            panel.standardWindowButton(type)?.isHidden = true
        }
        panel.contentView = surface
        surface.wantsLayer = true
        surface.layer?.cornerRadius = 16
        surface.layer?.cornerCurve = .continuous
        surface.layer?.masksToBounds = true
        surface.addSubview(scroll); surface.addSubview(bar); surface.addSubview(focus)
        surface.layoutChildren = { [weak self] in self?.layout() }
        panel.escape = { [weak self] in self?.escape() }
        panel.shortcut = { [weak self] key in
            switch key {
            case "w": self?.hideNote()
            case "q": self?.quit()
            default: self?.mode()
            }
        }
        scroll.wantsLayer = true
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        editor.isRichText = false
        editor.allowsUndo = true
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.wantsLayer = true
        editor.drawsBackground = false
        editor.isHorizontallyResizable = true; editor.isVerticallyResizable = true
        editor.maxSize = NSSize(width:1000000,height:1000000)
        editor.textContainer?.widthTracksTextView = false
        editor.textContainer?.containerSize = editor.maxSize
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainerInset = NSSize(width:19,height:4)
        let initialSelection = note.prepareForOpening()
        editor.string = note.text
        if let initialSelection { editor.setSelectedRange(initialSelection) }
        editor.delegate = self
        editor.hit = { [weak self] row,check in self?.select(row,check) }
        editor.edit = { [weak self] in self?.mode() }
        focus.action = { [weak self] in self?.focusAction($0) }
        focus.edit = { [weak self] in
            self?.note.session = nil
            self?.note.editing = true
            self?.refresh()
        }
        focus.wantsLayer = true
        bar.wantsLayer = true
        scroll.documentView = editor
        setupBar()
        #if !TEST
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName:"checklist",accessibilityDescription:"NoteFloat")
        item.button?.toolTip = "NoteFloat"
        #endif
        #if TEST
        panel.setFrameTopLeftPoint(NSPoint(x:360,y:720))
        #else
        panel.center()
        #endif
        if let frame = note.frame {
            let r = NSRectFromString(frame)
            if let screen = NSScreen.screens.first(where:{$0.visibleFrame.intersects(r)}) {
                panel.setFrame(panel.constrainFrameRect(r,to:screen),display:false)
            }
        }
        panel.delegate = self
        ready = true
        refresh()
        #if TEST
        try! exercise(self)
        try? FileManager.default.removeItem(at:file)
        exit(0)
        #else
        show()
        #if FULLSCREEN_TEST
        probeFullScreen()
        #endif
        #endif
    }
    func layout() {
        let b = surface.bounds
        bar.frame = NSRect(x:0,y:0,width:b.width,height:32)
        focus.frame = b
        scroll.frame = NSRect(x:0,y:32,width:b.width,height:max(1,b.height-44))
        editor.minSize = scroll.contentSize
        if editor.frame.width < scroll.contentSize.width || editor.frame.height < scroll.contentSize.height {
            editor.setFrameSize(NSSize(width:max(editor.frame.width,scroll.contentSize.width),height:max(editor.frame.height,scroll.contentSize.height)))
        }
    }
    func setupBar() {
        bar.frame = NSRect(x:0,y:0,width:360,height:32)
        let symbol = NSImage(systemSymbolName:"xmark",accessibilityDescription:"隐藏便签")!
        let close = CloseButton(image:symbol,target:self,action:#selector(hideNote))
        close.symbolConfiguration = NSImage.SymbolConfiguration(pointSize:12,weight:.medium)
        close.frame = NSRect(x:7,y:3,width:28,height:28)
        close.isBordered = false
        close.toolTip = "隐藏便签（⌘W）"
        bar.addSubview(close)
        for (i,name) in ["checkmark","circle.lefthalf.filled","pin","checklist"].enumerated() {
            let title = ["阅读  ⌘↩","灰度和不透明度","置顶","切换待办"][i]
            let b = NSButton(image:NSImage(systemSymbolName:name,accessibilityDescription:title)!,target:self,action:[#selector(mode),#selector(colors),#selector(pin),#selector(insertTask)][i])
            b.frame = NSRect(x:325-i*31,y:4,width:26,height:26)
            b.autoresizingMask = [.minXMargin]
            b.isBordered = false; b.toolTip = title
            if i==2 {pinButton = b}
            bar.addSubview(b)
        }
    }
    private var didInstallMainMenu = false
    func statusMenu() -> NSMenu {
        let m = NSMenu()
        func add(_ name:String,_ action:Selector,_ key:String = "") {
            let it = m.addItem(withTitle:name,action:action,keyEquivalent:key); it.target = self
        }
        if !noteHidden { add("隐藏便签",#selector(hideNote),"w") }
        else {add("显示便签",#selector(show))}
        add(note.session != nil ? "退出专注" : (note.editing ? "阅读" : "编辑"),#selector(mode),"\r")
        add(note.pinned ? "取消置顶" : "置顶",#selector(pin))
        if !note.autoSize && !noteHidden && note.session == nil {
            add("适应内容",#selector(fit))
        }
        m.addItem(.separator()); add("退出 NoteFloat",#selector(quit),"q")
        return m
    }
    func menu() {
        item?.menu = statusMenu()
        guard !didInstallMainMenu else {return}
        didInstallMainMenu = true
        let main = NSMenu()
        let appMenu = NSMenu()
        let editMenu = NSMenu(title:"编辑")
        main.addItem(withTitle:"NoteFloat",action:nil,keyEquivalent:"").submenu = appMenu
        appMenu.addItem(withTitle:"隐藏 NoteFloat",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h").target = NSApp
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle:"退出 NoteFloat",action:#selector(quit),keyEquivalent:"q").target = self
        main.addItem(withTitle:"编辑",action:nil,keyEquivalent:"").submenu = editMenu
        for (name,key,selector) in [("撤销","z","undo:"),("重做","Z","redo:"),("剪切","x","cut:"),("复制","c","copy:"),("粘贴","v","paste:"),("全选","a","selectAll:")] {
            editMenu.addItem(withTitle:name,action:NSSelectorFromString(selector),keyEquivalent:key)
        }
        editMenu.addItem(withTitle:"切换模式",action:#selector(mode),keyEquivalent:"\r").target = self
        let windowMenu = NSMenu(title:"窗口")
        main.addItem(withTitle:"窗口",action:nil,keyEquivalent:"").submenu = windowMenu
        windowMenu.addItem(withTitle:"显示便签",action:#selector(show),keyEquivalent:"").target = self
        windowMenu.addItem(withTitle:"关闭便签",action:#selector(hideNote),keyEquivalent:"w").target = self
        NSApp.mainMenu = main
    }
    func applyColor() {
        surface.fill = NSColor(white:note.gray,alpha:note.opacity)
        for case let b as NSButton in bar.subviews { b.contentTintColor = ink }
        focus.ink = ink; focus.needsDisplay = true
        if !editor.hasMarkedText() {
            editor.style(read:!note.editing,color:ink)
        }
    }
    @objc func colors(_ sender:NSButton) {
        if pop.isShown {pop.close(); return}
        let vc = NSViewController()
        vc.view = NSView(frame:NSRect(x:0,y:0,width:234,height:84))
        for i in 0...1 {
            let label = NSTextField(labelWithString:i==0 ? "灰度" : "不透明度")
            label.frame = NSRect(x:13,y:49-i*32,width:62,height:20)
            let slider = NSSlider(value:i==0 ? note.gray : note.opacity,minValue:0,maxValue:1,target:self,action:#selector(slide))
            slider.tag = i; slider.isContinuous = true
            slider.frame = NSRect(x:77,y:49-i*32,width:142,height:22)
            vc.view.addSubview(label); vc.view.addSubview(slider)
        }
        pop.contentViewController = vc; pop.behavior = .transient
        pop.show(relativeTo:sender.bounds,of:sender,preferredEdge:.maxY)
    }
    @objc func slide(_ sender:NSSlider) {
        let previousInk = ink
        if sender.tag==0 { note.gray = sender.doubleValue } else {note.opacity = sender.doubleValue}
        if previousInk == ink {
            surface.fill = NSColor(white:note.gray,alpha:note.opacity)
        } else {
            applyColor()
        }
        save()
    }
    func refresh() {
        var origin = scroll.contentView.bounds.origin
        applyColor()
        if let s = note.session, let row = editor.rows.first(where:{$0.canFocus && $0.range.location == s.index}) {
            note.editing = false
            focus.label = Editor.inline.stringByReplacingMatches(in:row.body,range:NSRange(location:0,length:(row.body as NSString).length),withTemplate:"$2")
        } else {note.session = nil}
        syncClock()
        let focused = note.session != nil
        let enteringFocus = focus.isHidden && focused
        if enteringFocus {
            listOrigin = origin
            listFrame = panel.frame
        } else if !focused, let savedOrigin = listOrigin {
            origin = savedOrigin
            listOrigin = nil
        }
        let enteringEdit = bar.isHidden && note.editing && !focused
        focus.isHidden = !focused; scroll.isHidden = focused
        bar.isHidden = !note.editing || focused
        editor.isEditable = note.editing
        editor.isSelectable = note.editing
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && (enteringFocus || enteringEdit) {
            let fade = CABasicAnimation(keyPath:"opacity")
            fade.fromValue = 0; fade.toValue = 1; fade.duration = 0.16
            (enteringFocus ? focus.layer : bar.layer)?.add(fade,forKey:"appear")
        }
        configurePin()
        pinButton.image = NSImage(systemSymbolName:note.pinned ? "pin.fill" : "pin",accessibilityDescription:"置顶")
        // Return to the original anchor when the larger timer was clamped to a screen edge.
        let restoreFrame = !focused && focusFrame == panel.frame ? listFrame : nil
        resize(anchor:restoreFrame)
        if enteringFocus { focusFrame = panel.frame }
        if !focused { listFrame = nil; focusFrame = nil }
        panel.makeFirstResponder(note.editing ? editor : nil)
        restoreScroll(origin)
        editor.rebuildTargets()
        menu(); save()
    }
    func resize(anchor:NSRect? = nil) {
        guard let lm = editor.layoutManager,let tc = editor.textContainer else {return}
        lm.ensureLayout(for:tc)
        let used = lm.usedRect(for:tc)
        let height = max(used.maxY,lm.extraLineFragmentRect.maxY)
        if note.autoSize, let screen = usableScreen {
            var r = anchor ?? panel.frame
            let top = r.maxY
            if note.session != nil {
                r.size = NSSize(width:min(max(370,focus.label.size(withAttributes:[.font:NSFont.systemFont(ofSize:23,weight:.semibold)]).width+180),screen.width*0.6),height:144)
            } else {
                r.size = NSSize(width:min(max(320,used.width+50),screen.width*0.6),height:min(max(112,height+56),screen.height*0.7))
            }
            // Keep the top left anchored on whole points. Let AppKit coalesce redraws.
            r.size.width = ceil(r.width)
            r.size.height = ceil(r.height)
            r.origin.x = max(screen.minX,min(r.origin.x,screen.maxX-r.width))
            r.origin.y = max(screen.minY,min(screen.maxY,top)-r.height)
            if !NSEqualRects(panel.frame,r) {panel.setFrame(r,display:false,animate:false)}
        }
        layout()
        editor.setFrameSize(NSSize(width:max(scroll.contentSize.width,ceil(used.width)+46),height:max(scroll.contentSize.height,ceil(height)+12)))
        restoreScroll(scroll.contentView.bounds.origin)
    }
    func select(_ row:Row,_ check:Bool) {
        if check {toggle(row); return}
        guard reading, row.canFocus else {return}
        focus.enteredAt = ProcessInfo.processInfo.systemUptime
        note.session = Session(index:row.range.location,start:Date())
        refresh()
    }
    func toggle(_ row:Row) {
        guard row.task else {return}
        editor.breakUndoCoalescing()
        setCheck(at:row.check, value:row.done ? " " : "x")
    }
    private func setCheck(at index:Int, value:String) {
        guard let store = editor.textStorage, index < store.length,
              editor.rows.contains(where:{$0.task && $0.check == index}) else {return}
        let range = NSRange(location:index,length:1)
        let old = (store.string as NSString).substring(with:range)
        let selection = editor.selectedRange()
        editor.undoManager?.registerUndo(withTarget:self) { $0.setCheck(at:index,value:old) }
        editor.undoManager?.setActionName("勾选待办")
        store.replaceCharacters(in:range,with:value)
        note.text = editor.string
        note.session = nil
        refresh()
        if NSMaxRange(selection) <= store.length {editor.setSelectedRange(selection)}
    }
    func focusAction(_ choice:Int) {
        guard var s = note.session else {return}
        if choice==2,let r = editor.rows.first(where:{$0.range.location==s.index}) {toggle(r);return}
        if choice==1 {
            s.toggle(Date())
            note.session = s
            syncClock()
            save()
            return
        }
        note.session = nil
        refresh()
    }
    func escape() {
        if note.session != nil {focusAction(0)}
        else {mode()}
    }
    @objc func mode() {
        if note.session != nil {focusAction(0);return}
        if editor.hasMarkedText() {editor.unmarkText(); note.text = editor.string}
        note.editing.toggle(); refresh()
        if noteHidden {show()}
    }
    @objc func pin() {note.pinned.toggle();refresh()}
    @objc func fit() {note.autoSize = true;resize();save();menu()}
    @objc func insertTask() {
        guard note.editing, !editor.hasMarkedText() else {return}
        let text = editor.string as NSString
        let line = text.lineRange(for:NSRange(location:editor.selectedRange().location,length:0))
        let row = editor.rows.first { $0.range.location == line.location }
        if let row, row.isSection {
            editor.setSelectedRange(NSRange(location:NSMaxRange(row.range), length:0))
            editor.doCommand(by:#selector(NSResponder.insertNewline(_:)))
            return
        }
        let pos = row?.mark.location ?? line.location
        // The checklist button toggles a prefix. Never stack a second checkbox.
        let length = row.map { $0.task || $0.bullet ? $0.mark.length : 0 } ?? 0
        let prefix = row?.task == true ? "" : "- [ ] "
        editor.insertText(prefix,replacementRange:NSRange(location:pos,length:length))
        panel.makeFirstResponder(editor)
    }
    func textView(_ textView:NSTextView, shouldChangeTextInRanges ranges:[NSValue],
                  replacementStrings strings:[String]?) -> Bool {
        guard let strings else { return true }
        return TaskSection.permits(ranges, replacements:strings, in:textView.string)
    }
    func textView(_ textView:NSTextView,doCommandBy command:Selector)->Bool {
        let selection = editor.selectedRange()
        guard textView === editor, editor.isEditable, command == #selector(NSResponder.insertNewline(_:)),
              !editor.hasMarkedText(), editor.selectedRanges.count == 1, selection.length == 0,
              let r = editor.rows.first(where:{NSMaxRange($0.range) == selection.location}),
              r.task || r.isSection else {return false}
        if r.task && r.body.trimmingCharacters(in:.whitespaces).isEmpty {
            editor.insertText("",replacementRange:r.range)
            return true
        }
        let text = editor.string as NSString
        let lineEnd = NSMaxRange(text.lineRange(for:r.range))
        let newline = lineEnd > selection.location
            ? text.substring(with:NSRange(location:selection.location,length:lineEnd-selection.location)) : "\n"
        // Start one level down from Main/Side, then keep the task's indent and bullet.
        let prefix = r.task
            ? text.substring(with:NSRange(location:r.range.location,length:r.mark.location-r.range.location+1))
            : "  -"
        editor.insertText(newline + prefix + " [ ] ",replacementRange:selection)
        return true
    }
    func textViewDidChangeSelection(_ notification:Notification) {
        editor.finishCaretLayout()
        guard let old = notification.userInfo?["NSOldSelectedCharacterRange"] as? NSValue,
              old.rangeValue.length == 0, old.rangeValue != editor.selectedRange() else { return }
        editor.invalidateCaretLine(at:old.rangeValue.location)
    }
    func textDidChange(_ notification:Notification) {
        guard !editor.hasMarkedText() else {return}
        note.text = editor.string
        editor.style(read:!note.editing,color:ink)
        resize()
        if reading { editor.rebuildTargets() }
        save()
    }
    // Disable only the order-in/out animation. Keep normal Spaces and Mission Control behavior.
    private func setNoteHidden(_ hidden:Bool) {
        let prior = panel.animationBehavior
        panel.animationBehavior = .none
        defer { panel.animationBehavior = prior }
        if noteHidden && !hidden && note.isBlank {
            // Only reset at an explicit reopen, never between keystrokes.
            if !note.editing { note.editing = true; refresh() }
            editor.breakUndoCoalescing()
            editor.insertText(TaskSection.template, replacementRange:NSRange(location:0, length:editor.string.utf16.count))
            editor.setSelectedRange(TaskSection.initialSelection)
            editor.breakUndoCoalescing()
        }
        noteHidden = hidden
        if hidden {
            if pop.isShown { pop.close() }
            editor.setHover(nil)
            panel.orderOut(nil)
        } else {
            #if !TEST
            if note.pinned && !NSApp.isActive {
                // Don't pull the user back to the app's desktop when another app owns full screen.
                // A click on the nonactivating panel will acquire keyboard focus when needed.
                panel.orderFront(nil)
            } else {
                NSApp.activate()
                panel.makeKeyAndOrderFront(nil)
            }
            #endif
            panel.makeFirstResponder(note.editing ? editor : nil)
        }
        syncClock()
        menu()
    }
    @objc func show() { setNoteHidden(false) }
    @objc func hideNote() {
        if editor.hasMarkedText() {
            editor.unmarkText()
            note.text = editor.string
            editor.style(read:false,color:ink)
            resize()
        }
        setNoteHidden(true)
        save()
    }
    @objc func quit() {NSApp.terminate(nil)}
    func windowShouldClose(_ sender:NSWindow)->Bool {hideNote();return false}
    func windowDidMove(_ notification:Notification) {
        // WindowServer can issue a burst of move notifications during Space transitions.
        // Never change the window frame or write every transient position to disk.
        moveSave?.cancel()
        let job = DispatchWorkItem { [weak self] in self?.save() }
        moveSave = job
        DispatchQueue.main.asyncAfter(deadline:.now()+0.3,execute:job)
    }
    func windowWillStartLiveResize(_ notification:Notification) {note.autoSize = false}
    func windowDidResize(_ notification:Notification) {
        if panel.inLiveResize {layout()}
    }
    func windowDidEndLiveResize(_ notification:Notification) {resize();save();menu()}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        // Reuse the single panel when the Dock icon is clicked, including after ⌘W.
        if noteHidden || !panel.isVisible || !panel.isKeyWindow { show() }
        return false
    }
    func applicationWillTerminate(_ notification:Notification) {
        if editor.hasMarkedText() {editor.unmarkText(); note.text = editor.string}
        save()
    }
    func save() {
        guard ready else {return}
        moveSave?.cancel(); moveSave = nil
        note.frame = NSStringFromRect(panel.frame)
        do {
            let data = try JSONEncoder.sorted.encode(note)
            if data == lastSaved {return}
            try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try data.write(to:file,options:.atomic)
            lastSaved = data
            item?.button?.title = ""
        } catch { item?.button?.title = "保存失败"; NSLog("%@",error.localizedDescription) }
    }
}
let application = NSApplication.shared
let delegate = App()
application.delegate = delegate
#if TEST
if CommandLine.arguments.contains("--saved-newline") {
    var saved = Note()
    saved.text = "\n"
    try JSONEncoder().encode(saved).write(to:delegate.file)
}
delegate.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification))
#else
application.setActivationPolicy(.regular)
application.run()
#endif
