import AppKit
extension App {
    func probeFullScreen() {
        panel.center()
        let dir = Bundle.main.bundleURL.deletingLastPathComponent()
        let editorText = "NoteFloat · 全屏输入"
        var inputOK = false
        let host = Process()
        host.executableURL = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Host.app/Contents/MacOS/Host")
        host.standardOutput = FileHandle.standardOutput
        let start = Date()
        var phase = 0
        var fullStart:Date?
        var last = ""
        var before = false, hidden = false, reopened = false, rePinned = false
        try! host.run()
        Timer.scheduledTimer(withTimeInterval:0.1,repeats:true) { timer in
            let p = self.panel
            let now = Date()
            let visible = p.isVisible && p.isOnActiveSpace && p.occlusionState.contains(.visible)
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let foreground = front == host.processIdentifier ? "Host" : front == ProcessInfo.processInfo.processIdentifier ? "Probe" : "other"
            let key = "front=\(foreground) step=\(phase) ordered=\(p.isVisible) onSpace=\(p.isOnActiveSpace) visible=\(p.occlusionState.contains(.visible)) active=\(NSApp.isActive) level=\(p.level.rawValue)"
            if key != last {
                print("panel",String(format:"%.1f",now.timeIntervalSince(start)),key)
                fflush(stdout)
                last = key
            }
            if fullStart == nil && FileManager.default.fileExists(atPath:Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("entered").path) {fullStart = now}
            if let fullStart {
                let delay = now.timeIntervalSince(fullStart)
                if delay > 0.75 && phase == 0 { before = visible; self.hideNote(); phase = 1 }
                if delay > 1.2 && phase == 1 { hidden = !p.isVisible; self.show(); phase = 2 }
                if delay > 2.15 && phase == 2 {
                    reopened = visible
                    self.editor.insertText("\n" + editorText,replacementRange:NSRange(location:self.editor.string.utf16.count,length:0))
                    inputOK = p.firstResponder === self.editor && self.note.text.hasSuffix("\n" + editorText)
                    self.pin()
                    phase = 3
                }
                if delay > 2.8 && phase == 3 { self.pin(); phase = 4 }
                if delay > 4.15 && phase == 4 { rePinned = visible; phase = 5 }
            }
            if !host.isRunning || now.timeIntervalSince(start)>15 {
                timer.invalidate()
                print("RESULT: fullScreen=\(fullStart != nil) pinned=\(before) hidden=\(hidden) reopened=\(reopened) rePinned=\(rePinned)")
                let fullStayedVisible = ["at 0.8","at 2.0","at 3.2","at 4.4"].allSatisfy {
                    FileManager.default.fileExists(atPath:dir.appendingPathComponent($0).path)
                }
                print("input=\(inputOK), host stayed on full-screen Space=\(fullStayedVisible)")
                if fullStayedVisible && before && hidden && reopened && rePinned && inputOK {
                    FileManager.default.createFile(atPath:dir.appendingPathComponent("pass").path,contents:Data())
                }
                fflush(stdout)
                NSApp.terminate(nil)
            }
        }
    }
}
