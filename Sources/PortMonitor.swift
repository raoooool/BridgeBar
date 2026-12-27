import Foundation
import Darwin

// OrbStack can leave a cached Bonjour answer behind when a container exits.
// Only probe approved HA ports on loopback. Do not send application data.
final class PortMonitor {
    private(set) var reachable = Set<UInt16>()
    private var checking = false
    private var next = Date.distantPast
    private var ports = Set<UInt16>()
    private var generation = 0

    func update(_ requested:Set<UInt16>, changed:@escaping () -> Void) {
        if ports != requested {
            generation += 1
            ports = requested
            checking = false
            next = .distantPast
            reachable.formIntersection(requested)
        }
        guard !ports.isEmpty, !checking, Date() >= next else {return}
        checking = true
        let token = generation
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let result = Set(requested.filter(PortMonitor.isListening))
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token else {return}
                self.checking = false
                self.next = Date().addingTimeInterval(10)
                if self.reachable != result {
                    self.reachable = result
                    changed()
                }
            }
        }
    }

    static func isListening(_ port:UInt16) -> Bool {
        guard port >= 1024 else {return false}
        let fd = socket(AF_INET,SOCK_STREAM,0)
        guard fd >= 0 else {return false}
        defer {close(fd)}
        guard fcntl(fd,F_SETFL,O_NONBLOCK) == 0 else {return false}
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
        address.sin_port = port.bigEndian
        let result = withUnsafePointer(to:&address) { ptr in
            ptr.withMemoryRebound(to:sockaddr.self,capacity:1) {
                connect(fd,$0,socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if result == 0 {return true}
        guard errno == EINPROGRESS else {return false}
        var pfd = pollfd(fd:fd,events:Int16(POLLOUT),revents:0)
        guard poll(&pfd,1,300) > 0 else {return false}
        var error:Int32 = 0
        var size = socklen_t(MemoryLayout<Int32>.size)
        return getsockopt(fd,SOL_SOCKET,SO_ERROR,&error,&size) == 0 && error == 0
    }
}
