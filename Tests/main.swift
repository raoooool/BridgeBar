import Foundation
import CoreBluetooth

func require(_ ok:Bool,_ message:String) {
    if !ok {fatalError(message)}
    print("PASS",message)
}
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at:root.appendingPathComponent("accessories"),withIntermediateDirectories:true)
defer {try? FileManager.default.removeItem(at:root)}
let bridge = "12:34:56:78:90:AB"
let external = "22:33:44:55:66:77"
let config = """
{"bridge":{"username":"\(bridge)","port":51001},"platforms":[{"platform":"Other","id":23},{"platform":"MiTvEsLocal","id":"sample","enableMacWake":true,"enableRemote":true}]}
"""
try Data(config.utf8).write(to:root.appendingPathComponent("config.json"))
let ext = """
[{"username":"\(external)","port":39415,"category":31}]
"""
try Data(ext.utf8).write(to:root.appendingPathComponent("accessories/externalAccessories"))
let inventory = try Inventory(root.path)
require(inventory.devices.count == 2 && inventory.wakeID=="sample","bridge and external discovery")
func txt(_ id:String, _ category:Int, _ ver:Int) -> Data {
    var data=Data()
    for row in ["id=\(id)","ci=\(category)","c#=\(ver)","sf=0"] {
        data.append(UInt8(row.utf8.count))
        data.append(Data(row.utf8))
    }
    return data
}
func make(_ id:String,_ category:Int,_ port:UInt16,_ ver:Int,_ name:String="Sample") -> Record? {
    Record.read(txt(id,category,ver),name:name,port:port,using:inventory)
}
require(make(bridge,2,51001,3) != nil,"allowed bridge")
require(make(external,31,39415,5) != nil,"allowed television")
require(make(external,2,39415,5) == nil && make(bridge,2,51002,2) == nil,"reject changed category or port")
require(make("00:00:00:00:00:00",31,39415,1)==nil,"ignore unrelated HAP")
require(Record.read(Data([50,0]),name:"broken",port:51001,using:inventory)==nil,"malformed TXT")
let fresh = make(external,31,39415,1,"TV (2)")!
require(fresh.stableName=="TV" && fresh.newer(than:make(external,31,39415,65535)!),"stable display and revision wrap")
let mac = Profile.address("AA:BB:CC:DD:EE:FF")!
for seq in [mac,Data(mac.reversed())] {
    let data = Data(repeating:0,count:5)+seq+Data(repeating:0,count:5)
    let profile = Profile(name:"TV",service:data)
    let decoded = try JSONDecoder().decode(Profile.self,from:JSONEncoder().encode(profile))
    let uuid = CBUUID(data:Data(Array(decoded.service)))
    require(decoded.valid(mac) && uuid.data==data,"binary BLE round trip")
}
require(!Profile(name:"TV",service:Data(repeating:0,count:16)).valid(mac),"unrelated service")
let now=Int64(Date().timeIntervalSince1970*1000)
let nonce=UUID().uuidString, session=UUID().uuidString, message="\(session) \(nonce) \(now) wake"
require(wakeRequest(message,session:session,now:now)==nonce,"fresh request")
require(wakeRequest(message,session:session,now:now+4000)==nil,"expire old request")
require(wakeRequest(message,session:"other",now:now)==nil && wakeRequest(message+" x",session:session,now:now)==nil,"no arbitrary commands or cross session requests")
let first=Mailbox(),other=Mailbox()
require(first.start(root.path,id:"sample") && !other.start(root.path,id:"sample"),"exclusive relay")
let dir=root.appendingPathComponent(".mitv-wake-sample")
let key=try String(contentsOf:dir.appendingPathComponent("ready"),encoding:.utf8)
var deliveries = 0
first.invoke = { reply in deliveries += 1; reply(true) }
let request="\(key) \(nonce) \(Int64(Date().timeIntervalSince1970*1000)) wake"
try Data(request.utf8).write(to:dir.appendingPathComponent("request"),options:.atomic)
RunLoop.main.run(until:Date().addingTimeInterval(0.8))
let ack = try String(contentsOf:dir.appendingPathComponent("ack"),encoding:.utf8)
require(ack == nonce+" started","request and acknowledgement")
func settle() {RunLoop.main.run(until:Date().addingTimeInterval(0.2))}
let requestURL = dir.appendingPathComponent("request")
try Data(request.utf8).write(to:requestURL,options:.atomic)
settle()
require(deliveries == 1,"ignore duplicate rename and own acknowledgement")
func submit(_ token:String, _ directory:URL) throws {
    let text = "\(token) \(UUID().uuidString) \(Int64(Date().timeIntervalSince1970*1000)) wake"
    let tmp = directory.appendingPathComponent("temp")
    try Data(text.utf8).write(to:tmp)
    let target = directory.appendingPathComponent("request")
    require(rename(tmp.path,target.path) == 0,"publish request by rename")
    settle()
}
try submit(key,dir)
require(deliveries == 2,"receive next atomic replacement")
try FileManager.default.moveItem(at:dir,to:root.appendingPathComponent("old"))
settle()
require(!first.openForRequests && first.start(root.path,id:"sample"),"reopen after directory moved")
try submit(key,dir)
require(deliveries == 2,"ignore prior session")
let newKey = try String(contentsOf:dir.appendingPathComponent("ready"),encoding:.utf8)
try submit(newKey,dir)
require(deliveries == 3,"receive in new session")
first.stop()
require(!FileManager.default.fileExists(atPath:dir.appendingPathComponent("ready").path),"withdraw readiness when stopped")
try submit(newKey,dir)
require(deliveries == 3,"stop cancels notifications")

let cache = InventoryCache()
let configURL = root.appendingPathComponent("config.json")
let externalURL = root.appendingPathComponent("accessories/externalAccessories")
require(cache.load(root.path)?.devices.count == 2,"load inventory cache")
settle()
try Data(config.replacingOccurrences(of:"sample",with:"changed").utf8).write(to:configURL,options:.atomic)
settle()
require(cache.load(root.path)?.wakeID == "changed","invalidate on atomic config replacement")
try Data("[]".utf8).write(to:externalURL)
settle()
require(cache.load(root.path)?.devices.count == 1,"invalidate on in-place write")
try FileManager.default.removeItem(at:externalURL)
settle()
require(cache.load(root.path)?.devices.count == 1,"handle missing accessories")
try Data(ext.utf8).write(to:externalURL,options:.atomic)
settle()
require(cache.load(root.path)?.devices.count == 2,"detect recreated accessories")

let v1 = """
{"storage":"/legacy","source":"bridge100","lan":"en0","network":"192.0.2.0/24","forwarding":true,"wake":true,"address":"AA:BB:CC:DD:EE:FF"}
"""
var settings = try JSONDecoder().decode(Settings.self,from:Data(v1.utf8))
require(settings.configured && settings.selected.isEmpty && !settings.usesAssistantWake && settings.wake,
        "legacy preferences decode with no implicit HA grants")
let haBridge = HAPService(id:"31:22:33:44:55:66",name:"HA Bridge",port:21063,category:2)
let haTV = HAPService(id:"33:22:33:44:55:66",name:"TV",port:21064,category:31)
settings.storage = ""
settings.homeAssistant = [haBridge,haTV]
settings.assistantWake = true
let saved = try JSONDecoder().decode(Settings.self,from:JSONEncoder().encode(settings))
require(saved == settings && settings.configured && saved.providers == "Home Assistant","HA-only settings round trip")
let ha = cache.combined(saved)!
require(ha.expected == 2 && ha.wakeID == nil && !ha.missingHomebridge,"HA works without a Homebridge folder")
let bridgeTXT = txt(haBridge.id,2,7)
let haRecord = Record.read(bridgeTXT,name:haBridge.name,port:haBridge.port,using:ha)
require(haRecord?.service == haBridge && haRecord?.txt == bridgeTXT,"HA bridge preserves TXT")
require(Record.read(txt(haTV.id,31,4),name:"TV (2)",port:haTV.port,using:ha)?.service == haTV,"HA standalone TV")
require(!ha.allows(haTV.id,21063,31) && !ha.allows(haTV.id,21064,2) && !ha.allows(bridge,51001,2),"HA rejects unrelated identities and changed port/category")
require(!HAPService(id:"x",name:"tv",port:21000,category:31).valid && !ha.allows(haTV.id,22,31),"reject malformed IDs and privileged ports")
require(Record.parse(bridgeTXT + bridgeTXT,name:"Dup",port:haBridge.port) == nil,"reject ambiguous TXT")
settings.storage = root.path
let both = cache.combined(settings)!
require(both.expected == 4 && both.wakeID == "changed" && both.allows(haTV.id,21064,31) && both.allows(bridge,51001,2),"combined inventory and legacy wake")
let conflict = HAPService(id:bridge,name:"Other",port:23001,category:2)
let merged = Inventory(homebridge:inventory,selected:[conflict,haTV,haTV])
require(merged.expected == 3 && !merged.allows(bridge,23001,2),"deduplicate and retain Homebridge port restrictions")
settings.storage = root.appendingPathComponent("missing").path
let degraded = cache.combined(settings)!
require(degraded.missingHomebridge && degraded.expected == 2,"missing Homebridge storage preserves HA services")
settings.storage = ""
settings.homeAssistant = []
require(!settings.configured && cache.combined(settings) == nil,"empty selection grants nothing")
let haDir = root.appendingPathComponent("ha-wake")
require(first.start(directory:haDir) && other.start(root.path,id:"sample"),"independent HA and Homebridge mailboxes")
let haKey = try String(contentsOf:haDir.appendingPathComponent("ready"),encoding:.utf8)
try submit(key,haDir)
require(deliveries == 3,"reject old Homebridge session at HA mailbox")
try submit(haKey,haDir)
require(deliveries == 4,"HA mailbox accepts one matching request")
first.stop()
other.stop()
require(!first.start(root.path,id:"../escape"),"reject path traversal in mailbox IDs")
let server = socket(AF_INET,SOCK_STREAM,0)
var local = sockaddr_in()
local.sin_family = sa_family_t(AF_INET)
local.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
local.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
var size = socklen_t(MemoryLayout<sockaddr_in>.size)
let bound = withUnsafeMutablePointer(to:&local) { p in
    p.withMemoryRebound(to:sockaddr.self,capacity:1) {
        bind(server,$0,size) == 0 && listen(server,4) == 0 && getsockname(server,$0,&size) == 0
    }
}
require(bound && PortMonitor.isListening(UInt16(bigEndian:local.sin_port)),"detect a temporary loopback listener")
close(server)
require(!PortMonitor.isListening(UInt16(bigEndian:local.sin_port)),"withdraw closed HA port")
