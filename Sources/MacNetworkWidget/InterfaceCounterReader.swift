import Darwin
import Foundation
import NetworkWidgetCore

/// Reads active BSD network interface byte counters via `getifaddrs`.
enum InterfaceCounterReader {
    static func readCounters() -> [InterfaceByteCounters] {
        var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPointer) == 0, let firstAddr = ifaddrPointer else {
            return []
        }
        defer { freeifaddrs(ifaddrPointer) }

        var results: [InterfaceByteCounters] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr

        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }

            let ifa = current.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK) else {
                continue
            }

            let flags = Int32(ifa.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp && isRunning && !isLoopback else {
                continue
            }

            guard let namePtr = ifa.ifa_name, let dataPtr = ifa.ifa_data else {
                continue
            }

            let name = String(cString: namePtr)
            let data = dataPtr.assumingMemoryBound(to: if_data.self).pointee

            results.append(
                InterfaceByteCounters(
                    interfaceName: name,
                    bytesIn: data.ifi_ibytes,
                    bytesOut: data.ifi_obytes
                )
            )
        }

        return results
    }
}
