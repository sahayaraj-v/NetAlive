import Foundation

/// Overall quality & stability tier for an active internet connection.
public enum ConnectionQualityLevel: String, Equatable, Sendable {
    /// Normal latency, low jitter, reliable probes, and healthy local link speed.
    case good
    /// Connection works, but has high latency, weak Wi-Fi signal, or very low PHY link speed.
    case slow
    /// Connection is experiencing packet/probe drops or severe latency spikes/jitter.
    case unstable

    public var title: String {
        switch self {
        case .good:
            return "Stable"
        case .slow:
            return "Slow"
        case .unstable:
            return "Unstable"
        }
    }
}

/// Evaluated internet quality & stability snapshot derived from rolling probes and link metrics.
public struct ConnectionQualityAssessment: Equatable, Sendable {
    public let level: ConnectionQualityLevel
    public let reason: String?
    public let jitterMs: Int?
    public let probeLossPercent: Int

    public init(
        level: ConnectionQualityLevel = .good,
        reason: String? = nil,
        jitterMs: Int? = nil,
        probeLossPercent: Int = 0
    ) {
        self.level = level
        self.reason = reason
        self.jitterMs = jitterMs
        self.probeLossPercent = max(0, min(100, probeLossPercent))
    }

    public var isDegraded: Bool {
        level != .good
    }

    public static let good = ConnectionQualityAssessment(level: .good)
}

/// Rolling tracker of active reachability probe samples that evaluates connection speed quality
/// and stability without false-triggering when network traffic is merely idle (`0 B/s`).
public struct ProbeHistoryTracker: Equatable, Sendable {
    public struct Sample: Equatable, Sendable {
        public let isReachable: Bool
        public let latencyMs: Int?

        public init(isReachable: Bool, latencyMs: Int?) {
            self.isReachable = isReachable
            self.latencyMs = latencyMs
        }
    }

    public let capacity: Int
    public private(set) var samples: [Sample] = []

    /// Thresholds (tunable & testable).
    public static let highLatencyThresholdMs = 350
    public static let severeLatencyThresholdMs = 900
    public static let highJitterThresholdMs = 120
    public static let lowWiFiLinkRateMbps = 20.0
    public static let weakWiFiRSSIdBm = -80
    public static let lowWiFiSNRdB = 12

    public init(capacity: Int = 8) {
        self.capacity = max(3, capacity)
    }

    public mutating func record(isReachable: Bool, latencyMs: Int?) {
        samples.append(Sample(isReachable: isReachable, latencyMs: isReachable ? latencyMs : nil))
        if samples.count > capacity {
            samples.removeFirst(samples.count - capacity)
        }
    }

    public mutating func reset() {
        samples.removeAll(keepingCapacity: true)
    }

    /// Mean absolute variation (`|rtt_i - rtt_{i-1}|`) across successful latency readings.
    public var averageJitterMs: Int? {
        let latencies = samples.compactMap(\.latencyMs)
        guard latencies.count >= 2 else { return nil }

        var totalDelta = 0
        for index in 1..<latencies.count {
            totalDelta += abs(latencies[index] - latencies[index - 1])
        }
        let avg = Double(totalDelta) / Double(latencies.count - 1)
        return Int(avg.rounded())
    }

    /// Evaluates current internet quality when `status == .online`.
    public func evaluate(
        status: ConnectivityStatus,
        latestLatencyMs: Int?,
        wifi: WiFiDiagnostics?
    ) -> ConnectionQualityAssessment {
        guard status == .online else {
            return .good
        }

        let jitter = averageJitterMs
        let failedCount = samples.reduce(0) { $0 + ($1.isReachable ? 0 : 1) }
        let lossPercent: Int
        if samples.isEmpty {
            lossPercent = 0
        } else {
            lossPercent = Int((Double(failedCount) / Double(samples.count) * 100.0).rounded())
        }

        // 1. Unstable checks (intermittent drops, severe jitter, or extreme latency spikes).
        if samples.count >= 2 && failedCount > 0 {
            return ConnectionQualityAssessment(
                level: .unstable,
                reason: "Intermittent drops (\(failedCount) of \(samples.count) recent checks failed)",
                jitterMs: jitter,
                probeLossPercent: lossPercent
            )
        }

        if let jitter, jitter >= Self.highJitterThresholdMs {
            return ConnectionQualityAssessment(
                level: .unstable,
                reason: "High latency jitter (±\(jitter) ms)",
                jitterMs: jitter,
                probeLossPercent: lossPercent
            )
        }

        if let latency = latestLatencyMs, latency >= Self.severeLatencyThresholdMs {
            return ConnectionQualityAssessment(
                level: .unstable,
                reason: "Severe response delay (\(latency) ms)",
                jitterMs: jitter,
                probeLossPercent: lossPercent
            )
        }

        // 2. Slow / degraded link checks (very low Wi-Fi link rate, high latency, or very weak signal).
        if let rate = wifi?.transmitRateMbps, rate > 0, rate < Self.lowWiFiLinkRateMbps {
            let formatted = wifi?.formattedTransmitRate ?? "\(Int(rate.rounded())) Mbps"
            return ConnectionQualityAssessment(
                level: .slow,
                reason: "Very low Wi-Fi link speed (\(formatted))",
                jitterMs: jitter,
                probeLossPercent: lossPercent
            )
        }

        if let latency = latestLatencyMs, latency >= Self.highLatencyThresholdMs {
            return ConnectionQualityAssessment(
                level: .slow,
                reason: "High response latency (\(latency) ms)",
                jitterMs: jitter,
                probeLossPercent: lossPercent
            )
        }

        if let signal = wifi?.signal {
            if signal.rssi <= Self.weakWiFiRSSIdBm {
                return ConnectionQualityAssessment(
                    level: .slow,
                    reason: "Very weak Wi-Fi signal (\(signal.rssi) dBm)",
                    jitterMs: jitter,
                    probeLossPercent: lossPercent
                )
            }
            if let snr = signal.snr, snr <= Self.lowWiFiSNRdB {
                return ConnectionQualityAssessment(
                    level: .slow,
                    reason: "High Wi-Fi interference (SNR \(snr) dB)",
                    jitterMs: jitter,
                    probeLossPercent: lossPercent
                )
            }
        }

        return ConnectionQualityAssessment(
            level: .good,
            reason: nil,
            jitterMs: jitter,
            probeLossPercent: lossPercent
        )
    }
}
