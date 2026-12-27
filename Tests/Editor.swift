import AppKit

func exerciseSections(_ app: App) throws {
    let e = app.editor
    let newline = #selector(NSResponder.insertNewline(_:))
    func replace(_ text: String) {
        e.insertText(text, replacementRange:NSRange(location:0, length:e.string.utf16.count))
    }
    func type(_ text: String) { e.insertText(text, replacementRange:e.selectedRange()) }
    func pressReturn() { e.doCommand(by:newline) }

    precondition(e.string == "Main\nSide" && e.selectedRange() == NSRange(location:4, length:0))
    var saved = try JSONDecoder().decode(Note.self, from:Data(contentsOf:app.file))
    precondition(saved.text == e.string)
    saved.text = ""
    let start = saved.prepareForOpening()
    precondition(saved.text == e.string && start == e.selectedRange())
    saved.text = "旧便签\n- [ ] Keep"
    saved.session = Session(index:4)
    precondition(saved.prepareForOpening() == nil && saved.text == "旧便签\n- [ ] Keep" && saved.session?.index == 4)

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

// Simulate a backing-store repaint limited to the rectangle reported by TextKit.
// A caret drawn past that boundary leaves pixels behind when it blinks or moves.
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
    func hasInk() -> Bool {
        for y in 0..<height {
            let row = image.bitmapData!.advanced(by:image.bytesPerRow * y)
            for x in 0..<width where row[4 * x + 3] != 0 { return true }
        }
        return false
    }
    e.drawInsertionPoint(in:caret, color:e.insertionPointColor, turnedOn:true)
    precondition(hasInk(), "Missing caret at \(e.selectedRange())")
    e.drawInsertionPoint(in:caret, color:e.insertionPointColor, turnedOn:false)
    cg.clear(caret.integral)
    precondition(!hasInk(), "Stray caret pixels at \(e.selectedRange()) on \(scale)x")
}

func exerciseCaret(_ app: App) {
    let e = app.editor, layout = e.layoutManager!
    let samples = ["", "\n", "A\n\nB", "中文\r\n\r\nEnglish\r\n", "Main\n  - [ ] 中英 📚\nSide",
                   "# 标题\n**Bold** and `code`\n\n", "e\u{301} 👩‍💻\n下一行"]
    var count = 0
    for sample in samples {
        e.insertText(sample, replacementRange:NSRange(location:0, length:e.string.utf16.count))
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
