import AppKit
@main final class Host: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static let host = Host()
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.delegate = host
        app.run()
    }
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:680,height:410),styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
    func applicationDidFinishLaunching(_ n:Notification) {
        window.title = "NoteFloat · 全屏测试"
        window.backgroundColor = NSColor(white:0.22,alpha:1)
        let label = NSTextField(labelWithString:"NoteFloat   /   全屏测试")
        label.textColor = .lightGray
        label.frame = NSRect(x:36,y:34,width:300,height:28)
        window.contentView?.addSubview(label)
        window.collectionBehavior = [.fullScreenPrimary]
        window.delegate = self
        window.center()
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.6) { self.window.toggleFullScreen(nil) }
        DispatchQueue.main.asyncAfter(deadline:.now()+12) {NSApp.terminate(nil)}
    }
    func report(_ state:String) {
        print("host",state,"active:",NSApp.isActive,"full:",window.styleMask.contains(.fullScreen),"space:",window.isOnActiveSpace,"visible:",window.occlusionState.contains(.visible))
        if state.hasPrefix("at "), window.styleMask.contains(.fullScreen), window.isOnActiveSpace, window.occlusionState.contains(.visible) {
            FileManager.default.createFile(atPath:Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(state).path,contents:Data())
        }
        fflush(stdout)
    }
    func windowDidEnterFullScreen(_ n:Notification) {
        FileManager.default.createFile(atPath:Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("entered").path,contents:Data())
        report("entered")
        for i in [0.8,2.0,3.2,4.4] {
            DispatchQueue.main.asyncAfter(deadline:.now()+i) { self.report("at \(i)") }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+4.8) { self.window.toggleFullScreen(nil) }
    }
    func windowDidExitFullScreen(_ n:Notification) {
        report("exited")
        NSApp.terminate(nil)
    }
}
