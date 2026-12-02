import Foundation

/// Stateful, platform-independent calculator that turns periodic interface byte counter
/// snapshots into accurate upload/download rates and session totals.
public final class SpeedCalculator {
    private var previousCounters: [String: InterfaceByteCounters] = [:]
    private var previousTimestamp: TimeInterval?

    /// Maximum elapsed interval (in seconds) before treating a gap as sleep/wake
    /// and re-seeding the baseline instead of emitting a stale average.
    public let maxValidInterval: TimeInterval

    /// Total bytes downloaded across tracked interfaces since launch or last reset.
    public private(set) var totalDownloadedBytes: UInt64 = 0

    /// Total bytes uploaded across tracked interfaces since launch or last reset.
    public private(set) var totalUploadedBytes: UInt64 = 0

    public init(maxValidInterval: TimeInterval = 30.0) {
        self.maxValidInterval = maxValidInterval
    }

    /// Determines whether a BSD interface name represents an external physical/cellular
    /// network interface whose traffic should be counted.
    ///
    /// Excludes loopback (`lo*`), Apple Wireless Direct Link (`awdl*`, `llw*`),
    /// internal bridges (`anpi*`, `ap*`, `bridge*`), and VPN tunnels (`utun*`, `ipsec*`)
    /// so tunneled traffic is not double-counted alongside the underlying `en*` interface.
    public static func shouldTrackInterface(named name: String) -> Bool {
        if name.hasPrefix("en") || name.hasPrefix("pdp_ip") {
            return true
        }
        return false
    }

    /// Computes unsigned 32-bit counter delta with wrap-around handling.
    public static func counterDelta(from previous: UInt32, to current: UInt32) -> UInt64 {
        if current >= previous {
            return UInt64(current - previous)
        }
        // 32-bit counter wrapped past UInt32.max back to 0.
        return UInt64(UInt32.max - previous) + UInt64(current) + 1
    }

    /// Processes a new snapshot of interface byte counters captured at a monotonic `timestamp`.
    ///
    /// On the very first sample, or after a long pause (such as system sleep/wake),
    /// this seeds the baseline and returns `.zero`.
    public func record(
        counters: [InterfaceByteCounters],
        at timestamp: TimeInterval
    ) -> SpeedSample {
        let filtered = counters.filter { Self.shouldTrackInterface(named: $0.interfaceName) }
        var currentMap: [String: InterfaceByteCounters] = [:]
        currentMap.reserveCapacity(filtered.count)
        for entry in filtered {
            currentMap[entry.interfaceName] = entry
        }

        defer {
            previousCounters = currentMap
            previousTimestamp = timestamp
        }

        guard let lastTime = previousTimestamp else {
            return SpeedSample(downloadBytesPerSecond: 0, uploadBytesPerSecond: 0, timestamp: timestamp)
        }

        let elapsed = timestamp - lastTime
        guard elapsed > 0.05 && elapsed <= maxValidInterval else {
            return SpeedSample(downloadBytesPerSecond: 0, uploadBytesPerSecond: 0, timestamp: timestamp)
        }

        var deltaIn: UInt64 = 0
        var deltaOut: UInt64 = 0

        for (name, current) in currentMap {
            guard let previous = previousCounters[name] else {
                // Newly appeared interface: seed baseline without spiking.
                continue
            }
            deltaIn &+= Self.counterDelta(from: previous.bytesIn, to: current.bytesIn)
            deltaOut &+= Self.counterDelta(from: previous.bytesOut, to: current.bytesOut)
        }

        totalDownloadedBytes &+= deltaIn
        totalUploadedBytes &+= deltaOut

        return SpeedSample(
            downloadBytesPerSecond: Double(deltaIn) / elapsed,
            uploadBytesPerSecond: Double(deltaOut) / elapsed,
            deltaBytesIn: deltaIn,
            deltaBytesOut: deltaOut,
            timestamp: timestamp
        )
    }

    /// Resets cumulative session download/upload counters while preserving rate baselines.
    public func resetTotals() {
        totalDownloadedBytes = 0
        totalUploadedBytes = 0
    }

    /// Clears both baselines and cumulative totals.
    public func resetAll() {
        previousCounters.removeAll()
        previousTimestamp = nil
        totalDownloadedBytes = 0
        totalUploadedBytes = 0
    }
}
