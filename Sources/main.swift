import AppKit
import SwiftUI

final class Delegate:NSObject,NSApplicationDelegate,NSWindowDelegate {
    let model = Model()
    var item: NSStatusItem!
    let popover = NSPopover()
    private var pendingDismissal: DispatchWorkItem?
    var settingsWindow:NSWindow?
    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: .leftMouseDown)
        // Route icon clicks and focus changes through a single dismissal path.
        popover.behavior = .applicationDefined
        popover.animates = false
        popover.contentViewController = NSHostingController(rootView:Panel(model:model){[weak self] in self?.configure()})
        // Handle Escape only in this panel. Settings has its own cancel action.
        NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, self.popover.isShown, let window = event.window,
                  window === self.popover.contentViewController?.view.window,
                  event.charactersIgnoringModifiers == "\u{1b}" else {return event}
            self.dismissPanel()
            return nil
        }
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
    func dismissPanel() {
        pendingDismissal?.cancel()
        pendingDismissal = nil
        if popover.isShown {popover.performClose(nil)}
    }
    func applicationDidResignActive(_ notification:Notification) {
        guard popover.isShown else {return}
        guard let button = item.button, let window = button.window,
              window.convertToScreen(button.convert(button.bounds, to:nil)).contains(NSEvent.mouseLocation)
        else {dismissPanel();return}

        // macOS can deactivate us before delivering the status item click.
        // Keep the panel open for that action. If no click follows (e.g.
        // Command-Tab while hovering), dismiss it once the handoff settles.
        pendingDismissal?.cancel()
        let fallback = DispatchWorkItem { [weak self] in self?.dismissPanel() }
        pendingDismissal = fallback
        DispatchQueue.main.asyncAfter(deadline:.now() + .milliseconds(200), execute:fallback)
    }
    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === settingsWindow {
            settingsWindow = nil
        }
    }
    func windowDidBecomeKey(_ notification:Notification) {
        if notification.object as? NSWindow === settingsWindow {dismissPanel()}
    }
    @objc func toggle() {
        guard let button = item.button else {return}
        if popover.isShown {dismissPanel();return}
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
        dismissPanel()
        NSApp.activate(ignoringOtherApps:true)
        if let w = settingsWindow,w.isVisible {w.makeKeyAndOrderFront(nil);return}
        let w = NSWindow(contentRect:.zero,styleMask:[.titled,.closable],backing:.buffered,defer:false)
        w.delegate = self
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
