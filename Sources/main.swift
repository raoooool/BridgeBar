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
        let name = model.healthy ? "BridgeTemplate" : "BridgeIdleTemplate"
        let image = NSImage(named: name) ?? NSImage(systemSymbolName: "network", accessibilityDescription: "BridgeBar")
        image?.isTemplate = true
        image?.accessibilityDescription = model.healthy ? "BridgeBar，服务正常" : "BridgeBar，查看服务状态"
        item.button?.image = image
        item.button?.toolTip = "BridgeBar · \(model.discovery) · \(model.channel)"
    }
    @objc func resume() {model.resume()}
    @objc func toggle() {
        guard let button = item.button else {return}
        if popover.isShown {popover.performClose(nil);return}
        guard let view = popover.contentViewController?.view else {return}
        // The service list may have grown while hidden. Anchor using its current height.
        view.layoutSubtreeIfNeeded()
        popover.contentSize = view.fittingSize
        NSApp.activate(ignoringOtherApps:true)
        popover.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
        view.window?.makeKeyAndOrderFront(nil)
    }
    func configure() {
        let menuScreen = popover.isShown ? popover.contentViewController?.view.window?.screen : nil
        let screen = menuScreen ?? NSScreen.main
        popover.performClose(nil)
        NSApp.activate(ignoringOtherApps:true)
        if let w = settingsWindow,w.isVisible {w.makeKeyAndOrderFront(nil);return}
        let w = NSWindow(contentRect:.zero,styleMask:[.titled,.closable],backing:.buffered,defer:false)
        w.isReleasedWhenClosed = false
        w.title = "BridgeBar"
        let host = NSHostingController(rootView:SettingsView(model:model,edit:Editor(model.settings)){[weak w] in w?.close()})
        w.contentViewController = host
        // Measure SwiftUI before positioning the full window, including its title bar.
        host.view.layoutSubtreeIfNeeded()
        w.setContentSize(host.view.fittingSize)
        if let area = screen?.visibleFrame {
            w.setFrameOrigin(NSPoint(x:area.midX - w.frame.width / 2, y:area.midY - w.frame.height / 2))
        } else {
            w.center()
        }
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
