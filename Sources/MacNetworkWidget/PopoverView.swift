import AppKit
import NetworkWidgetCore
import SwiftUI

/// Main dropdown panel UI shown when clicking the menu bar widget.
struct PopoverView: View {
    static let panelWidth: CGFloat = 316

    @ObservedObject var monitor: NetworkMonitorService
    @ObservedObject var settings: AppSettings
    @ObservedObject var launchAtLogin: LaunchAtLoginManager

    let onQuit: () -> Void

    @State private var copiedDiagnostics = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection
            speedCardsSection
            SpeedSparklineView(history: monitor.history, unit: settings.speedUnit)
            diagnosticsSection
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

            VStack(alignment: .leading, spacing: 3) {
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

                HStack(spacing: 6) {
                    Text(headerSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if let signal = monitor.diagnostics.wifi?.signal {
                        Text("•")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        HStack(spacing: 4) {
                            SignalBarsView(signal: signal)
                            Text("\(signal.rssi) dBm")
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .help("Wi-Fi Signal: \(signal.formattedSummary)")
                    }
                }
            }

            Spacer(minLength: 4)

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

    private var headerSubtitle: String {
        if let ssid = monitor.diagnostics.wifi?.ssid, !ssid.isEmpty {
            return ssid
        }
        return monitor.connectivity.interfaceSummary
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

    // MARK: - Collapsible Connection Diagnostics

    private var diagnosticsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Button {
                    settings.isDiagnosticsExpanded.toggle()
                    if settings.isDiagnosticsExpanded {
                        monitor.refreshDiagnostics()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(settings.isDiagnosticsExpanded ? 90 : 0))
                        Text("Connection Diagnostics")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Spacer()
                        if !settings.isDiagnosticsExpanded, let quickBadge = collapsedDiagnosticsHint {
                            Text(quickBadge)
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if settings.isDiagnosticsExpanded {
                    Button {
                        copyDiagnosticsReport()
                    } label: {
                        Image(systemName: copiedDiagnostics ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(copiedDiagnostics ? Color.green : Color.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Copy diagnostic report")
                }
            }

            if settings.isDiagnosticsExpanded {
                diagnosticsDetailsCard
            }
        }
    }

    private var collapsedDiagnosticsHint: String? {
        if let signal = monitor.diagnostics.wifi?.signal {
            return "\(signal.quality.rawValue) • \(signal.percentage)%"
        }
        if let ip = monitor.diagnostics.ipv4Address {
            return ip
        }
        return nil
    }

    private var diagnosticsDetailsCard: some View {
        let diag = monitor.diagnostics

        return VStack(alignment: .leading, spacing: 6) {
            if let wifi = diag.wifi {
                if let ssid = wifi.ssid, !ssid.isEmpty {
                    diagnosticRow(label: "Wi-Fi", value: ssid)
                }
                if let signal = wifi.signal {
                    HStack(spacing: 6) {
                        Text("Signal")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        SignalBarsView(signal: signal)
                        Text("\(signal.rssi) dBm (\(signal.quality.rawValue), \(signal.percentage)%)")
                            .font(.caption)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    if let noise = signal.noise, let snr = signal.snr {
                        diagnosticRow(label: "Noise / SNR", value: "\(noise) dBm / \(snr) dB")
                    }
                }
                if let rate = wifi.formattedTransmitRate {
                    diagnosticRow(label: "Link Speed", value: rate)
                }
                if let phy = wifi.phyMode {
                    diagnosticRow(label: "Standard", value: phy)
                }
                if let channel = wifi.channelSummary {
                    diagnosticRow(label: "Channel", value: channel)
                }
                if let security = wifi.security {
                    diagnosticRow(label: "Security", value: security)
                }
                Divider()
                    .opacity(0.6)
                    .padding(.vertical, 1)
            }

            diagnosticRow(label: "Interface", value: monitor.connectivity.interfaceSummary)

            if let ipv4 = diag.ipv4Address {
                diagnosticRow(label: "Local IP", value: ipv4)
            }
            if let ipv6 = diag.ipv6Address {
                diagnosticRow(label: "IPv6", value: ipv6)
            }
            if let router = diag.routerAddress {
                diagnosticRow(label: "Router", value: router)
            }
            if !diag.dnsServers.isEmpty {
                diagnosticRow(
                    label: "DNS",
                    value: diag.dnsServers.prefix(2).joined(separator: ", ")
                )
            }
            if let latency = monitor.connectivity.latencyMs, monitor.connectivity.status == .online {
                diagnosticRow(label: "Latency", value: "\(latency) ms")
            }

            if diag.isVPNActive || diag.isExpensive || diag.isConstrained || diag.supportsIPv4 || diag.supportsIPv6 {
                HStack(spacing: 5) {
                    if diag.supportsIPv4 {
                        diagnosticBadge("IPv4", tint: .secondary)
                    }
                    if diag.supportsIPv6 {
                        diagnosticBadge("IPv6", tint: .secondary)
                    }
                    if diag.isVPNActive {
                        diagnosticBadge("VPN", tint: .accentColor)
                    }
                    if diag.isExpensive {
                        diagnosticBadge("Metered", tint: .orange)
                    }
                    if diag.isConstrained {
                        diagnosticBadge("Low Data", tint: .orange)
                    }
                    Spacer()
                }
                .padding(.top, 2)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
    }

    private func diagnosticRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.caption)
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
    }

    private func diagnosticBadge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(tint.opacity(0.14)))
            .foregroundStyle(tint)
    }

    private func copyDiagnosticsReport() {
        let report = monitor.diagnostics.plainTextReport(connectivity: monitor.connectivity)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        copiedDiagnostics = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            copiedDiagnostics = false
        }
    }

    // MARK: - Preferences & Footer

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
