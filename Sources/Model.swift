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
    let haMailbox = Mailbox()
    var expected:Int {index?.expected ?? 0}
    private let inventory = InventoryCache()
    private var index: Inventory?
    private var timer: DispatchSourceTimer?
    private var lastStatus: [String:String] = [:]
    private var shuttingDown = false
    var changed: () -> Void = {}
    var healthy: Bool {
        !preview && (settings.forwarding || settings.wake) &&
        (!settings.forwarding || (sent > 0 && sent == expected && index?.missingHomebridge == false && discovery == "转发中")) &&
        (!settings.wake || (radio.ready && (connected || (index?.wakeID == nil && !settings.usesAssistantWake))))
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
        haMailbox.invoke = mailbox.invoke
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
        index = inventory.combined(settings)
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
        else {
            let wantsHB = index?.wakeID != nil
            let wantsHA = settings.usesAssistantWake
            if !wantsHB {mailbox.stop()}
            if !wantsHA {haMailbox.stop()}
            let hb = index?.wakeID.map {mailbox.start(settings.storage,id:$0)} ?? false
            let ha = wantsHA && haMailbox.start(directory:Settings.assistantMailbox)
            online = (hb || ha) && hb == wantsHB && ha == wantsHA
            if online {state = hb && ha ? "Homebridge + Home Assistant" : (ha ? "Home Assistant 通道就绪" : "Homebridge 通道就绪")}
            else if !wantsHB && !wantsHA {state = "仅手动唤醒"}
            else {state = "检查目录权限和重复运行的助手"}
        }
        if !settings.wake || preview || !radio.ready {mailbox.stop();haMailbox.stop()}
        if connected != online {connected = online}
        if channel != state {channel = state}
        let message = settings.wake ? radio.message : "已暂停"
        if radioText != message {radioText = message}
        report()
    }
    func report() {
        var status = ["version":Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "",
                      "providers":settings.providers,"expected":String(expected),"discovered":String(rows.count),"published":String(sent),"bonjour":discovery,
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
        if old.selected != new.selected || old.storage != new.storage || old.lan != new.lan || old.source != new.source || old.network != new.network {
            bonjour.stop()
        }
        settings = new
        if !new.wake || new.address != old.address {radio.stop();mailbox.stop();haMailbox.stop()}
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
        haMailbox.stop()
        radio.stop()
        bonjour.stop()
        try? Settings.save(["state":"stopped"],at:Settings.status)
    }
}
