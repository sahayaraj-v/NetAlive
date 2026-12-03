import NetworkWidgetCore
import SwiftUI

/// Compact 4-bar visual Wi-Fi signal strength indicator colored by signal quality.
struct SignalBarsView: View {
    let signal: SignalStrength

    private let barHeights: [CGFloat] = [4, 7, 10, 13]

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.8) {
            ForEach(0..<4, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(index < signal.bars ? barColor : Color.primary.opacity(0.18))
                    .frame(width: 2.6, height: barHeights[index])
            }
        }
        .frame(height: 13, alignment: .bottom)
        .accessibilityLabel("Signal strength \(signal.quality.rawValue), \(signal.rssi) dBm")
    }

    private var barColor: Color {
        switch signal.quality {
        case .excellent, .good:
            return .green
        case .fair:
            return .orange
        case .weak:
            return .red
        }
    }
}
