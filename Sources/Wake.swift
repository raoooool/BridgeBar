import Foundation
import Darwin
import CoreBluetooth

// Keep the existing plugin's short-lived request / acknowledgement protocol.
// No shell input or service UUID is exchanged through the shared directory.
final class Mailbox {
    private var fd: Int32 = -1
    private var lock: Int32 = -1
    private var session = ""
    private var last = ""
    private var watcher: FileEvents?
    private(set) var path = ""
    var invoke: ((@escaping (Bool) -> Void) -> Void)?
    var openForRequests: Bool { !session.isEmpty }
    func start(_ storage: String, id: String) -> Bool {
        guard !storage.isEmpty, id.range(of:"^[a-zA-Z0-9_-]{1,40}$",options:.regularExpression) != nil else {return false}
        return start(directory:URL(fileURLWithPath:storage).appendingPathComponent(".mitv-wake-" + id))
    }
    func start(directory url:URL) -> Bool {
        if path == url.path && openForRequests {return true}
        stop()
        _ = mkdir(url.path,0o700)
        fd = open(url.path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC)
        guard fd >= 0 else {return false}
        lock = openat(fd,"lock",O_WRONLY|O_CREAT|O_NOFOLLOW|O_CLOEXEC,0o600)
        guard lock >= 0,flock(lock,LOCK_EX|LOCK_NB)==0 else {stop();return false}
        let next = UUID().uuidString.lowercased().replacingOccurrences(of:"-",with:"")
        // The plugin atomically renames a new file to "request" each time.
        // Watch the directory, and catch writes made before registration finished.
        watcher = FileEvents(descriptor: fcntl(fd, F_DUPFD_CLOEXEC, 0), changed: { [weak self] flags in
            guard let self, self.session == next else {return}
            if !flags.isDisjoint(with: [.delete, .rename, .revoke]) {self.stop();return}
            self.readRequest()
        }, registered: { [weak self] in
            if self?.session == next {self?.readRequest()}
        })
        guard watcher != nil, send("ready",next) else {stop();return false}
        path = url.path
        session = next
        return true
    }
    @discardableResult private func send(_ name:String,_ text:String) -> Bool {
        guard fd >= 0 else {return false}
        let tmp = UUID().uuidString
        let file = openat(fd,tmp,O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC,0o600)
        guard file >= 0 else {return false}
        let bytes = Data(text.utf8)
        let n = bytes.withUnsafeBytes {Darwin.write(file,$0.baseAddress,$0.count)}
        close(file)
        if n == bytes.count && renameat(fd,tmp,fd,name) == 0 {return true}
        unlinkat(fd,tmp,0)
        return false
    }
    private func readRequest() {
        guard !session.isEmpty else {return}
        let file = openat(fd,"request",O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
        guard file >= 0 else {return}
        defer {close(file)}
        var info = stat()
        guard fstat(file,&info)==0, info.st_mode & S_IFMT == S_IFREG, info.st_size > 0, info.st_size < 256 else {return}
        var bytes = [UInt8](repeating:0,count:256)
        let n = read(file,&bytes,256)
        guard n>0 else {return}
        let msg = String(decoding:bytes.prefix(n),as:UTF8.self)
        if msg == last {return}
        last = msg
        let key = session
        guard let nonce = wakeRequest(msg,session:key,now:Int64(Date().timeIntervalSince1970*1000)) else {return}
        invoke? { [weak self] success in
            guard let self, self.session == key else {return}
            self.send("ack",nonce + (success ? " started" : " failed"))
        }
    }
    func stop() {
        watcher = nil
        if !session.isEmpty {unlinkat(fd,"ready",0)}
        if lock >= 0 {close(lock)}
        if fd >= 0 {close(fd)}
        fd = -1
        lock = -1
        session = ""
        last = ""
        path = ""
    }
    deinit {stop()}
}

final class Bluetooth: NSObject, CBCentralManagerDelegate, CBPeripheralManagerDelegate {
    private var central: CBCentralManager?
    private var peripheral: CBPeripheralManager?
    private var device: Data?
    private var profile: Profile?
    private var names = [UUID:String]()
    private var services = [UUID:Data]()
    private var candidate: Profile?
    private var count = 0
    private var retained: CBUUID?
    private var scanDeadline: DispatchWorkItem?
    private var adDeadline: DispatchWorkItem?
    private var last = Date.distantPast
    private var completion: ((Bool)->Void)?
    var change: () -> Void = {}
    private(set) var message = "未启动"
    private(set) var learning = false
    private(set) var sending = false
    private(set) var lastWake: Date?
    var ready: Bool {peripheral?.state == .poweredOn && profile != nil}
    var hasProfile: Bool {profile != nil}
    func setup(_ address: String) {
        let desired = Profile.address(address)
        if device != desired {
            cancelLearning()
            end()
            device = desired
            profile = nil
        }
        guard let device else {message = "请填写电视 MAC 地址";return}
        if profile == nil, let data = try? Data(contentsOf:Settings.profile),
           let saved = try? JSONDecoder().decode(Profile.self,from:data), saved.valid(device) {profile = saved}
        if peripheral == nil {
            message = "正在连接蓝牙"
            peripheral = CBPeripheralManager(delegate:self,queue:.main,options:[CBPeripheralManagerOptionShowPowerAlertKey:false])
        }
    }
    private func notify(_ text:String) {message = text;change()}
    func peripheralManagerDidUpdateState(_ p: CBPeripheralManager) {
        guard p === peripheral else {return}
        if p.state == .poweredOn {notify(profile == nil ? "等待学习" : "蓝牙已就绪")}
        else {
            end()
            notify(p.state == .unauthorized ? "请允许蓝牙权限" : "蓝牙不可用")
        }
    }
    func wake(_ callback: @escaping (Bool)->Void) {
        guard ready,!learning,let peripheral,let profile else {callback(false);return}
        if sending {callback(peripheral.isAdvertising);return}
        guard Date().timeIntervalSince(last) >= 18 else {callback(false);notify("请稍后再试");return}
        let id = CBUUID(data:Data(Array(profile.service)))
        retained = id
        guard id.data == profile.service else {callback(false);notify("广播参数无效");return}
        sending = true
        completion = callback
        notify("正在启动广播")
        let timeout = DispatchWorkItem { [weak self] in self?.end();self?.notify("启动广播超时") }
        adDeadline = timeout
        DispatchQueue.main.asyncAfter(deadline:.now()+3.5,execute:timeout)
        peripheral.startAdvertising([CBAdvertisementDataLocalNameKey:profile.name,CBAdvertisementDataServiceUUIDsKey:[id]])
    }
    func peripheralManagerDidStartAdvertising(_ p: CBPeripheralManager,error:Error?) {
        guard sending,p === peripheral else {p.stopAdvertising();return}
        guard error == nil else {end();notify("蓝牙广播失败");return}
        adDeadline?.cancel()
        last = Date()
        lastWake = last
        completion?(true)
        completion = nil
        notify("正在发送唤醒广播")
        let done = DispatchWorkItem { [weak self] in self?.end();self?.notify("已发送唤醒广播") }
        adDeadline = done
        DispatchQueue.main.asyncAfter(deadline:.now()+14,execute:done)
    }
    private func end() {
        adDeadline?.cancel()
        adDeadline = nil
        if sending {peripheral?.stopAdvertising()}
        sending = false
        retained = nil
        completion?(false)
        completion = nil
    }
    func learn() {
        guard device != nil,!sending,!learning else {return}
        learning = true
        notify("请用米家开机 · 最多 5 分钟")
        central = CBCentralManager(delegate:self,queue:.main,options:[CBCentralManagerOptionShowPowerAlertKey:false])
        let work = DispatchWorkItem { [weak self] in self?.cancelLearning();self?.notify("学习超时，原配置已保留") }
        scanDeadline = work
        DispatchQueue.main.asyncAfter(deadline:.now()+300,execute:work)
    }
    func cancelLearning() {
        scanDeadline?.cancel()
        if central?.isScanning == true {central?.stopScan()}
        central?.delegate = nil
        central = nil
        candidate = nil
        count = 0
        names.removeAll()
        services.removeAll()
        if learning {learning = false;notify("已停止学习")}
    }
    func centralManagerDidUpdateState(_ manager:CBCentralManager) {
        guard manager === central else {return}
        if manager.state == .poweredOn {
            manager.scanForPeripherals(withServices:nil,options:[CBCentralManagerScanOptionAllowDuplicatesKey:true])
        } else if [.poweredOff,.unauthorized,.unsupported].contains(manager.state) {
            cancelLearning()
            notify("请检查蓝牙权限和开关")
        }
    }
    func centralManager(_ manager:CBCentralManager,didDiscover p:CBPeripheral,advertisementData a:[String:Any],rssi signal:NSNumber) {
        guard learning,manager === central,let device else {return}
        let key = p.identifier
        let name = a[CBAdvertisementDataLocalNameKey] as? String ?? ""
        let ids = a[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let matching = ids.filter {Profile.matches($0.data,device)}
        if name.utf8.count == 2 {names[key] = name}
        guard matching.count <= 1 else {return}
        if let item = matching.first {services[key] = Data(Array(item.data))}
        guard let service = services[key],let label = names[key],!matching.isEmpty || name.utf8.count == 2 else {return}
        let result = Profile(name:label,service:service)
        guard result.valid(device) else {return}
        if let previous = candidate, result != previous {
            cancelLearning()
            notify("发现多组参数，已取消")
            return
        }
        candidate = result
        count += 1
        if count >= 5 {
            cancelLearning()
            do {
                try Settings.save(result,at:Settings.profile)
                profile = result
                notify("已学习开机广播")
            } catch {notify("保存失败，原配置已保留")}
        }
    }
    func stop() {
        cancelLearning()
        end()
        peripheral?.delegate = nil
        peripheral = nil
        message = "已暂停"
    }
}
