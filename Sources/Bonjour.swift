import Foundation
import dnssd

// All callbacks and deallocations run on the main queue.
private func owner(_ context: UnsafeMutableRawPointer?) -> Bonjour {
    Unmanaged<Bonjour>.fromOpaque(context!).takeUnretainedValue()
}

final class Bonjour {
    var report: ([Record], Int, String) -> Void = {_,_,_ in}
    var preview = false
    private var source: UInt32 = 0
    private var lan: UInt32 = 0
    private var browser: DNSServiceRef?
    private var resolves: [String:DNSServiceRef] = [:]
    private var published: [String:DNSServiceRef] = [:]
    private var records: [String:Record] = [:]
    private var sent: [String:Record] = [:]
    private var confirmed = Set<String>()
    private var inventory: Inventory?
    private var issue = ""
    private var context: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }
    private var refresh: DispatchWorkItem?
    private var rebuild = Date.distantPast
    private var nameByRef: [DNSServiceRef:String] = [:]
    var active = false

    func stop() {
        active = false
        refresh?.cancel()
        if let ref = browser {DNSServiceRefDeallocate(ref)}
        browser = nil
        resolves.values.forEach {DNSServiceRefDeallocate($0)}
        published.values.forEach {DNSServiceRefDeallocate($0)}
        resolves.removeAll()
        published.removeAll()
        records.removeAll()
        nameByRef.removeAll()
        sent.removeAll()
        confirmed.removeAll()
        issue = ""
    }
    func update(_ config: Settings, _ inventory: Inventory?) {
        guard config.forwarding, config.configured, let inventory,
              Link.all().contains(Link(name:config.lan,network:config.network)) else {
            stop()
            let reason = !config.forwarding ? "已暂停" : (inventory == nil ? "检查 Homebridge 目录" : "等待所选家庭网络")
            report([],0,reason)
            return
        }
        let from = if_nametoindex(config.source), to = if_nametoindex(config.lan)
        guard from > 0, to > 0, from != to else {stop();report([],0,"等待虚拟网卡");return}
        self.inventory = inventory
        if active && source == from && lan == to && Date() < rebuild {
            sync()
            return
        }
        if active {stop()}
        source = from
        lan = to
        active = true
        rebuild = Date.distantFuture
        var ref:DNSServiceRef?
        let error = DNSServiceBrowse(&ref,0,source,"_hap._tcp","local.",{_,flags,_,code,name,_,_,ctx in
            let selfRef = owner(ctx)
            guard code == 0, let name else {selfRef.failed(code);return}
            selfRef.change(String(cString:name),add:flags & UInt32(kDNSServiceFlagsAdd) != 0)
        },context)
        guard error == 0, let ref else {failed(error);return}
        browser = ref
        if DNSServiceSetDispatchQueue(ref,.main) != 0 {failed(-1)}
        report([],0,"正在发现配件")
    }
    private func failed(_ code: Int32) {
        issue = code == -65570 ? "请允许本地网络权限" : "等待 Bonjour 重试（\(code)）"
        rebuild = Date().addingTimeInterval(6)
        report([],0,issue)
    }
    private func change(_ name:String,add:Bool) {
        if !add {
            if let ref = resolves.removeValue(forKey:name) {
                nameByRef[ref] = nil
                DNSServiceRefDeallocate(ref)
            }
            records[name] = nil
            schedule()
            return
        }
        if resolves[name] != nil || resolves.count >= 128 {return}
        var ref:DNSServiceRef?
        let error = DNSServiceResolve(&ref,0,source,name,"_hap._tcp","local.",{ref,_,_,err,_,_,port,size,bytes,ctx in
            let model = owner(ctx)
            guard let ref,let n = model.nameByRef[ref] else {return}
            guard err == 0, let bytes, let inventory = model.inventory else {
                model.records[n] = nil
                if err != 0 {model.rebuild = Date().addingTimeInterval(6)}
                model.schedule()
                return
            }
            let data = Data(bytes:bytes,count:Int(size))
            model.records[n] = Record.read(data,name:n,port:UInt16(bigEndian:port),using:inventory)
            model.schedule()
        },context)
        guard error == 0,let ref else {failed(error);return}
        resolves[name] = ref
        nameByRef[ref] = name
        if DNSServiceSetDispatchQueue(ref,.main) != 0 {failed(-1)}
    }
    private func schedule() {
        refresh?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.sync() }
        refresh = item
        DispatchQueue.main.asyncAfter(deadline:.now()+0.55,execute:item)
    }
    private func remove(_ id:String) {
        if let ref = published.removeValue(forKey:id) {DNSServiceRefDeallocate(ref)}
        sent[id] = nil
        confirmed.remove(id)
    }
    private func sync() {
        guard active, let inventory else {return}
        var best = [String:Record]()
        for item in records.values {
            guard Record.read(item.txt,name:item.name,port:item.port,using:inventory) != nil else {continue}
            if let existing = best[item.id], !item.newer(than:existing) {continue}
            best[item.id] = item
        }
        for id in Array(published.keys) where best[id] == nil || preview {remove(id)}
        let rows = best.values.sorted { $0.stableName < $1.stableName }
        if !preview {
            for item in rows {
                let id = item.id
                if let previous = sent[id],let ref = published[id] {
                    if item.stableName == previous.stableName && item.port == previous.port {
                        if item.txt == previous.txt {continue}
                        let code = item.txt.withUnsafeBytes {
                            DNSServiceUpdateRecord(ref,nil,0,UInt16($0.count),$0.baseAddress,0)
                        }
                        if code == 0 {sent[id] = item;continue}
                    }
                    remove(id)
                }
                var ref:DNSServiceRef?
                let error = item.txt.withUnsafeBytes { buffer in
                    DNSServiceRegister(&ref, UInt32(kDNSServiceFlagsNoAutoRename),lan,item.stableName,"_hap._tcp","local.",nil,item.port.bigEndian,
                        UInt16(buffer.count),buffer.baseAddress,{ref,_,err,_,_,_,ctx in
                            let model = owner(ctx)
                            guard let ref,let key = model.published.first(where:{$0.value == ref})?.key else {return}
                            if err == 0 {model.confirmed.insert(key);model.schedule()}
                            else {model.failed(err)}
                        },context)
                }
                guard error == 0, let ref else {failed(error);continue}
                published[id] = ref
                sent[id] = item
                if DNSServiceSetDispatchQueue(ref,.main) != 0 {failed(-1)}
            }
        }
        let message = preview ? "仅检测，未发布" : (!issue.isEmpty ? issue : (rows.isEmpty ? "等待 Homebridge" : (confirmed.count == rows.count ? "转发中" : "正在发布")))
        report(rows,confirmed.count,message)
    }
}
