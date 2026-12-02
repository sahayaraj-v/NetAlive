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
