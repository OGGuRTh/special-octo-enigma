import Combine
import Darwin
import Foundation

final class NetworkStatus: ObservableObject {
    static let shared = NetworkStatus()

    @Published var isVPNActive: Bool = false
    @Published var isWiFiActive: Bool = false
    @Published var statusDetail: String = L("Проверка...")

    private var cancellable: AnyCancellable?

    struct Interface {
        let name: String
        let ipv4: String
        let netmask: String?
    }

    private init() {
        checkStatus()
        cancellable = Timer.publish(every: 1.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.checkStatus()
            }
    }

    func checkStatus() {
        let summary = NetworkStatus.summarize()
        self.isVPNActive = summary.vpn
        self.isWiFiActive = summary.wifi
        self.statusDetail = summary.detail
    }

    static func interfaces() -> [Interface] {
        var result: [Interface] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            defer { ptr = cur.pointee.ifa_next }
            guard let addr = cur.pointee.ifa_addr else { continue }
            guard addr.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let name = String(cString: cur.pointee.ifa_name)
            guard let ipv4 = numericHost(addr) else { continue }
            result.append(Interface(name: name, ipv4: ipv4,
                                    netmask: cur.pointee.ifa_netmask.flatMap(numericHost)))
        }
        return result
    }

    nonisolated private static func numericHost(_ addr: UnsafeMutablePointer<sockaddr>) -> String? {
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let len = socklen_t(MemoryLayout<sockaddr_in>.size)
        guard getnameinfo(addr, len, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
        else { return nil }
        return String(cString: host)
    }

    static func summarize(deviceIP: String = "10.7.0.1") -> (vpn: Bool, wifi: Bool, detail: String) {
        let ifs = interfaces()

        let vpn = isLocalDevVPNActive(in: ifs)

        let wifi = ifs.contains { $0.name == "en0" }
        let detail = vpn
            ? L("LocalDevVPN активен")
            : L("ВПН не включен")

        return (vpn, wifi, detail)
    }

    private static func isLocalDevVPNActive(in ifs: [Interface]) -> Bool {
        return ifs.contains { interface in
            let isUtun = interface.name.hasPrefix("utun")
            let hasTargetIP = interface.ipv4.hasPrefix("10.7.")

            return isUtun && hasTargetIP
        }
    }
}
