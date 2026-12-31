import SwiftUI
import AppKit

@main
final class AlbumApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?
    private var reader: Reader?
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AlbumApp()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        let model = Reader()
        reader = model
        let mainMenu = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle:"关于图册译读", action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle:"退出图册译读",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)
        let view = NSMenu(title:"阅读")
        view.addItem(withTitle:"切换全屏",action:#selector(NSWindow.toggleFullScreen(_:)),keyEquivalent:"f").keyEquivalentModifierMask = [.control,.command]
        view.addItem(withTitle:"关闭",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let controls = NSMenuItem()
        controls.submenu = view
        mainMenu.addItem(controls)
        NSApp.mainMenu = mainMenu
        let w = NSWindow(contentRect:NSRect(x:0,y:0,width:1100,height:706),
                         styleMask:[.titled,.resizable,.closable,.miniaturizable],backing:.buffered,defer:false)
        w.title = "图册译读"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.backgroundColor = NSColor(Color.paper)
        w.delegate = self
        w.isReleasedWhenClosed = false
        w.isRestorable = false
        w.contentView = NSHostingView(rootView:Root(reader:model))
        w.setContentSize(.init(width:1100,height:706))
        w.contentMinSize = NSSize(width:920,height:610)
        w.center()
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    @MainActor func windowWillClose(_ notification: Notification) { reader?.end(wait:true) }
    @MainActor func applicationWillTerminate(_ notification: Notification) { reader?.end(wait:true) }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
