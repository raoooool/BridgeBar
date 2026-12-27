import Foundation
import Darwin

// The dispatch source owns its descriptor until cancellation has completed.
final class FileEvents {
    private let source: DispatchSourceFileSystemObject
    init?(descriptor: Int32, changed: @escaping (DispatchSource.FileSystemEvent) -> Void,
          registered: (() -> Void)? = nil) {
        guard descriptor >= 0 else {return nil}
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
            eventMask: [.write, .rename, .delete, .revoke, .attrib], queue: .main)
        self.source = source
        source.setCancelHandler { close(descriptor) }
        source.setEventHandler { [weak self] in
            guard let self else {return}
            changed(self.source.data)
        }
        if let registered {
            source.setRegistrationHandler { [weak self] in
                if self != nil {registered()}
            }
        }
        source.resume()
    }
    deinit {source.cancel()}
}

struct Settings: Codable, Equatable {
    var storage = ""
    var source = "bridge100"
    var lan = ""
    var network = ""
    var forwarding = true
    var wake = false
    var address = ""
    // Optional fields keep 0.1.x settings decodable without rewriting them.
    var homeAssistant: [HAPService]?
    var assistantWake: Bool?
    var selected: [HAPService] { homeAssistant ?? [] }
    var usesAssistantWake: Bool { assistantWake == true }
    var networkConfigured: Bool { !source.isEmpty && !lan.isEmpty && !network.isEmpty && lan != source }
    var configured: Bool { networkConfigured && (!storage.isEmpty || !selected.isEmpty) }
    var providers: String {
        if storage.isEmpty {return selected.isEmpty ? "未选择服务" : "Home Assistant"}
        return selected.isEmpty ? "Homebridge" : "Homebridge + Home Assistant"
    }
    static let assistantMailbox = base.appendingPathComponent("ha-wake",isDirectory:true)
    static let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("BridgeBar")
    static let file = base.appendingPathComponent("settings.json")
    static let profile = base.appendingPathComponent("television.json")
    static let status = base.appendingPathComponent("status.json")
    static func load() -> Settings {
        (try? JSONDecoder().decode(Self.self, from: Data(contentsOf: file))) ?? Settings()
    }
    static func save<T: Encodable>(_ value: T, at path: URL) throws {
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(value).write(to: path, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path.path)
    }
}

struct Link: Hashable {
    let name: String
    let network: String
    static func all() -> [Link] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var ptr = head, links = Set<Link>()
        while let p = ptr {
            let item = p.pointee
            ptr = item.ifa_next
            guard let addr = item.ifa_addr, let mask = item.ifa_netmask,
                  addr.pointee.sa_family == AF_INET, item.ifa_flags & UInt32(IFF_UP) != 0,
                  item.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            let ip = UnsafeRawPointer(addr).load(as: sockaddr_in.self).sin_addr.s_addr.bigEndian
            let bits = UnsafeRawPointer(mask).load(as: sockaddr_in.self).sin_addr.s_addr.bigEndian
            guard bits != 0 else { continue }
            let net = ip & bits
            let text = [24,16,8,0].map { String((net >> $0) & 255) }.joined(separator: ".")
            links.insert(Link(name: String(cString:item.ifa_name), network: text + "/" + String(bits.nonzeroBitCount)))
        }
        return links.sorted { $0.name < $1.name }
    }
}

// A Home Assistant entry is selected explicitly on the virtual network.
// No API credentials, private pairing keys or .storage files are needed.
struct HAPService: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let port: UInt16
    let category: Int

    var valid: Bool {
        id.range(of: #"^(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$"#,options:.regularExpression) != nil
        && port >= 1024 && (1...255).contains(category) && !name.isEmpty && name.utf8.count <= 63
    }
    func matches(_ other:HAPService) -> Bool {
        id.uppercased() == other.id.uppercased() && port == other.port && category == other.category
    }
}

// Decode only the Homebridge identifiers, ports and the TV plugin's fixed id.
struct Inventory {
    struct Accessory: Decodable, Equatable {
        let username: String
        let port: UInt16?
        let category: Int?
    }
    struct Platform: Decodable {
        let platform: String?
        let id: String?
        let enableMacWake: Bool?
        let enableRemote: Bool?
        enum CodingKeys: String, CodingKey { case platform, id, enableMacWake, enableRemote }
        init(from decoder: Decoder) throws {
            let d = try decoder.container(keyedBy: CodingKeys.self)
            platform = try? d.decode(String.self, forKey: .platform)
            id = try? d.decode(String.self, forKey: .id)
            enableMacWake = try? d.decode(Bool.self, forKey: .enableMacWake)
            enableRemote = try? d.decode(Bool.self, forKey: .enableRemote)
        }
    }
    struct Config: Decodable { let bridge: Accessory; let platforms: [Platform]? }
    let devices: [Accessory]
    let wakeID: String?
    let assistantIDs: Set<String>
    let missingHomebridge: Bool
    var expected: Int {Set(devices.map { $0.username.uppercased() }).count}

    init(homebridge: Inventory?, selected: [HAPService], missingHomebridge: Bool = false) {
        var combined = homebridge?.devices ?? []
        let existing = Set(combined.map { $0.username.uppercased() })
        var seen = Set<String>()
        for service in selected where service.valid {
            let id = service.id.uppercased()
            guard !existing.contains(id), seen.insert(id).inserted else {continue}
            combined.append(Accessory(username:id,port:service.port,category:service.category))
        }
        assistantIDs = seen
        devices = combined
        wakeID = homebridge?.wakeID
        self.missingHomebridge = missingHomebridge
    }
    init(_ path: String) throws {
        assistantIDs = []
        missingHomebridge = false
        let directory = URL(fileURLWithPath: path)
        let decoder = JSONDecoder()
        let config = try decoder.decode(Config.self, from: Data(contentsOf: directory.appendingPathComponent("config.json")))
        let externals = try? decoder.decode([Accessory].self, from: Data(contentsOf: directory.appendingPathComponent("accessories/externalAccessories")))
        devices = [config.bridge] + (externals ?? [])
        let tv = config.platforms?.first { $0.platform == "MiTvEsLocal" }
        if tv?.enableRemote == true, tv?.enableMacWake == true, let id = tv?.id,
           id.range(of: "^[a-zA-Z0-9_-]{1,40}$", options: .regularExpression) != nil {
            wakeID = id
        } else { wakeID = nil }
    }
    func allows(_ id: String, _ port: UInt16, _ category: Int) -> Bool {
        port >= 1024 && devices.contains {
            $0.username.uppercased() == id.uppercased() && ($0.port == nil || $0.port == port) &&
            ($0.category ?? 2) == category
        }
    }
}

// Reuse decoded configuration on routine network checks. Reopen the files
// after an atomic replacement, and periodically recover from missed events.
final class InventoryCache {
    private var watches = [FileEvents]()
    private var storage = ""
    private var cached: Inventory?
    private var expires = Date.distantPast

    func invalidate() { expires = .distantPast }
    func combined(_ settings: Settings) -> Inventory? {
        let hb = load(settings.storage)
        let combined = Inventory(homebridge:hb,selected:settings.selected,
                                 missingHomebridge:!settings.storage.isEmpty && hb == nil)
        return combined.devices.isEmpty ? nil : combined
    }
    func load(_ path: String) -> Inventory? {
        if path == storage, Date() < expires {return cached}
        watches.removeAll()
        storage = path
        cached = nil
        guard !path.isEmpty else {return nil}
        let root = URL(fileURLWithPath:path)
        let files = [root.appendingPathComponent("config.json"),
                     root.appendingPathComponent("accessories/externalAccessories")]
        for file in files {
            // Missing files can be created later. Watch the nearest parent.
            for url in [file, file.deletingLastPathComponent(), root] {
                if let watch = FileEvents(descriptor: open(url.path, O_EVTONLY | O_CLOEXEC),
                                          changed: { [weak self] _ in self?.invalidate() }) {
                    watches.append(watch)
                    break
                }
            }
        }
        cached = try? Inventory(path)
        expires = cached != nil && watches.count == files.count ? Date().addingTimeInterval(300) : .distantPast
        return cached
    }
}

struct Record: Equatable {
    let id: String
    let name: String
    let port: UInt16
    let category: Int
    var service: HAPService { HAPService(id:id,name:stableName,port:port,category:category) }
    let revision: Int
    let txt: Data
    var stableName: String { name.replacingOccurrences(of: #" \([0-9]+\)$"#, with: "", options: .regularExpression) }
    static func read(_ data: Data, name: String, port: UInt16, using allowed: Inventory) -> Record? {
        guard let value = parse(data,name:name,port:port),
              allowed.allows(value.id,port,value.category) else {return nil}
        return value
    }
    static func parse(_ data: Data, name: String, port: UInt16) -> Record? {
        var i = 0, pairs = [String:String]()
        guard data.count <= 2048 else {return nil}
        while i < data.count {
            let n = Int(data[i])
            i += 1
            guard i+n <= data.count else {return nil}
            let pair = String(decoding: data[i..<(i+n)], as: UTF8.self).split(separator:"=",maxSplits:1)
            if pair.count == 2 {
                let key = pair[0].lowercased()
                guard pairs[key] == nil else {return nil}
                pairs[key] = String(pair[1])
            }
            i += n
        }
        guard let id = pairs["id"], let category = Int(pairs["ci"] ?? ""),
              let rev = Int(pairs["c#"] ?? ""), (1...65535).contains(rev),
              HAPService(id:id,name:name,port:port,category:category).valid else {return nil}
        return Record(id:id.uppercased(),name:name,port:port,category:category,revision:rev,txt:data)
    }
    func newer(than other: Record) -> Bool {
        if revision != other.revision {return (revision - other.revision + 65535) % 65535 < 32768}
        return name.compare(other.name, options:.numeric) == .orderedDescending
    }
}

struct Profile: Codable, Equatable {
    let name: String
    let service: Data
    static func address(_ input: String) -> Data? {
        let s = input.filter { !":- ".contains($0) }
        guard s.count == 12, s.allSatisfy({$0.isHexDigit}) else {return nil}
        let bytes = stride(from:0,to:12,by:2).compactMap { UInt8(s.dropFirst($0).prefix(2),radix:16) }
        return bytes.count == 6 ? Data(bytes) : nil
    }
    static func matches(_ service: Data, _ mac: Data) -> Bool {
        guard mac.count == 6, service.count == 16 else {return false}
        let part = mac.prefix(4)
        return service.range(of:part) != nil || service.range(of:Data(part.reversed())) != nil
    }
    func valid(_ mac: Data) -> Bool {name.utf8.count == 2 && Self.matches(service,mac)}
}

func wakeRequest(_ input: String, session: String, now: Int64) -> String? {
    let parts = input.split(separator:" ")
    guard parts.count == 4, parts[0] == session, parts[3] == "wake",
          parts[1].count == 36, UUID(uuidString:String(parts[1])) != nil,
          parts[2].count == 13, let stamp = Int64(parts[2]),
          (-1000...3500).contains(now-stamp) else {return nil}
    return String(parts[1])
}
