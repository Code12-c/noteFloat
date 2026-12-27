import AppKit

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { !isFloatingPanel }
    var escape: (() -> Void)?
    var shortcut: ((String) -> Void)?
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command,.shift,.option,.control]) == .command,
           let key = event.charactersIgnoringModifiers, ["w","q","\r"].contains(key) {
            shortcut?(key); return true
        }
        return super.performKeyEquivalent(with:event)
    }
    override func sendEvent(_ event: NSEvent) {
        // Ordinary, unpinned clicks should still bring NoteFloat and its app menu forward.
        if !isFloatingPanel && !NSApp.isActive && event.type == .leftMouseDown {
            NSApp.activate()
        }
        if event.type == .keyDown && event.keyCode == 53 && (firstResponder as? NSTextView)?.hasMarkedText() != true {
            if !event.isARepeat {escape?()}; return
        }
        super.sendEvent(event)
    }
}

final class CloseButton: NSButton {
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}
}

final class Surface: NSView {
    var fill:NSColor? {
        didSet { if fill != oldValue {needsDisplay = true} }
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let fill else {return}
        fill.setFill()
        NSBezierPath(roundedRect:bounds,xRadius:16,yRadius:16).fill()
    }
    var layoutChildren: (() -> Void)?
    override var isFlipped: Bool { true }
    override func layout() { super.layout(); layoutChildren?() }
    override func mouseDown(with event:NSEvent) {
        window?.performDrag(with:event)
    }
}

final class Editor: NSTextView {
    var rows = [Row]()
    var ink = NSColor.white
    var hit: ((Row,Bool) -> Void)?
    var edit: (() -> Void)?
    static let inline = try! NSRegularExpression(pattern:#"(\*\*|~~|==|`|\*)(.+?)\1"#)
    func style(read:Bool, color:NSColor) {
        guard let store = textStorage else { return }
        ink = color
        rows = Row.parse(string)
        let p = NSMutableParagraphStyle()
        // Each row is a paragraph. Keep the gap outside TextKit's insertion rect
        // so AppKit can draw and erase the same caret, including on blank lines.
        p.paragraphSpacing = 7
        p.lineBreakMode = .byClipping
        let font = NSFont.systemFont(ofSize:16)
        let normal:[NSAttributedString.Key:Any] = [.font:font,.foregroundColor:ink,.paragraphStyle:p]
        store.beginEditing()
        store.setAttributes(normal,range:NSRange(location:0,length:store.length))
        for r in rows {
            if r.heading > 0 {
                store.addAttribute(.font,value:NSFont.systemFont(ofSize:CGFloat(max(16,21-r.heading)),weight:.semibold),range:r.range)
            } else if r.isSection {
                store.addAttribute(.font,value:NSFont.systemFont(ofSize:16,weight:.semibold),range:r.range)
            }
            if read && r.mark.length > 0 {
                store.addAttribute(.foregroundColor,value:NSColor.clear,range:r.mark)
            }
            let start = NSMaxRange(r.mark)
            if r.done && read && !r.body.isEmpty {
                let b = NSRange(location:start,length:NSMaxRange(r.range)-start)
                store.addAttribute(.strikethroughStyle,value:1,range:b)
                store.addAttribute(.foregroundColor,value:ink.withAlphaComponent(0.52),range:b)
            }
            for m in Self.inline.matches(in:string,range:NSRange(location:start,length:NSMaxRange(r.range)-start)) {
                let body = m.range(at:2)
                let symbol = (string as NSString).substring(with:m.range(at:1))
                switch symbol {
                case "**": store.addAttribute(.font,value:NSFont.boldSystemFont(ofSize:16),range:body)
                case "*": store.addAttribute(.obliqueness,value:0.16,range:body)
                case "~~": store.addAttribute(.strikethroughStyle,value:1,range:body)
                case "==": store.addAttribute(.backgroundColor,value:ink.withAlphaComponent(0.18),range:body)
                default: store.addAttribute(.font,value:NSFont.monospacedSystemFont(ofSize:15,weight:.regular),range:body)
                }
                if read {
                    store.addAttribute(.foregroundColor,value:NSColor.clear,range:m.range(at:1))
                    store.addAttribute(.foregroundColor,value:NSColor.clear,range:NSRange(location:NSMaxRange(body),length:m.range(at:1).length))
                }
            }
        }
        store.endEditing()
        typingAttributes = normal
        if insertionPointColor != ink { insertionPointColor = ink }
        finishCaretLayout()
        needsDisplay = true
    }

    // TextKit may still report the previous row for the extra fragment after a
    // trailing newline. Resolve it before AppKit positions the insertion point.
    func finishCaretLayout() {
        guard selectedRange().location == textStorage?.length, !hasMarkedText(),
              let container = textContainer else { return }
        layoutManager?.ensureLayout(for:container)
    }

    struct Target {
        let row:Row
        let check:Bool
        let rect:NSRect
        // The play triangle is part of the action, even after the pointer leaves the letters.
        var hitRect:NSRect {
            check ? rect : NSRect(x:rect.minX,y:rect.minY,width:rect.width+16,height:rect.height)
        }
    }
    private(set) var targets = [Target]()
    private var tracking:NSTrackingArea?
    private(set) var hovered:Target?
    func rebuildTargets() {
        targets.removeAll()
        if !isEditable, let lm = layoutManager, let tc = textContainer {
            for row in rows where row.task {
                let box = marker(row)
                targets.append(Target(row:row,check:true,rect:box.insetBy(dx:-4,dy:-3)))
                guard row.canFocus else {continue}
                let start = NSMaxRange(row.mark)
                let content = row.body.trimmingCharacters(in:.whitespaces)
                let range = (string as NSString).range(of:content,options:.literal,range:NSRange(location:start,length:NSMaxRange(row.range)-start))
                let glyphs = lm.glyphRange(forCharacterRange:range,actualCharacterRange:nil)
                let r = lm.boundingRect(forGlyphRange:glyphs,in:tc)
                let x = max(box.maxX+5,textContainerOrigin.x+r.minX-4)
                let width = max(1,textContainerOrigin.x+r.maxX+5-x)
                targets.append(Target(row:row,check:false,rect:NSRect(x:x,y:box.midY-12,width:width,height:24)))
            }
        }
        window?.invalidateCursorRects(for:self)
        updateHover()
    }
    func target(at point:NSPoint) -> Target? {
        targets.first { $0.hitRect.contains(point) }
    }
    override func resetCursorRects() {
        if isEditable { super.resetCursorRects(); return }
        for t in targets where t.hitRect.intersects(visibleRect) {
            addCursorRect(t.hitRect.intersection(visibleRect),cursor:.pointingHand)
        }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {removeTrackingArea(tracking)}
        let area = NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited,.mouseMoved],owner:self,userInfo:nil)
        tracking = area
        addTrackingArea(area)
        updateHover()
    }
    func updateHover() {
        guard let window else {return}
        let p = convert(window.mouseLocationOutsideOfEventStream,from:nil)
        setHover(visibleRect.contains(p) ? target(at:p) : nil)
    }
    func setHover(_ value:Target?) {
        if hovered?.rect == value?.rect && hovered?.row.range == value?.row.range {return}
        hovered = value
        needsDisplay = true
    }
    override func mouseEntered(with event:NSEvent) { updateHover() }
    override func mouseMoved(with event:NSEvent) {
        if isEditable { super.mouseMoved(with:event); return }
        setHover(target(at:convert(event.locationInWindow,from:nil)))
    }
    override func mouseExited(with event:NSEvent) {setHover(nil)}
    func drawHover() {
        guard let t = hovered, !isEditable else {return}
        ink.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect:t.rect,xRadius:6,yRadius:6).fill()
        let x = t.rect.maxX+5, y = t.rect.midY
        if !t.check && x+9 < visibleRect.maxX {
            ink.withAlphaComponent(0.8).setFill()
            let play = NSBezierPath()
            play.move(to:NSPoint(x:x,y:y-5))
            play.line(to:NSPoint(x:x+8,y:y))
            play.line(to:NSPoint(x:x,y:y+5))
            play.close(); play.fill()
        }
    }
    func marker(_ r:Row) -> NSRect {
        guard let lm = layoutManager, let container = textContainer else {return .zero}
        let glyphs = lm.glyphRange(forCharacterRange:r.mark,actualCharacterRange:nil)
        guard glyphs.length > 0 else { return .zero }
        let rect = lm.boundingRect(forGlyphRange:glyphs,in:container)
        let line = lm.lineFragmentRect(forGlyphAt:glyphs.location,effectiveRange:nil)
        let baseline = line.minY + lm.location(forGlyphAt:glyphs.location).y
        let font = NSFont.systemFont(ofSize:16)
        let center = baseline - (font.ascender + font.descender)/2
        return NSRect(x:textContainerOrigin.x + rect.minX,y:(textContainerOrigin.y + center-9).rounded(),width:18,height:18)
    }
    // The old insertion point can belong to the extra empty line after a final Return.
    // Repaint that row as well as the one AppKit schedules for the new selection.
    func invalidateCaretLine(at position: Int) {
        guard let layout = layoutManager, let store = textStorage, position <= store.length else { return }
        let line: NSRect
        if position == store.length && layout.extraLineFragmentTextContainer != nil {
            line = layout.extraLineFragmentUsedRect
        } else {
            guard store.length > 0 else { return }
            let glyph = layout.glyphIndexForCharacter(at:min(position, store.length - 1))
            line = layout.lineFragmentUsedRect(forGlyphAt:glyph, effectiveRange:nil)
        }
        let row = NSRect(x:visibleRect.minX, y:textContainerOrigin.y + line.minY,
                         width:visibleRect.width, height:line.height)
        let dirty = row.insetBy(dx:0, dy:-1).intersection(visibleRect)
        if !dirty.isEmpty { setNeedsDisplay(dirty) }
    }

    override func draw(_ rect:NSRect) {
        // The editor has its own transparent layer above the note's gray surface.
        if let context = NSGraphicsContext.current, context.isDrawingToScreen {
            context.cgContext.clear(rect)
        }
        drawHover()
        super.draw(rect)
        guard !isEditable else {return}
        for r in rows where r.mark.length > 0 && r.heading == 0 {
            let b = marker(r)
            guard b.intersects(rect) else {continue}
            ink.withAlphaComponent(0.72).set()
            if r.task {
                let box = NSBezierPath(roundedRect:b.insetBy(dx:1,dy:1),xRadius:5,yRadius:5)
                box.lineWidth = 1.5; box.stroke()
                if r.done {
                    let tick = NSBezierPath()
                    tick.move(to:NSPoint(x:b.minX+5,y:b.minY+9))
                    tick.line(to:NSPoint(x:b.minX+8,y:b.minY+12))
                    tick.line(to:NSPoint(x:b.minX+13,y:b.minY+6))
                    tick.lineWidth = 1.8; tick.lineCapStyle = .round; tick.stroke()
                }
            } else if r.bullet {
                NSBezierPath(ovalIn:NSRect(x:b.minX,y:b.midY-2,width:4,height:4)).fill()
            } else { NSBezierPath(rect:NSRect(x:b.minX,y:b.minY,width:2,height:18)).fill() }
        }
    }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func mouseDown(with event:NSEvent) {
        if isEditable { super.mouseDown(with:event); return }
        let p = convert(event.locationInWindow,from:nil)
        window?.makeKey()
        if let t = target(at:p) {
            if event.clickCount == 1 { hit?(t.row,t.check) }
            return
        }
        if event.clickCount >= 2 { edit?(); return }
        window?.performDrag(with:event)
    }
}

final class Focus: NSView {
    var ink = NSColor.white
    var label = ""
    var session:Session?
    var action: ((Int)->Void)?
    var enteredAt:TimeInterval = -.infinity
    var edit: (() -> Void)?
    var timerRect:NSRect { NSRect(x:center.x-43,y:center.y-43,width:86,height:86) }
    var isPaused:Bool { session?.start == nil }
    override func resetCursorRects() {
        addCursorRect(timerRect,cursor:.pointingHand)
        addCursorRect(NSRect(x:11,y:center.y-18,width:36,height:36),cursor:.pointingHand)
    }
    override var isFlipped:Bool { true }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}
    var center:NSPoint { NSPoint(x:bounds.width-61,y:bounds.midY) }
    override func draw(_ dirtyRect:NSRect) {
        guard let session else {return}
        let now = session.seconds(Date())
        let c = center
        let track = NSBezierPath(ovalIn:NSRect(x:c.x-39,y:c.y-39,width:78,height:78))
        ink.withAlphaComponent(0.16).set(); track.lineWidth = 3; track.stroke()
        ink.set()
        let arc = NSBezierPath()
        arc.appendArc(withCenter:c,radius:39,startAngle:-90,endAngle:-90+now.truncatingRemainder(dividingBy:60)*6)
        arc.lineCapStyle = .round; arc.lineWidth = 3; arc.stroke()
        let t = Int(now)
        let time = t<3600 ? String(format:"%02d:%02d",t/60,t%60) : String(format:"%d:%02d:%02d",t/3600,t/60%60,t%60)
        let a:[NSAttributedString.Key:Any] = [.font:NSFont.monospacedDigitSystemFont(ofSize:t<3600 ? 18 : 13,weight:.medium),.foregroundColor:ink]
        let sz = time.size(withAttributes:a)
        time.draw(at:NSPoint(x:c.x-sz.width/2,y:c.y-sz.height/2-8),withAttributes:a)
        let iconY = c.y + 15
        if isPaused {
            let play = NSBezierPath()
            play.move(to:NSPoint(x:c.x-3.5,y:iconY-5))
            play.line(to:NSPoint(x:c.x+5.5,y:iconY))
            play.line(to:NSPoint(x:c.x-3.5,y:iconY+5))
            play.close()
            play.fill()
        } else {
            for x in [c.x-4,c.x+1] {
                let bar = NSRect(x:x,y:iconY-5,width:3,height:10)
                NSBezierPath(roundedRect:bar,xRadius:1,yRadius:1).fill()
            }
        }
        let box = NSBezierPath(roundedRect:NSRect(x:19,y:c.y-10,width:20,height:20),xRadius:6,yRadius:6)
        box.lineWidth = 2; box.stroke()
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byTruncatingTail
        let attrs:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:23,weight:.semibold),.foregroundColor:ink,.paragraphStyle:p]
        let size = NSSize(width:bounds.width-166,height:bounds.height-18)
        let options:NSString.DrawingOptions = [.usesLineFragmentOrigin,.truncatesLastVisibleLine]
        let h = min(size.height,label.boundingRect(with:size,options:options,attributes:attrs).height.rounded(.up))
        label.draw(with:NSRect(x:52,y:c.y-h/2,width:size.width,height:h),options:options,attributes:attrs)
    }
    override func mouseDown(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        window?.makeKey()
        // Timer clicks take precedence over the double-click gesture used to edit a task.
        if timerRect.contains(p) {
            action?(1)
            return
        }
        if event.clickCount >= 2 && event.timestamp-enteredAt <= NSEvent.doubleClickInterval {
            edit?(); return
        }
        if NSRect(x:11,y:center.y-18,width:36,height:36).contains(p) {action?(2)}
        else if event.clickCount==2 {action?(0)}
        else {window?.performDrag(with:event)}
    }
}
