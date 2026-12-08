import NetworkWidgetCore
import SwiftUI

/// Dual-series sparkline visualizing recent download and upload throughput.
struct SpeedSparklineView: View {
    let history: SpeedHistory
    let unit: SpeedUnit

    private let downloadColor = Color.accentColor
    private let uploadColor = Color.purple

    var body: some View {
        let peak = history.peakBytesPerSecond(minimumScale: 1024.0)

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Activity")
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)

                Spacer()

                HStack(spacing: 10) {
                    legendDot(color: downloadColor, label: "Down")
                    legendDot(color: uploadColor, label: "Up")
                    Text("Peak \(SpeedFormatter.formatSpeed(bytesPerSecond: peak, unit: unit, compact: true))")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
            }

            Canvas { context, size in
                guard size.width > 2, size.height > 2 else { return }

                // Subtle horizontal baseline & midpoint gridlines.
                for fraction in [0.5, 1.0] {
                    let y = size.height * fraction
                    var gridPath = Path()
                    gridPath.move(to: CGPoint(x: 0, y: y))
                    gridPath.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(
                        gridPath,
                        with: .color(Color.primary.opacity(0.08)),
                        lineWidth: 0.75
                    )
                }

                let samples = history.samples
                guard samples.count >= 2 else { return }

                let capacity = max(2, history.capacity)
                let stepX = size.width / CGFloat(capacity - 1)
                let startOffset = CGFloat(capacity - samples.count) * stepX

                func points(for keyPath: KeyPath<SpeedSample, Double>) -> [CGPoint] {
                    samples.enumerated().map { index, sample in
                        let x = startOffset + CGFloat(index) * stepX
                        let normalized = min(1.0, max(0.0, sample[keyPath: keyPath] / peak))
                        let y = size.height - CGFloat(normalized) * (size.height - 4) - 2
                        return CGPoint(x: x, y: y)
                    }
                }

                let downloadPoints = points(for: \.downloadBytesPerSecond)
                let uploadPoints = points(for: \.uploadBytesPerSecond)

                // Download soft fill under curve.
                if let first = downloadPoints.first, let last = downloadPoints.last {
                    var areaPath = Path()
                    areaPath.move(to: CGPoint(x: first.x, y: size.height))
                    for pt in downloadPoints {
                        areaPath.addLine(to: pt)
                    }
                    areaPath.addLine(to: CGPoint(x: last.x, y: size.height))
                    areaPath.closeSubpath()

                    context.fill(
                        areaPath,
                        with: .linearGradient(
                            Gradient(colors: [
                                downloadColor.opacity(0.26),
                                downloadColor.opacity(0.02)
                            ]),
                            startPoint: CGPoint(x: 0, y: 0),
                            endPoint: CGPoint(x: 0, y: size.height)
                        )
                    )
                }

                // Stroke download line.
                var downloadLine = Path()
                downloadLine.addLines(downloadPoints)
                context.stroke(
                    downloadLine,
                    with: .color(downloadColor),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                )

                // Stroke upload line.
                var uploadLine = Path()
                uploadLine.addLines(uploadPoints)
                context.stroke(
                    uploadLine,
                    with: .color(uploadColor.opacity(0.9)),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                )
            }
            .frame(height: 58)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
