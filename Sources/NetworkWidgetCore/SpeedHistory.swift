import Foundation

/// Rolling history buffer of recent network speed samples for sparkline rendering.
public struct SpeedHistory: Equatable, Sendable {
    public let capacity: Int
    public private(set) var samples: [SpeedSample]

    public init(capacity: Int = 60) {
        self.capacity = max(2, capacity)
        self.samples = []
    }

    public mutating func append(_ sample: SpeedSample) {
        samples.append(sample)
        if samples.count > capacity {
            samples.removeFirst(samples.count - capacity)
        }
    }

    public mutating func clear() {
        samples.removeAll(keepingCapacity: true)
    }

    /// Maximum throughput (in bytes/sec) across both upload and download in the current window.
    /// Returns at least `minimumScale` so flat zero graphs remain legible.
    public func peakBytesPerSecond(minimumScale: Double = 1024.0) -> Double {
        let maxValue = samples.reduce(0.0) { currentMax, sample in
            max(currentMax, max(sample.downloadBytesPerSecond, sample.uploadBytesPerSecond))
        }
        return max(maxValue, minimumScale)
    }
}
