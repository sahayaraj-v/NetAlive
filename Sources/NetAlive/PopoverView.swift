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
    let onLayoutChange: () -> Void

    @State private var copiedDiagnostics = false
    @State private var copiedPorts = false
    @State private var portsFilter: PortsFilter = .listening
    @State private var confirmingPID: Int?
    @State private var confirmResetTask: Task<Void, Never>?

    private let currentProcessID = Int(ProcessInfo.processInfo.processIdentifier)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection
            if monitor.connectivity.status == .online && monitor.connectionQuality.isDegraded {
                connectionQualityBanner
            }
            speedCardsSection
            SpeedSparklineView(history: monitor.history, unit: settings.speedUnit)
            diagnosticsSection
            portsSection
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
                    Text(monitor.connectivity.status.displayTitle)
                        .font(.headline)

                    if monitor.connectivity.status == .online {
                        let degraded = monitor.connectionQuality.isDegraded
                        Text(headerQualityBadgeText)
                            .font(.caption2)
                            .fontWeight(degraded ? .semibold : .regular)
                            .monospacedDigit()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule().fill(
                                    degraded ? Color.orange.opacity(0.18) : Color.primary.opacity(0.08)
                                )
                            )
                            .foregroundStyle(degraded ? Color.orange : Color.secondary)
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

    private var headerQualityBadgeText: String {
        let title = monitor.connectionQuality.level.title
        if let latency = monitor.connectivity.latencyMs {
            return "\(title) • \(latency) ms"
        }
        return title
    }

    private var connectionQualityBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.orange)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(monitor.connectionQuality.level.title) Connection")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)

                if let reason = monitor.connectionQuality.reason {
                    Text(reason)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.orange.opacity(0.11))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.28), lineWidth: 0.8)
        )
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
                if let jitter = monitor.connectionQuality.jitterMs {
                    diagnosticRow(label: "Latency / Jitter", value: "\(latency) ms (±\(jitter) ms)")
                } else {
                    diagnosticRow(label: "Latency", value: "\(latency) ms")
                }
                diagnosticRow(
                    label: "Stability",
                    value: monitor.connectionQuality.reason
                        .map { "\(monitor.connectionQuality.level.title) (\($0))" }
                        ?? monitor.connectionQuality.level.title
                )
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
        let report = monitor.diagnostics.plainTextReport(
            connectivity: monitor.connectivity,
            quality: monitor.connectionQuality
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        copiedDiagnostics = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            copiedDiagnostics = false
        }
    }

    // MARK: - Collapsible Open & Active Ports

    private var listeningPortsCount: Int {
        monitor.localPorts.reduce(0) { $0 + ($1.isListening ? 1 : 0) }
    }

    private var activeConnectionsCount: Int {
        monitor.localPorts.reduce(0) { $0 + ($1.isActiveConnection ? 1 : 0) }
    }

    private var filteredPorts: [LocalPortEntry] {
        switch portsFilter {
        case .listening:
            return monitor.localPorts.filter(\.isListening)
        case .active:
            return monitor.localPorts.filter(\.isActiveConnection)
        case .all:
            return monitor.localPorts
        }
    }

    private var collapsedPortsHint: String? {
        let listening = listeningPortsCount
        let active = activeConnectionsCount
        if listening == 0 && active == 0 {
            return monitor.isLoadingPorts ? "Scanning…" : nil
        }
        if listening > 0 && active > 0 {
            return "\(listening) open • \(active) active"
        }
        if listening > 0 {
            return "\(listening) open"
        }
        return "\(active) active"
    }

    private var portsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Button {
                    settings.isPortsExpanded.toggle()
                    if settings.isPortsExpanded {
                        monitor.refreshLocalPorts()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(settings.isPortsExpanded ? 90 : 0))
                        Text("Open & Active Ports")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Spacer()
                        if !settings.isPortsExpanded, let hint = collapsedPortsHint {
                            Text(hint)
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if settings.isPortsExpanded {
                    Button {
                        monitor.refreshLocalPorts()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .disabled(monitor.isLoadingPorts)
                    .help("Rescan local ports")

                    Button {
                        copyPortsReport()
                    } label: {
                        Image(systemName: copiedPorts ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(copiedPorts ? Color.green : Color.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Copy visible ports list")
                }
            }

            if settings.isPortsExpanded {
                portsDetailsCard
            }
        }
    }

    private var portsDetailsCard: some View {
        let items = filteredPorts
        let listHeight = min(max(CGFloat(items.count) * 34.0, 44.0), 168.0)

        return VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: $portsFilter) {
                Text("Open (\(listeningPortsCount))").tag(PortsFilter.listening)
                Text("Active (\(activeConnectionsCount))").tag(PortsFilter.active)
                Text("All (\(monitor.localPorts.count))").tag(PortsFilter.all)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            .onChange(of: portsFilter) { _ in
                Task { @MainActor in
                    onLayoutChange()
                }
            }

            if items.isEmpty {
                HStack {
                    Spacer()
                    Text(monitor.isLoadingPorts ? "Scanning local ports…" : emptyPortsMessage)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 10)
                    Spacer()
                }
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(items) { entry in
                            portRow(entry)
                        }
                    }
                    .padding(.vertical, 1)
                }
                .frame(height: listHeight)
            }

            if let message = monitor.portActionMessage {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
    }

    private var emptyPortsMessage: String {
        switch portsFilter {
        case .listening:
            return "No open listening ports"
        case .active:
            return "No active connections"
        case .all:
            return "No local sockets found"
        }
    }

    private func portRow(_ entry: LocalPortEntry) -> some View {
        let isSelfProcess = (entry.pid == currentProcessID)
        let isTerminating = monitor.terminatingPIDs.contains(entry.pid)
        let isConfirming = (confirmingPID == entry.pid)

        return HStack(alignment: .center, spacing: 6) {
            Text(entry.protocolType.rawValue)
                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 4.5)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill((entry.protocolType == .tcp ? Color.accentColor : Color.purple).opacity(0.16))
                )
                .foregroundStyle(entry.protocolType == .tcp ? Color.accentColor : Color.purple)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(":\(entry.localPort)")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    Text(entry.processName)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                if let remote = entry.remoteEndpoint {
                    Text("→ \(remote)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    Text(entry.bindScopeLabel)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if !isConfirming {
                Text("PID \(entry.pid)")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }

            if isTerminating {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: 18, height: 18)
            } else if isConfirming {
                Button {
                    let force = NSEvent.modifierFlags.contains(.option)
                    confirmResetTask?.cancel()
                    confirmingPID = nil
                    monitor.closeProcess(pid: entry.pid, processName: entry.processName, force: force)
                } label: {
                    Text("Close")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.red))
                }
                .buttonStyle(.plain)
                .help("Click to close \(entry.processName) (PID \(entry.pid)) • ⌥-click to force quit")
            } else {
                Button {
                    armCloseConfirmation(for: entry.pid)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(isSelfProcess ? Color.secondary.opacity(0.3) : Color.secondary.opacity(0.75))
                }
                .buttonStyle(.plain)
                .disabled(isSelfProcess)
                .help(isSelfProcess ? "Use Quit below to close NetAlive" : "Close \(entry.processName) (PID \(entry.pid))")
            }
        }
        .frame(minHeight: 28)
        .help(portTooltip(entry))
    }

    private func armCloseConfirmation(for pid: Int) {
        confirmingPID = pid
        confirmResetTask?.cancel()
        confirmResetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            if confirmingPID == pid {
                confirmingPID = nil
            }
        }
    }

    private func portTooltip(_ entry: LocalPortEntry) -> String {
        var parts = [
            "\(entry.protocolType.rawValue) \(entry.localAddress):\(entry.localPort)",
            "State: \(entry.state.label)",
            "Process: \(entry.processName) (PID \(entry.pid))"
        ]
        if let remote = entry.remoteEndpoint {
            parts.insert("Remote: \(remote)", at: 1)
        }
        return parts.joined(separator: "\n")
    }

    private func copyPortsReport() {
        let lines = filteredPorts.map { entry -> String in
            let endpoint = entry.remoteEndpoint.map { "\(entry.localAddress):\(entry.localPort) -> \($0)" }
                ?? "\(entry.localAddress):\(entry.localPort)"
            return "\(entry.protocolType.rawValue)\t\(endpoint)\t\(entry.state.label)\t\(entry.processName) (PID \(entry.pid))"
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        copiedPorts = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            copiedPorts = false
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
            return monitor.connectionQuality.isDegraded ? .orange : .accentColor
        case .checking:
            return .secondary
        case .limited:
            return .orange
        case .offline:
            return .red
        }
    }
}
