import Combine
import Foundation
import Network
import NetworkWidgetCore

/// Coordinates real-time network path observation, active internet probes,
/// connection diagnostics (Wi-Fi/IP/DNS), and throughput sampling.
@MainActor
final class NetworkMonitorService: ObservableObject {
    @Published private(set) var connectivity: ConnectivitySnapshot = ConnectivitySnapshot(status: .checking)
    @Published private(set) var connectionQuality: ConnectionQualityAssessment = .good
    @Published private(set) var diagnostics: ConnectionDiagnostics = .empty
    @Published private(set) var localPorts: [LocalPortEntry] = []
    @Published private(set) var isLoadingPorts: Bool = false
    @Published private(set) var terminatingPIDs: Set<Int> = []
    @Published private(set) var portActionMessage: String?
    @Published private(set) var currentSpeed: SpeedSample = .zero
    @Published private(set) var history: SpeedHistory = SpeedHistory(capacity: 60)
    @Published private(set) var totalDownloadedBytes: UInt64 = 0
    @Published private(set) var totalUploadedBytes: UInt64 = 0

    private let settings: AppSettings
    private let speedCalculator = SpeedCalculator()
    private var probeTracker = ProbeHistoryTracker(capacity: 8)
    private let probe = InternetProbe()
    private let pathMonitor = NWPathMonitor()
    private let pathQueue = DispatchQueue(label: "com.netalive.pathmonitor", qos: .utility)
    private let diagnosticsQueue = DispatchQueue(label: "com.netalive.diagnostics", qos: .utility)
    private let portsQueue = DispatchQueue(label: "com.netalive.ports", qos: .utility)

    private var speedTimer: Timer?
    private var probeLoopTask: Task<Void, Never>?
    private var immediateProbeTask: Task<Void, Never>?
    private var portMessageClearTask: Task<Void, Never>?
    private var settingsCancellable: AnyCancellable?
    private var hasSatisfiedPath: Bool = false
    private var latestPathAttributes: ConnectionDiagnosticsReader.PathAttributes = .disconnected
    private var lastDiagnosticsRefresh: TimeInterval = 0

    init(settings: AppSettings) {
        self.settings = settings
    }

    func start() {
        // Seed the speed calculator baseline immediately.
        _ = speedCalculator.record(
            counters: InterfaceCounterReader.readCounters(),
            at: ProcessInfo.processInfo.systemUptime
        )

        startPathMonitor()
        scheduleSpeedTimer(interval: settings.refreshInterval.rawValue)
        startPeriodicProbeLoop()

        settingsCancellable = settings.$refreshInterval
            .removeDuplicates()
            .sink { [weak self] newInterval in
                self?.scheduleSpeedTimer(interval: newInterval.rawValue)
            }
    }

    func stop() {
        speedTimer?.invalidate()
        speedTimer = nil
        probeLoopTask?.cancel()
        probeLoopTask = nil
        immediateProbeTask?.cancel()
        immediateProbeTask = nil
        portMessageClearTask?.cancel()
        portMessageClearTask = nil
        settingsCancellable?.cancel()
        settingsCancellable = nil
        pathMonitor.cancel()
    }

    /// Triggers an immediate internet reachability probe and refreshes diagnostics.
    func checkInternetNow() {
        refreshDiagnostics()

        guard hasSatisfiedPath else {
            connectivity.status = .offline
            connectivity.latencyMs = nil
            connectivity.lastChecked = Date()
            return
        }

        immediateProbeTask?.cancel()
        immediateProbeTask = Task { [weak self] in
            await self?.runInternetProbe(showCheckingState: true)
        }
    }

    /// Refreshes Wi-Fi signal strength, IP addresses, router, and DNS diagnostics off the main thread.
    func refreshDiagnostics() {
        let attributes = latestPathAttributes
        lastDiagnosticsRefresh = ProcessInfo.processInfo.systemUptime

        diagnosticsQueue.async { [weak self] in
            let snapshot = ConnectionDiagnosticsReader.read(attributes: attributes)
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.diagnostics != snapshot {
                    self.diagnostics = snapshot
                }
                self.recomputeConnectionQuality()
            }
        }
    }

    /// Scans open (listening) and active local TCP/UDP ports off the main thread.
    func refreshLocalPorts() {
        guard !isLoadingPorts else { return }
        isLoadingPorts = true

        portsQueue.async { [weak self] in
            let entries = LocalPortsReader.readPorts()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isLoadingPorts = false
                if self.localPorts != entries {
                    self.localPorts = entries
                }
            }
        }
    }

    /// Attempts to close the application or background process owning a local port.
    func closeProcess(pid: Int, processName: String, force: Bool = false) {
        guard !terminatingPIDs.contains(pid) else { return }

        portMessageClearTask?.cancel()
        portActionMessage = nil
        terminatingPIDs.insert(pid)

        let result = ProcessTerminator.terminate(pid: pid, force: force)
        switch result {
        case .terminated, .notFound:
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard let self else { return }
                self.terminatingPIDs.remove(pid)
                self.refreshLocalPorts()

                // Follow-up refresh for GUI apps that take a moment longer to release sockets.
                try? await Task.sleep(nanoseconds: 900_000_000)
                self.refreshLocalPorts()
            }
        case .permissionDenied:
            terminatingPIDs.remove(pid)
            showTemporaryPortMessage("Permission denied closing \(processName) (PID \(pid)).")
        case .failed(let reason):
            terminatingPIDs.remove(pid)
            showTemporaryPortMessage("Could not close \(processName): \(reason)")
        }
    }

    private func showTemporaryPortMessage(_ message: String) {
        portActionMessage = message
        portMessageClearTask?.cancel()
        portMessageClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.portActionMessage = nil
        }
    }

    /// Resets session upload/download cumulative totals and clears history graph.
    func resetSessionTotals() {
        speedCalculator.resetTotals()
        totalDownloadedBytes = 0
        totalUploadedBytes = 0
        history.clear()
    }

    // MARK: - Private

    private func startPathMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let isSatisfied = (path.status == .satisfied)
            let attributes = Self.extractPathAttributes(from: path)

            Task { @MainActor [weak self] in
                self?.handlePathUpdate(isSatisfied: isSatisfied, attributes: attributes)
            }
        }
        pathMonitor.start(queue: pathQueue)
    }

    private func handlePathUpdate(
        isSatisfied: Bool,
        attributes: ConnectionDiagnosticsReader.PathAttributes
    ) {
        let wasSatisfied = hasSatisfiedPath
        let interfaceChanged = (connectivity.interfaceName != attributes.interfaceName)
            || (connectivity.interfaceKind != attributes.interfaceKind)

        hasSatisfiedPath = isSatisfied
        latestPathAttributes = attributes

        connectivity.interfaceKind = attributes.interfaceKind
        connectivity.interfaceName = attributes.interfaceName

        if !isSatisfied || interfaceChanged {
            probeTracker.reset()
        }

        refreshDiagnostics()

        if !isSatisfied {
            immediateProbeTask?.cancel()
            connectivity.status = .offline
            connectivity.latencyMs = nil
            connectivity.lastChecked = Date()
            recomputeConnectionQuality()
            return
        }

        if !wasSatisfied || connectivity.status == .offline {
            connectivity.status = .checking
            recomputeConnectionQuality()
        }

        immediateProbeTask?.cancel()
        immediateProbeTask = Task { [weak self] in
            await self?.runInternetProbe(showCheckingState: false)
        }
    }

    private func startPeriodicProbeLoop() {
        probeLoopTask?.cancel()
        probeLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                let isOnline = self?.connectivity.status == .online
                let isDegraded = self?.connectionQuality.isDegraded == true
                let delaySeconds: UInt64
                if !isOnline {
                    delaySeconds = 5
                } else if isDegraded {
                    delaySeconds = 6
                } else {
                    delaySeconds = 15
                }
                try? await Task.sleep(nanoseconds: delaySeconds * 1_000_000_000)
                if Task.isCancelled { break }
                guard let self else { return }
                if self.hasSatisfiedPath {
                    await self.runInternetProbe(showCheckingState: false)
                }
            }
        }
    }

    private func runInternetProbe(showCheckingState: Bool) async {
        if showCheckingState {
            connectivity.status = .checking
        }

        let result = await probe.checkReachability()
        guard !Task.isCancelled else { return }

        // Ensure network path did not disappear while the probe was in flight.
        guard hasSatisfiedPath else {
            connectivity.status = .offline
            connectivity.latencyMs = nil
            connectivity.lastChecked = Date()
            probeTracker.reset()
            recomputeConnectionQuality()
            return
        }

        probeTracker.record(isReachable: result.isReachable, latencyMs: result.latencyMs)
        connectivity.status = result.isReachable ? .online : .limited
        connectivity.latencyMs = result.latencyMs
        connectivity.lastChecked = Date()
        recomputeConnectionQuality()
    }

    private func recomputeConnectionQuality() {
        let evaluated = probeTracker.evaluate(
            status: connectivity.status,
            latestLatencyMs: connectivity.latencyMs,
            wifi: diagnostics.wifi
        )
        if connectionQuality != evaluated {
            connectionQuality = evaluated
        }
    }

    private func scheduleSpeedTimer(interval: TimeInterval) {
        speedTimer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sampleSpeed()
            }
        }
        timer.tolerance = min(0.15, interval * 0.1)
        RunLoop.main.add(timer, forMode: .common)
        speedTimer = timer
    }

    private func sampleSpeed() {
        let counters = InterfaceCounterReader.readCounters()
        let now = ProcessInfo.processInfo.systemUptime
        let sample = speedCalculator.record(counters: counters, at: now)

        currentSpeed = sample
        totalDownloadedBytes = speedCalculator.totalDownloadedBytes
        totalUploadedBytes = speedCalculator.totalUploadedBytes
        history.append(sample)

        // Periodically refresh Wi-Fi signal strength and link diagnostics (every ~3 seconds).
        if now - lastDiagnosticsRefresh >= 3.0 {
            refreshDiagnostics()
        }
    }

    private nonisolated static func extractPathAttributes(
        from path: NWPath
    ) -> ConnectionDiagnosticsReader.PathAttributes {
        guard path.status == .satisfied else {
            return .disconnected
        }

        let kind: NetworkInterfaceKind
        let interfaceName: String?

        if path.usesInterfaceType(.wifi) {
            kind = .wifi
            interfaceName = path.availableInterfaces.first(where: { $0.type == .wifi })?.name
        } else if path.usesInterfaceType(.wiredEthernet) {
            kind = .ethernet
            interfaceName = path.availableInterfaces.first(where: { $0.type == .wiredEthernet })?.name
        } else if path.usesInterfaceType(.cellular) {
            kind = .cellular
            interfaceName = path.availableInterfaces.first(where: { $0.type == .cellular })?.name
        } else {
            kind = .other
            interfaceName = path.availableInterfaces.first?.name
        }

        return ConnectionDiagnosticsReader.PathAttributes(
            interfaceKind: kind,
            interfaceName: interfaceName,
            supportsIPv4: path.supportsIPv4,
            supportsIPv6: path.supportsIPv6,
            isExpensive: path.isExpensive,
            isConstrained: path.isConstrained
        )
    }
}
