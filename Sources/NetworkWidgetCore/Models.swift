import Foundation

/// High-level internet reachability state.
public enum ConnectivityStatus: String, Equatable, Sendable {
    /// Network path is available and an external internet probe succeeded.
    case online
    /// Network path is available, currently verifying internet reachability.
    case checking
    /// Local network path is active (e.g., Wi-Fi connected), but internet probe failed.
    case limited
    /// No active network path is available.
    case offline

    public var displayTitle: String {
        switch self {
        case .online:
            return "Connected"
        case .checking:
            return "Checking…"
        case .limited:
            return "No Internet"
        case .offline:
            return "Offline"
        }
    }

    public var shortLabel: String {
        switch self {
        case .online:
            return "Online"
        case .checking:
            return "Checking"
        case .limited:
            return "No Net"
        case .offline:
            return "Offline"
        }
    }

    public var isInternetAvailable: Bool {
        self == .online
    }
}

/// Primary network interface category reported by the system.
public enum NetworkInterfaceKind: String, Equatable, Sendable {
    case wifi = "Wi-Fi"
    case ethernet = "Ethernet"
    case cellular = "Cellular"
    case other = "Network"
    case none = "Disconnected"

    public var symbolName: String {
        switch self {
        case .wifi:
            return "wifi"
        case .ethernet:
            return "cable.connector"
        case .cellular:
            return "antenna.radiowaves.left.and.right"
        case .other:
            return "network"
        case .none:
            return "wifi.slash"
        }
    }
}

/// Point-in-time summary of internet and interface state.
public struct ConnectivitySnapshot: Equatable, Sendable {
    public var status: ConnectivityStatus
    public var interfaceKind: NetworkInterfaceKind
    public var interfaceName: String?
    public var latencyMs: Int?
    public var lastChecked: Date?

    public init(
        status: ConnectivityStatus = .checking,
        interfaceKind: NetworkInterfaceKind = .none,
        interfaceName: String? = nil,
        latencyMs: Int? = nil,
        lastChecked: Date? = nil
    ) {
        self.status = status
        self.interfaceKind = interfaceKind
        self.interfaceName = interfaceName
        self.latencyMs = latencyMs
        self.lastChecked = lastChecked
    }

    public var interfaceSummary: String {
        if let name = interfaceName, !name.isEmpty {
            return "\(interfaceKind.rawValue) (\(name))"
        }
        return interfaceKind.rawValue
    }
}

/// Raw 32-bit interface byte counters read from Darwin `if_data`.
public struct InterfaceByteCounters: Equatable, Sendable {
    public let interfaceName: String
    public let bytesIn: UInt32
    public let bytesOut: UInt32

    public init(interfaceName: String, bytesIn: UInt32, bytesOut: UInt32) {
        self.interfaceName = interfaceName
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
    }
}

/// Computed transfer rates for a single sampling interval.
public struct SpeedSample: Equatable, Sendable {
    public let downloadBytesPerSecond: Double
    public let uploadBytesPerSecond: Double
    public let deltaBytesIn: UInt64
    public let deltaBytesOut: UInt64
    public let timestamp: TimeInterval

    public init(
        downloadBytesPerSecond: Double,
        uploadBytesPerSecond: Double,
        deltaBytesIn: UInt64 = 0,
        deltaBytesOut: UInt64 = 0,
        timestamp: TimeInterval = 0
    ) {
        self.downloadBytesPerSecond = max(0, downloadBytesPerSecond)
        self.uploadBytesPerSecond = max(0, uploadBytesPerSecond)
        self.deltaBytesIn = deltaBytesIn
        self.deltaBytesOut = deltaBytesOut
        self.timestamp = timestamp
    }

    public static let zero = SpeedSample(downloadBytesPerSecond: 0, uploadBytesPerSecond: 0)
}

/// Display unit for transfer speeds.
public enum SpeedUnit: String, CaseIterable, Identifiable, Sendable {
    case bytesPerSecond
    case bitsPerSecond

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .bytesPerSecond:
            return "B/s"
        case .bitsPerSecond:
            return "b/s"
        }
    }
}

/// Layout style used in the macOS menu bar.
public enum MenuBarLayout: String, CaseIterable, Identifiable, Sendable {
    /// Two-line compact layout (upload on top, download on bottom).
    case stacked
    /// Single-line layout (download and upload side by side).
    case inline

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .stacked:
            return "Stacked"
        case .inline:
            return "Inline"
        }
    }
}

/// Sampling cadence for network throughput readings.
public enum RefreshInterval: Double, CaseIterable, Identifiable, Sendable {
    case oneSecond = 1.0
    case twoSeconds = 2.0
    case fiveSeconds = 5.0

    public var id: Double { rawValue }

    public var title: String {
        switch self {
        case .oneSecond:
            return "1s"
        case .twoSeconds:
            return "2s"
        case .fiveSeconds:
            return "5s"
        }
    }
}

/// Qualitative rating derived from Wi-Fi RSSI in dBm.
public enum SignalQuality: String, Equatable, Sendable {
    case excellent = "Excellent"
    case good = "Good"
    case fair = "Fair"
    case weak = "Weak"
}

/// Normalized Wi-Fi signal strength reading derived from RSSI (dBm) and optional noise floor (dBm).
public struct SignalStrength: Equatable, Sendable {
    /// Received Signal Strength Indicator in dBm (negative value, e.g. `-52`).
    public let rssi: Int
    /// Optional noise floor measurement in dBm (negative value, e.g. `-90`).
    public let noise: Int?

    public init?(rssi: Int, noise: Int? = nil) {
        // CoreWLAN reports 0 when the Wi-Fi interface is not associated with a network.
        guard rssi < 0 else { return nil }
        self.rssi = rssi
        if let noise, noise < 0 {
            self.noise = noise
        } else {
            self.noise = nil
        }
    }

    /// Approximate signal quality percentage (`0...100`) mapped from `-100 dBm` (0%) to `-50 dBm` (100%).
    public var percentage: Int {
        let clamped = min(-50, max(-100, rssi))
        return (clamped + 100) * 2
    }

    /// Number of filled signal bars (`1...4`).
    public var bars: Int {
        switch rssi {
        case -55...0:
            return 4
        case -67 ..< -55:
            return 3
        case -77 ..< -67:
            return 2
        default:
            return 1
        }
    }

    /// Qualitative signal rating.
    public var quality: SignalQuality {
        switch bars {
        case 4:
            return .excellent
        case 3:
            return .good
        case 2:
            return .fair
        default:
            return .weak
        }
    }

    /// Signal-to-Noise Ratio (dB) when noise measurement is available.
    public var snr: Int? {
        guard let noise else { return nil }
        return max(0, rssi - noise)
    }

    public var formattedSummary: String {
        "\(rssi) dBm (\(quality.rawValue), \(percentage)%)"
    }
}

/// Wi-Fi radio and link-layer diagnostics from CoreWLAN.
public struct WiFiDiagnostics: Equatable, Sendable {
    public var ssid: String?
    public var signal: SignalStrength?
    public var transmitRateMbps: Double?
    public var channelNumber: Int?
    public var channelBand: String?
    public var channelWidth: String?
    public var phyMode: String?
    public var security: String?

    public init(
        ssid: String? = nil,
        signal: SignalStrength? = nil,
        transmitRateMbps: Double? = nil,
        channelNumber: Int? = nil,
        channelBand: String? = nil,
        channelWidth: String? = nil,
        phyMode: String? = nil,
        security: String? = nil
    ) {
        self.ssid = ssid
        self.signal = signal
        self.transmitRateMbps = transmitRateMbps
        self.channelNumber = channelNumber
        self.channelBand = channelBand
        self.channelWidth = channelWidth
        self.phyMode = phyMode
        self.security = security
    }

    public var channelSummary: String? {
        guard let channelNumber else { return nil }
        var details: [String] = []
        if let channelBand { details.append(channelBand) }
        if let channelWidth { details.append(channelWidth) }
        if details.isEmpty {
            return "Ch \(channelNumber)"
        }
        return "Ch \(channelNumber) (\(details.joined(separator: ", ")))"
    }

    public var formattedTransmitRate: String? {
        guard let rate = transmitRateMbps, rate > 0 else { return nil }
        if rate >= 1000 {
            return String(format: "%.1f Gbps", rate / 1000.0)
        }
        return "\(Int(rate.rounded())) Mbps"
    }
}

/// Full connection diagnostics snapshot displayed inside the popover's collapsible diagnostics section.
public struct ConnectionDiagnostics: Equatable, Sendable {
    public var ipv4Address: String?
    public var ipv6Address: String?
    public var routerAddress: String?
    public var dnsServers: [String]
    public var supportsIPv4: Bool
    public var supportsIPv6: Bool
    public var isExpensive: Bool
    public var isConstrained: Bool
    public var isVPNActive: Bool
    public var wifi: WiFiDiagnostics?

    public init(
        ipv4Address: String? = nil,
        ipv6Address: String? = nil,
        routerAddress: String? = nil,
        dnsServers: [String] = [],
        supportsIPv4: Bool = false,
        supportsIPv6: Bool = false,
        isExpensive: Bool = false,
        isConstrained: Bool = false,
        isVPNActive: Bool = false,
        wifi: WiFiDiagnostics? = nil
    ) {
        self.ipv4Address = ipv4Address
        self.ipv6Address = ipv6Address
        self.routerAddress = routerAddress
        self.dnsServers = dnsServers
        self.supportsIPv4 = supportsIPv4
        self.supportsIPv6 = supportsIPv6
        self.isExpensive = isExpensive
        self.isConstrained = isConstrained
        self.isVPNActive = isVPNActive
        self.wifi = wifi
    }

    public static let empty = ConnectionDiagnostics()

    /// Formats a plain-text report suitable for copying to the clipboard.
    public func plainTextReport(
        connectivity: ConnectivitySnapshot,
        quality: ConnectionQualityAssessment? = nil
    ) -> String {
        var lines: [String] = [
            "Status: \(connectivity.status.displayTitle)",
            "Interface: \(connectivity.interfaceSummary)"
        ]
        if let quality, connectivity.status == .online {
            if let reason = quality.reason {
                lines.append("Quality: \(quality.level.title) — \(reason)")
            } else {
                lines.append("Quality: \(quality.level.title)")
            }
        }
        if let latency = connectivity.latencyMs {
            if let jitter = quality?.jitterMs {
                lines.append("Latency / Jitter: \(latency) ms (±\(jitter) ms)")
            } else {
                lines.append("Latency: \(latency) ms")
            }
        }
        if let wifi {
            if let ssid = wifi.ssid, !ssid.isEmpty {
                lines.append("Wi-Fi Network: \(ssid)")
            }
            if let signal = wifi.signal {
                lines.append("Signal: \(signal.formattedSummary)")
                if let noise = signal.noise, let snr = signal.snr {
                    lines.append("Noise / SNR: \(noise) dBm / \(snr) dB")
                }
            }
            if let linkRate = wifi.formattedTransmitRate {
                lines.append("Link Speed: \(linkRate)")
            }
            if let phy = wifi.phyMode {
                lines.append("Wi-Fi Mode: \(phy)")
            }
            if let channel = wifi.channelSummary {
                lines.append("Channel: \(channel)")
            }
            if let security = wifi.security {
                lines.append("Security: \(security)")
            }
        }
        if let ipv4Address {
            lines.append("IPv4: \(ipv4Address)")
        }
        if let ipv6Address {
            lines.append("IPv6: \(ipv6Address)")
        }
        if let routerAddress {
            lines.append("Router: \(routerAddress)")
        }
        if !dnsServers.isEmpty {
            lines.append("DNS: \(dnsServers.joined(separator: ", "))")
        }
        var flags: [String] = []
        if isVPNActive { flags.append("VPN") }
        if isExpensive { flags.append("Metered/Hotspot") }
        if isConstrained { flags.append("Low Data Mode") }
        if !flags.isEmpty {
            lines.append("Flags: \(flags.joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
    }
}
