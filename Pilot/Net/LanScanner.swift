import Foundation
import Darwin

/// 在同一个 Wi-Fi 里自动寻找开着调试端口的电脑。
enum LanScanner {
    static func localIPv4() -> String? {
        var address: String?
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, head != nil else { return nil }
        defer { freeifaddrs(head) }

        var pointer = head
        while let current = pointer {
            let interface = current.pointee
            if let raw = interface.ifa_addr, raw.pointee.sa_family == UInt8(AF_INET) {
                let flags = Int32(interface.ifa_flags)
                let name = String(cString: interface.ifa_name)
                if (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0, name.hasPrefix("en") {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(raw, socklen_t(raw.pointee.sa_len),
                                   &host, socklen_t(host.count),
                                   nil, 0, NI_NUMERICHOST) == 0 {
                        let value = String(cString: host)
                        if !value.isEmpty {
                            address = value
                            break
                        }
                    }
                }
            }
            pointer = interface.ifa_next
        }
        return address
    }

    /// 并行探测同网段 1...254 的调试端口，返回所有命中的 IP。
    static func scan(port: Int) async -> [String] {
        guard let local = localIPv4() else { return [] }
        let parts = local.split(separator: ".")
        guard parts.count == 4 else { return [] }
        let prefix = parts.prefix(3).joined(separator: ".")

        var candidates: [String] = []
        for index in 1...254 {
            candidates.append("\(prefix).\(index)")
        }

        var hits: [String] = []
        await withTaskGroup(of: String?.self) { group in
            var iterator = candidates.makeIterator()
            let parallelism = 48

            for _ in 0..<parallelism {
                guard let candidate = iterator.next() else { break }
                group.addTask { await probe(candidate, port: port) }
            }

            for await result in group {
                if let result {
                    hits.append(result)
                    group.cancelAll()
                    return
                }
                if let next = iterator.next() {
                    group.addTask { await probe(next, port: port) }
                }
            }
        }
        return hits
    }

    private static func probe(_ ip: String, port: Int) async -> String? {
        guard let url = URL(string: "http://\(ip):\(port)/json/version") else { return nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 0.7
        configuration.timeoutIntervalForResource = 0.7
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        do {
            let (_, response) = try await session.data(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                return ip
            }
        } catch {
            return nil
        }
        return nil
    }
}
