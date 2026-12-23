import AppKit
import SwiftUI
import ServiceManagement

final class Model: ObservableObject {
    @Published var settings = Settings.load()
    @Published var rows = [Record]()
    @Published var sent = 0
    @Published var discovery = "等待配置"
    @Published var radioText = "未启动"
    @Published var channel = "未连接"
    @Published var connected = false
    @Published var preview = CommandLine.arguments.contains("--preview")
    @Published var note = ""
    @Published var login = SMAppService.mainApp.status == .enabled
    let radio = Bluetooth()
    let bonjour = Bonjour()
    let mailbox = Mailbox()
    private let inventory = InventoryCache()
    private var index: Inventory?
    private var timer: DispatchSourceTimer?
    private var lastStatus: [String:String] = [:]
    private var shuttingDown = false
    var changed: () -> Void = {}
    var healthy: Bool {
        !preview && (settings.forwarding || settings.wake) &&
        (!settings.forwarding || (sent > 0 && sent == index?.devices.count)) &&
        (!settings.wake || (radio.ready && connected))
    }
    func start() {
        bonjour.report = { [weak self] items,count,text in
            guard let self else {return}
            if self.rows != items {self.rows = items}
            if self.sent != count {self.sent = count}
            if self.discovery != text {self.discovery = text}
            self.report()
        }
        radio.change = { [weak self] in self?.syncRadio() }
        mailbox.invoke = { [weak self] callback in
            guard let self, self.settings.wake,!self.preview else {callback(false);return}
            self.radio.wake(callback)
        }
        tick()
        let timer = DispatchSource.makeTimerSource(queue:.main)
        timer.schedule(deadline:.now()+2,repeating:.seconds(5),leeway:.milliseconds(200))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
    }
    func tick() {
        if preview {
            let flag = Settings.base.appendingPathComponent("activate")
            if FileManager.default.fileExists(atPath:flag.path) {
                try? FileManager.default.removeItem(at:flag)
                preview = false
            }
        }
        index = inventory.load(settings.storage)
        bonjour.preview = preview
        bonjour.update(settings,index)
        if settings.wake {radio.setup(settings.address)}
        syncRadio()
    }
    private func syncRadio() {
        guard !shuttingDown else {return}
        let state:String
        var online = false
        if !settings.wake {state = "已暂停"}
        else if preview {state = "仅检测，未接管"}
        else if !radio.ready {state = "等待蓝牙或学习"}
        else if let id = index?.wakeID {
            online = mailbox.start(settings.storage,id:id)
            state = online ? "已连接 Homebridge" : "目录不可写或助手已在运行"
        } else {state = "检查插件中的 Mac 唤醒设置"}
        if !online {mailbox.stop()}
        if connected != online {connected = online}
        if channel != state {channel = state}
        let message = settings.wake ? radio.message : "已暂停"
        if radioText != message {radioText = message}
        report()
    }
    func report() {
        var status = ["discovered":String(rows.count),"published":String(sent),"bonjour":discovery,
                      "preview":String(preview),"bluetooth":radioText,"ready":String(radio.ready),
                      "profile":String(radio.hasProfile),"channel":channel,"connected":String(connected),
                      "login":String(login),"healthy":String(healthy)]
        if let wake = radio.lastWake {status["lastWake"] = String(Int(wake.timeIntervalSince1970))}
        if status != lastStatus {
            try? Settings.save(status,at:Settings.status)
            lastStatus = status
        }
        changed()
    }
    @discardableResult func apply(_ new:Settings) -> Bool {
        do {try Settings.save(new,at:Settings.file)}
        catch {note = "无法保存设置";return false}
        let old = settings
        if old.storage != new.storage || old.lan != new.lan || old.source != new.source || old.network != new.network {
            bonjour.stop()
        }
        settings = new
        if !new.wake || new.address != old.address {radio.stop();mailbox.stop()}
        note = ""
        inventory.invalidate()
        tick()
        return true
    }
    func setLogin(_ value: Bool) {
        do {
            if value {try SMAppService.mainApp.register()} else {try SMAppService.mainApp.unregister()}
            note = SMAppService.mainApp.status == .requiresApproval ? "请在系统设置的登录项中允许" : ""
            if SMAppService.mainApp.status == .requiresApproval {SMAppService.openSystemSettingsLoginItems()}
        } catch {note = "登录项未更新，请检查系统设置"}
        login = SMAppService.mainApp.status == .enabled
        report()
    }
    func resume() {inventory.invalidate();bonjour.stop();tick()}
    func close() {
        shuttingDown = true
        timer?.cancel()
        mailbox.stop()
        radio.stop()
        bonjour.stop()
        try? Settings.save(["state":"stopped"],at:Settings.status)
    }
}
