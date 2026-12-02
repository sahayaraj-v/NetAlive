import Foundation

/// Formats network throughput and cumulative byte totals for display in the menu bar and popover.
public enum SpeedFormatter {
    /// Formats a byte-per-second throughput rate into a human-readable string.
    ///
    /// Uses binary units (1024) for Bytes/s (`B/s`, `KB/s`, `MB/s`, `GB/s`) and
    /// decimal SI units (1000) for Bits/s (`bps`, `Kbps`, `Mbps`, `Gbps`), matching
    /// standard networking conventions.
    public static func formatSpeed(
        bytesPerSecond: Double,
        unit: SpeedUnit,
        compact: Bool = false
    ) -> String {
        let clamped = max(0, bytesPerSecond)
        switch unit {
        case .bytesPerSecond:
            return formatScaled(
                value: clamped,
                divisor: 1024.0,
                units: compact ? ["B/s", "KB/s", "MB/s", "GB/s"] : ["B/s", "KB/s", "MB/s", "GB/s"]
            )
        case .bitsPerSecond:
            return formatScaled(
                value: clamped * 8.0,
                divisor: 1000.0,
                units: compact ? ["b/s", "Kb/s", "Mb/s", "Gb/s"] : ["bps", "Kbps", "Mbps", "Gbps"]
            )
        }
    }

    /// Formats a cumulative byte count (e.g., session download/upload totals).
    public static func formatTotalBytes(_ bytes: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var unitIndex = 0

        while value >= 1024.0 && unitIndex < units.count - 1 {
            value /= 1024.0
            unitIndex += 1
        }

        if unitIndex == 0 {
            return "\(bytes) B"
        } else if value >= 100 {
            return String(format: "%.0f %@", value, units[unitIndex])
        } else if value >= 10 {
            return String(format: "%.1f %@", value, units[unitIndex])
        } else {
            return String(format: "%.2f %@", value, units[unitIndex])
        }
    }

    private static func formatScaled(value: Double, divisor: Double, units: [String]) -> String {
        if value < 1 {
            return "0 \(units[0])"
        }

        var scaled = value
        var index = 0
        while scaled >= divisor && index < units.count - 1 {
            scaled /= divisor
            index += 1
        }

        if index == 0 {
            return String(format: "%.0f %@", scaled, units[index])
        } else if scaled >= 100 {
            return String(format: "%.0f %@", scaled, units[index])
        } else if scaled >= 10 {
            return String(format: "%.1f %@", scaled, units[index])
        } else {
            return String(format: "%.2f %@", scaled, units[index])
        }
    }
}
