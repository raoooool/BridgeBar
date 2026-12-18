import AppKit
import SwiftUI

final class Delegate:NSObject,NSApplicationDelegate {
    let model = Model()
    var item: NSStatusItem!
    let popover = NSPopover()
    var settingsWindow:NSWindow?
    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = NSHostingController(rootView:Panel(model:model){[weak self] in self?.configure()})
        model.changed = { [weak self] in self?.updateIcon() }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(resume),name:NSWorkspace.didWakeNotification,object:nil)
        model.start()
        updateIcon()
        if !model.settings.configured {configure()}
    }
    func updateIcon() {
        let symbol = model.healthy ? "point.3.connected.trianglepath.dotted" : "antenna.radiowaves.left.and.right"
        item.button?.image = NSImage(systemSymbolName:symbol,accessibilityDescription:"BridgeBar") ?? NSImage(systemSymbolName:"network",accessibilityDescription:"BridgeBar")
        item.button?.toolTip = "BridgeBar · \(model.discovery) · \(model.channel)"
    }
    @objc func resume() {model.resume()}
    @objc func toggle() {
        guard let button = item.button else {return}
        if popover.isShown {popover.performClose(nil);return}
        popover.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
    }
    func configure() {
        popover.performClose(nil)
        NSApp.activate(ignoringOtherApps:true)
        if let w = settingsWindow,w.isVisible {w.makeKeyAndOrderFront(nil);return}
        let w = NSWindow(contentRect:.zero,styleMask:[.titled,.closable],backing:.buffered,defer:false)
        w.isReleasedWhenClosed = false
        w.title = "BridgeBar"
        w.contentViewController = NSHostingController(rootView:SettingsView(model:model,edit:Editor(model.settings)){[weak w] in w?.close()})
        w.center()
        w.makeKeyAndOrderFront(nil)
        settingsWindow = w
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        if !flag && !popover.isShown {toggle()}
        return true
    }
    func applicationWillTerminate(_ notification:Notification) {model.close()}
}
umask(0o077)
let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
