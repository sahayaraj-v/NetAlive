import NetworkWidgetCore
import SwiftUI

/// Main dropdown panel UI shown when clicking the menu bar widget.
struct PopoverView: View {
    static let panelWidth: CGFloat = 316

    @ObservedObject var monitor: NetworkMonitorService
    @ObservedObject var settings: AppSettings
    @ObservedObject var launchAtLogin: LaunchAtLoginManager

    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection
            speedCardsSection
            SpeedSparklineView(history: monitor.history, unit: settings.speedUnit)
            Divider()
            preferencesSection
            Divider()
            footerSection
        }
        .padding(16)
        .frame(width: Self.panelWidth)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
    }

    // MARK: - Sections

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                Circle()
                    .fill(statusColor.opacity(0.16))
                    .frame(width: 32, height: 32)
                Image(systemName: monitor.connectivity.interfaceKind.symbolName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(statusColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(monitor.connectivity.status.displayTitle)
                        .font(.headline)
                    if let latency = monitor.connectivity.latencyMs, monitor.connectivity.status == .online {
                        Text("\(latency) ms")
                            .font(.caption2)
                            .monospacedDigit()
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                            .foregroundStyle(.secondary)
                    }
                }

                Text(monitor.connectivity.interfaceSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                monitor.checkInternetNow()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.borderless)
            .help("Check internet connectivity now")
        }
    }

    private var speedCardsSection: some View {
        HStack(spacing: 10) {
            speedCard(
                title: "Download",
                symbol: "arrow.down.circle.fill",
                tint: .accentColor,
                speed: SpeedFormatter.formatSpeed(
                    bytesPerSecond: monitor.currentSpeed.downloadBytesPerSecond,
                    unit: settings.speedUnit
                ),
                total: SpeedFormatter.formatTotalBytes(monitor.totalDownloadedBytes)
            )

            speedCard(
                title: "Upload",
                symbol: "arrow.up.circle.fill",
                tint: .purple,
                speed: SpeedFormatter.formatSpeed(
                    bytesPerSecond: monitor.currentSpeed.uploadBytesPerSecond,
                    unit: settings.speedUnit
                ),
                total: SpeedFormatter.formatTotalBytes(monitor.totalUploadedBytes)
            )
        }
    }

    private func speedCard(
        title: String,
        symbol: String,
        tint: Color,
        speed: String,
        total: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.caption)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(speed)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text("Session: \(total)")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    private var preferencesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Start at Login", systemImage: "power")
                    .font(.subheadline)
                Spacer()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { launchAtLogin.isEnabled },
                        set: { launchAtLogin.setEnabled($0) }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            if let message = launchAtLogin.errorMessage {
                VStack(alignment: .leading, spacing: 4) {
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)

                    if launchAtLogin.requiresApproval {
                        Button("Open Login Items Settings") {
                            launchAtLogin.openLoginItemsSettings()
                        }
                        .font(.caption2)
                        .buttonStyle(.link)
                    }
                }
            }

            settingRow(title: "Menu Bar") {
                Picker("", selection: $settings.menuBarLayout) {
                    ForEach(MenuBarLayout.allCases) { layout in
                        Text(layout.title).tag(layout)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
            }

            settingRow(title: "Units") {
                Picker("", selection: $settings.speedUnit) {
                    ForEach(SpeedUnit.allCases) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
            }

            settingRow(title: "Refresh") {
                Picker("", selection: $settings.refreshInterval) {
                    ForEach(RefreshInterval.allCases) { interval in
                        Text(interval.title).tag(interval)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
            }
        }
    }

    private func settingRow<Control: View>(title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            control()
        }
    }

    private var footerSection: some View {
        HStack {
            Button("Reset Totals") {
                monitor.resetSessionTotals()
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)

            Spacer()

            Button("Quit") {
                onQuit()
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .fontWeight(.medium)
        }
    }

    private var statusColor: Color {
        switch monitor.connectivity.status {
        case .online:
            return .green
        case .checking:
            return .secondary
        case .limited:
            return .orange
        case .offline:
            return .red
        }
    }
}
