import CoreWLAN
import Darwin
import Foundation
import NetworkWidgetCore
import SystemConfiguration

/// Captures live Wi-Fi radio metrics (CoreWLAN), local IP addresses (getifaddrs),
/// and gateway/DNS configuration (SystemConfiguration) without requiring root privileges.
enum ConnectionDiagnosticsReader {
    struct PathAttributes: Sendable {
        var interfaceKind: NetworkInterfaceKind
        var interfaceName: String?
        var supportsIPv4: Bool
        var supportsIPv6: Bool
        var isExpensive: Bool
        var isConstrained: Bool

        static let disconnected = PathAttributes(
            interfaceKind: .none,
            interfaceName: nil,
            supportsIPv4: false,
            supportsIPv6: false,
            isExpensive: false,
            isConstrained: false
        )
    }

    static func read(attributes: PathAttributes) -> ConnectionDiagnostics {
        let (router, dnsServers, primaryInterface) = readSystemConfig()
        let activeInterfaceName = attributes.interfaceName ?? primaryInterface
        let addresses = readInterfaceAddresses(targetInterface: activeInterfaceName)

        let wifi: WiFiDiagnostics?
        if attributes.interfaceKind == .wifi {
            wifi = readWiFiDiagnostics(interfaceName: activeInterfaceName)
        } else {
            // Still attach Wi-Fi info if the system is associated to Wi-Fi as a secondary link
            // only when Wi-Fi is the primary interface; otherwise keep diagnostics focused on the active link.
            wifi = nil
        }

        return ConnectionDiagnostics(
            ipv4Address: addresses.ipv4,
            ipv6Address: addresses.ipv6,
            routerAddress: router,
            dnsServers: dnsServers,
            supportsIPv4: attributes.supportsIPv4,
            supportsIPv6: attributes.supportsIPv6,
            isExpensive: attributes.isExpensive,
            isConstrained: attributes.isConstrained,
            isVPNActive: addresses.hasActiveVPN,
            wifi: wifi
        )
    }

    // MARK: - CoreWLAN

    private static func readWiFiDiagnostics(interfaceName: String?) -> WiFiDiagnostics? {
        let client = CWWiFiClient.shared()
        let iface: CWInterface?
        if let interfaceName {
            iface = client.interface(withName: interfaceName) ?? client.interface()
        } else {
            iface = client.interface()
        }

        guard let cw = iface, cw.powerOn() else {
            return nil
        }

        let rssi = cw.rssiValue()
        let noise = cw.noiseMeasurement()
        let signal = SignalStrength(rssi: rssi, noise: noise)

        let rate = cw.transmitRate()
        let transmitRateMbps: Double? = rate > 0 ? rate : nil

        let channel = cw.wlanChannel()
        let channelNumber = channel?.channelNumber
        let channelBand = channel.flatMap { describeBand($0.channelBand) }
        let channelWidth = channel.flatMap { describeWidth($0.channelWidth) }
        let phyMode = describePHYMode(cw.activePHYMode())
        let security = describeSecurity(cw.security())
        let ssid = cw.ssid()

        // If the interface has power on but isn't associated (no signal and no channel), omit.
        if signal == nil && channelNumber == nil && transmitRateMbps == nil {
            return nil
        }

        return WiFiDiagnostics(
            ssid: ssid,
            signal: signal,
            transmitRateMbps: transmitRateMbps,
            channelNumber: channelNumber,
            channelBand: channelBand,
            channelWidth: channelWidth,
            phyMode: phyMode,
            security: security
        )
    }

    private static func describeBand(_ band: CWChannelBand) -> String? {
        switch band {
        case .band2GHz:
            return "2.4 GHz"
        case .band5GHz:
            return "5 GHz"
        case .band6GHz:
            return "6 GHz"
        case .bandUnknown:
            return nil
        @unknown default:
            return nil
        }
    }

    private static func describeWidth(_ width: CWChannelWidth) -> String? {
        switch width {
        case .width20MHz:
            return "20 MHz"
        case .width40MHz:
            return "40 MHz"
        case .width80MHz:
            return "80 MHz"
        case .width160MHz:
            return "160 MHz"
        case .widthUnknown:
            return nil
        @unknown default:
            // Raw value 5 corresponds to 320 MHz on Wi-Fi 7 capable macOS SDKs.
            return width.rawValue == 5 ? "320 MHz" : nil
        }
    }

    private static func describePHYMode(_ mode: CWPHYMode) -> String? {
        switch mode {
        case .mode11a:
            return "802.11a"
        case .mode11b:
            return "802.11b"
        case .mode11g:
            return "802.11g"
        case .mode11n:
            return "Wi-Fi 4 (802.11n)"
        case .mode11ac:
            return "Wi-Fi 5 (802.11ac)"
        case .mode11ax:
            return "Wi-Fi 6 (802.11ax)"
        case .modeNone:
            return nil
        @unknown default:
            return mode.rawValue == 7 ? "Wi-Fi 7 (802.11be)" : nil
        }
    }

    private static func describeSecurity(_ security: CWSecurity) -> String? {
        switch security {
        case .none:
            return "Open"
        case .WEP:
            return "WEP"
        case .wpaPersonal:
            return "WPA Personal"
        case .wpaPersonalMixed:
            return "WPA/WPA2 Personal"
        case .wpa2Personal:
            return "WPA2 Personal"
        case .personal:
            return "Personal"
        case .dynamicWEP:
            return "Dynamic WEP"
        case .wpaEnterprise:
            return "WPA Enterprise"
        case .wpaEnterpriseMixed:
            return "WPA/WPA2 Enterprise"
        case .wpa2Enterprise:
            return "WPA2 Enterprise"
        case .enterprise:
            return "Enterprise"
        case .wpa3Personal:
            return "WPA3 Personal"
        case .wpa3Enterprise:
            return "WPA3 Enterprise"
        case .wpa3Transition:
            return "WPA2/WPA3 Personal"
        case .unknown:
            return nil
        @unknown default:
            return nil
        }
    }

    // MARK: - Interface Addresses & VPN Detection

    private struct InterfaceAddresses {
        var ipv4: String?
        var ipv6: String?
        var hasActiveVPN: Bool
    }

    private static func readInterfaceAddresses(targetInterface: String?) -> InterfaceAddresses {
        var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPointer) == 0, let firstAddr = ifaddrPointer else {
            return InterfaceAddresses(ipv4: nil, ipv6: nil, hasActiveVPN: false)
        }
        defer { freeifaddrs(ifaddrPointer) }

        var ipv4: String?
        var preferredIPv6: String?
        var fallbackIPv6: String?
        var hasActiveVPN = false

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }

            let ifa = current.pointee
            let flags = Int32(ifa.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_RUNNING) != 0, (flags & IFF_LOOPBACK) == 0 else {
                continue
            }
            guard let namePtr = ifa.ifa_name, let addr = ifa.ifa_addr else {
                continue
            }

            let family = Int32(addr.pointee.sa_family)
            guard family == AF_INET || family == AF_INET6 else {
                continue
            }

            let name = String(cString: namePtr)
            var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let status = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &hostBuffer,
                socklen_t(hostBuffer.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard status == 0 else { continue }

            let rawAddress = String(cString: hostBuffer)
            let cleanedAddress = rawAddress.split(separator: "%").first.map(String.init) ?? rawAddress

            // Active VPN tunnels on macOS typically expose a point-to-point IPv4 address on utun*/ppp*/ipsec*.
            if (name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp"))
                && family == AF_INET
                && !cleanedAddress.hasPrefix("169.254.") {
                hasActiveVPN = true
            }

            guard let targetInterface, name == targetInterface else {
                continue
            }

            if family == AF_INET, ipv4 == nil {
                ipv4 = cleanedAddress
            } else if family == AF_INET6 {
                if !cleanedAddress.lowercased().hasPrefix("fe80:") {
                    if preferredIPv6 == nil {
                        preferredIPv6 = cleanedAddress
                    }
                } else if fallbackIPv6 == nil {
                    fallbackIPv6 = cleanedAddress
                }
            }
        }

        return InterfaceAddresses(
            ipv4: ipv4,
            ipv6: preferredIPv6 ?? fallbackIPv6,
            hasActiveVPN: hasActiveVPN
        )
    }

    // MARK: - SystemConfiguration (Router & DNS)

    private static func readSystemConfig() -> (router: String?, dnsServers: [String], primaryInterface: String?) {
        guard let store = SCDynamicStoreCreate(
            nil,
            "com.sahayaraj.mac-network-widget" as CFString,
            nil,
            nil
        ) else {
            return (nil, [], nil)
        }

        var router: String?
        var primaryInterface: String?
        if let ipv4Dict = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any] {
            router = ipv4Dict["Router"] as? String
            primaryInterface = ipv4Dict["PrimaryInterface"] as? String
        }

        var dnsServers: [String] = []
        if let dnsDict = SCDynamicStoreCopyValue(store, "State:/Network/Global/DNS" as CFString) as? [String: Any],
           let servers = dnsDict["ServerAddresses"] as? [String] {
            dnsServers = servers
        }

        return (router, dnsServers, primaryInterface)
    }
}
