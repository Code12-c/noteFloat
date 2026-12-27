import AppKit

// Load isolated rendering fixtures without treating them as user edits.
func loadFixture(_ text:String, into app:App) {
    let e = app.editor
    e.string = text
    e.setSelectedRange(NSRange(location:text.utf16.count, length:0))
    app.textDidChange(Notification(name:NSText.didChangeNotification, object:e))
}

func exerciseSections(_ app: App) throws {
    let e = app.editor
    let newline = #selector(NSResponder.insertNewline(_:))
    func replace(_ text: String) {
        loadFixture(text, into:app)
    }
    func type(_ text: String) { e.insertText(text, replacementRange:e.selectedRange()) }
    func pressReturn() { e.doCommand(by:newline) }

    precondition(e.string == "Main\nSide" && e.selectedRange() == NSRange(location:4, length:0))
    var saved = try JSONDecoder().decode(Note.self, from:Data(contentsOf:app.file))
    precondition(saved.text == e.string)
    let start = e.selectedRange()
    for blank in ["", "\n", "\r\n", " \t\n\n", "\u{3000}"] {
        saved.text = blank
        saved.editing = false
        precondition(saved.prepareForOpening() == start && saved.text == e.string && saved.editing)
    }
    saved.text = "旧便签\n- [ ] Keep"
    saved.session = Session(index:4)
    precondition(saved.prepareForOpening() == nil && saved.text == "Main\n旧便签\n- [ ] Keep\nSide" && saved.session?.index == 9)

    _ = saved.prepareForOpening()
    precondition(saved.text == "Main\n旧便签\n- [ ] Keep\nSide" && saved.session?.index == 9)
    for pos in [0, 1, 4, 5, 6, 9] {
        e.setSelectedRange(NSRange(location:pos, length:0))
        e.deleteBackward(nil)
        e.deleteForward(nil)
        type("改")
        precondition(e.string == TaskSection.template && app.note.text == e.string)
    }
    e.selectAll(nil)
    e.deleteBackward(nil)
    precondition(e.string == TaskSection.template)
    e.selectAll(nil)
    type("paste over everything")
    precondition(e.string == TaskSection.template)
    e.setSelectedRange(start)
    print("PASS: protected section labels, line boundaries, select-all and replacement")

    let manager = e.undoManager!
    let grouped = manager.groupsByEvent
    manager.groupsByEvent = false
    manager.beginUndoGrouping()
    pressReturn()
    manager.endUndoGrouping()
    manager.undo()
    precondition(e.string == "Main\nSide" && e.selectedRange() == start && app.note.text == e.string)
    manager.redo()
    precondition(e.string == "Main\n  - [ ] \nSide" && e.selectedRange().location == 13)
    manager.groupsByEvent = grouped
    manager.removeAllActions()

    replace(TaskSection.template)
    e.setSelectedRange(NSRange(location:6,length:0))
    e.setMarkedText("拼", selectedRange:NSRange(location:1,length:0), replacementRange:e.selectedRange())
    precondition(e.string == TaskSection.template, "Marked text changed the heading")
    e.unmarkText()
    e.setSelectedRange(NSRange(location:6,length:0))
    app.insertTask()
    precondition(e.string == "Main\nSide\n  - [ ] ")
    type("正常编辑")
    e.deleteBackward(nil)
    precondition(e.string == "Main\nSide\n  - [ ] 正常编")
    e.setSelectedRange(NSRange(location:3,length:8))
    e.deleteBackward(nil)
    precondition(e.string == "Main\nSide\n  - [ ] 正常编")
    for fromReading in [false, true] {
        replace("\n")
        precondition(e.string == "\n")
        if fromReading { app.mode() }
        app.hideNote()
        app.show()
        precondition(e.isEditable && e.string == "Main\nSide" && e.selectedRange() == start)
        let reopened = try JSONDecoder().decode(Note.self, from:Data(contentsOf:app.file))
        precondition(reopened.text == e.string && reopened.editing)
    }

    replace("Main\nSide")
    e.setSelectedRange(NSRange(location:2, length:0))
    precondition(!app.textView(e, doCommandBy:newline))
    e.setSelectedRange(NSRange(location:4, length:1))
    precondition(!app.textView(e, doCommandBy:newline))
    for text in ["Main task", "- Side", "> Main", "## Other", "  Side"] {
        replace(text)
        precondition(!app.textView(e, doCommandBy:newline))
    }
    replace("# Main\r\n## Side")
    e.setSelectedRange(NSRange(location:6, length:0))
    pressReturn()
    precondition(e.string == "# Main\r\n  - [ ] \r\n## Side")
    e.setSelectedRange(NSRange(location:e.string.utf16.count, length:0))
    pressReturn()
    precondition(e.string.hasSuffix("## Side\n  - [ ] "))
    replace("Main\nSide")
    e.setSelectedRange(NSRange(location:4, length:0))
    pressReturn()
    precondition(e.string == "Main\n  - [ ] \nSide" && e.selectedRange().location == 13)
    type("复习 C 📚")
    pressReturn()
    precondition(e.string == "Main\n  - [ ] 复习 C 📚\n  - [ ] \nSide")
    pressReturn()
    precondition(e.string == "Main\n  - [ ] 复习 C 📚\n\nSide")
    e.setSelectedRange(NSRange(location:e.string.utf16.count, length:0))
    pressReturn()
    type("Read **Swift**")
    precondition(e.string.hasSuffix("Side\n  - [ ] Read **Swift**"))
    app.mode()
    precondition(app.reading && e.targets.count == 4 && !app.textView(e, doCommandBy:newline))
    let side = e.rows.last!
    app.select(side, false)
    precondition(app.focus.label == "Read Swift")
    app.focusAction(2)
    precondition(e.rows.last!.done && !e.rows[1].done && e.string == app.note.text)
    let restored = try JSONDecoder().decode(Note.self, from:Data(contentsOf:app.file))
    precondition(restored.text == e.string && restored.session == nil)
    app.mode()
    precondition(e.isEditable)
    print("PASS: new and saved notes, Main/Side, Return, undo/redo, indentation, selection, focus and completion")
}

// Repaint through the editor's own layer. The test must not erase the caret for it.
private func checkCaretPixels(_ e: Editor, _ rect: NSRect, scale: Int) {
    let width = 8 * scale, height = Int(ceil(rect.height + 24)) * scale
    let image = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:width, pixelsHigh:height,
        bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false, colorSpaceName:.deviceRGB,
        bytesPerRow:0, bitsPerPixel:0)!
    let context = NSGraphicsContext(bitmapImageRep:image)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.clear(CGRect(x:0, y:0, width:width, height:height))
    cg.translateBy(x:0, y:CGFloat(height))
    cg.scaleBy(x:CGFloat(scale), y:-CGFloat(scale))
    cg.translateBy(x:3 - floor(rect.minX), y:8 - floor(rect.minY))
    var caret = rect
    caret.size.width = 1 / CGFloat(scale)
    func pixels() -> Data { Data(bytes:image.bitmapData!, count:height * image.bytesPerRow) }
    func repaint() {
        cg.saveGState()
        cg.clip(to:caret.integral)
        e.layer!.draw(in:cg)
        cg.restoreGState()
    }
    repaint()
    let textOnly = pixels()
    e.drawInsertionPoint(in:caret, color:e.insertionPointColor, turnedOn:true)
    precondition(pixels() != textOnly, "Missing caret at \(e.selectedRange())")
    e.drawInsertionPoint(in:caret, color:e.insertionPointColor, turnedOn:false)
    repaint()
    precondition(pixels() == textOnly, "Stray caret pixels at \(e.selectedRange()) on \(scale)x")
}

func exerciseCaret(_ app: App) {
    let e = app.editor, layout = e.layoutManager!
    loadFixture("", into:app)
    exerciseBlankLineMovement(e)
    let samples = ["", "\n", "A\n\nB", "中文\r\n\r\nEnglish\r\n", "Main\n  - [ ] 中英 📚\nSide",
                   "# 标题\n**Bold** and `code`\n\n", "e\u{301} 👩‍💻\n下一行"]
    var count = 0
    for sample in samples {
        loadFixture(sample, into:app)
        if sample == "A\n\nB" {
            let blank = NSRange(location:2, length:0)
            e.setSelectedRange(blank)
            for _ in 0..<5 {
                app.mode()
                app.mode()
                app.hideNote()
                app.show()
                precondition(e.selectedRange() == blank && e.string == sample && !app.panel.isVisible)
            }
        }
        for index in sample.indices + [sample.endIndex] {
            let pos = index.utf16Offset(in:sample)
            e.setSelectedRange(NSRange(location:pos, length:0))
            let screenRect = e.firstRect(forCharacterRange:e.selectedRange(), actualRange:nil)
            let rect = e.convert(app.panel.convertFromScreen(screenRect), from:nil)
            let line: NSRect
            if sample.isEmpty || (pos == sample.utf16.count && layout.extraLineFragmentTextContainer != nil) {
                line = layout.extraLineFragmentUsedRect
            } else {
                let glyph = layout.glyphIndexForCharacter(at:min(pos, sample.utf16.count - 1))
                line = layout.lineFragmentUsedRect(forGlyphAt:glyph, effectiveRange:nil)
            }
            let x = pos == sample.utf16.count ? line.maxX
                : layout.location(forGlyphAt:layout.glyphIndexForCharacter(at:pos)).x
            precondition(abs(rect.minX - (x + e.textContainerOrigin.x)) < 0.5)
            precondition(rect.height > 0 && abs(rect.minY - (line.minY + e.textContainerOrigin.y)) < 0.5)
            precondition(abs(rect.height - line.height) < 0.5, "Spacing included in caret at \(pos)")
            if sample == "A\n\nB" {
                precondition(rect.height == layout.defaultLineHeight(for:NSFont.systemFont(ofSize:16)))
            }
            for scale in [1, 2] { checkCaretPixels(e, rect, scale:scale) }
            count += 1
        }
    }
    precondition(!app.panel.isVisible)
    print("PASS: \(count) caret positions at 1x and 2x, blank lines, CRLF, headings, CJK, emoji and inline code")
}

// Read the position during selection changes as well as after typing and restyling.
// Checking only the final position misses a jump back up to the preceding row.
private func exerciseBlankLineMovement(_ editor: Editor) {
    func y() -> CGFloat {
        let screen = editor.firstRect(forCharacterRange:editor.selectedRange(), actualRange:nil)
        return editor.convert(editor.window!.convertFromScreen(screen), from:nil).minY
    }
    let first = y()
    var positions: [CGFloat] = []
    let center = NotificationCenter.default
    let observer = center.addObserver(forName:NSTextView.didChangeSelectionNotification,
                                      object:editor, queue:nil) { _ in positions.append(y()) }
    defer { center.removeObserver(observer) }
    func move(_ command:Selector, to target:CGFloat) {
        positions.removeAll()
        editor.doCommand(by:command)
        precondition(!positions.isEmpty && positions.allSatisfy { abs($0-target) < 0.5 },
                     "Unexpected intermediate positions \(positions), expected \(target)")
        precondition(abs(y()-target) < 0.5)
        editor.style(read:false, color:editor.ink)
        precondition(abs(y()-target) < 0.5, "Caret jumped during styling")
    }
    let next = first + editor.layoutManager!.defaultLineHeight(for:NSFont.systemFont(ofSize:16)) + 7
    move(#selector(NSResponder.insertNewline(_:)), to:next)
    for _ in 0..<10 {
        move(#selector(NSResponder.moveUp(_:)), to:first)
        move(#selector(NSResponder.moveDown(_:)), to:next)
    }
    move(#selector(NSResponder.insertNewline(_:)), to:next + (next-first))
    move(#selector(NSResponder.deleteBackward(_:)), to:next)
    move(#selector(NSResponder.deleteBackward(_:)), to:first)
    print("PASS: single-step caret movement through Return, arrows, restyling and Backspace")
}
