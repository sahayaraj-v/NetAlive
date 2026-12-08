import Foundation
import XCTest
@testable import NetworkWidgetCore

final class NetworkWidgetCoreTests: XCTestCase {
    // MARK: - SpeedFormatter

    func testFormatSpeedBytesPerSecond() {
        XCTAssertEqual(SpeedFormatter.formatSpeed(bytesPerSecond: 0, unit: .bytesPerSecond), "0 B/s")
        XCTAssertEqual(SpeedFormatter.formatSpeed(bytesPerSecond: -42, unit: .bytesPerSecond), "0 B/s")
        XCTAssertEqual(SpeedFormatter.formatSpeed(bytesPerSecond: 512, unit: .bytesPerSecond), "512 B/s")
        XCTAssertEqual(SpeedFormatter.formatSpeed(bytesPerSecond: 1024, unit: .bytesPerSecond), "1.00 KB/s")
        XCTAssertEqual(SpeedFormatter.formatSpeed(bytesPerSecond: 15.5 * 1024, unit: .bytesPerSecond), "15.5 KB/s")
        XCTAssertEqual(SpeedFormatter.formatSpeed(bytesPerSecond: 250 * 1024, unit: .bytesPerSecond), "250 KB/s")
        XCTAssertEqual(SpeedFormatter.formatSpeed(bytesPerSecond: 2.5 * 1024 * 1024, unit: .bytesPerSecond), "2.50 MB/s")
        XCTAssertEqual(SpeedFormatter.formatSpeed(bytesPerSecond: 1.25 * 1024 * 1024 * 1024, unit: .bytesPerSecond), "1.25 GB/s")
    }

    func testFormatSpeedBitsPerSecond() {
        XCTAssertEqual(SpeedFormatter.formatSpeed(bytesPerSecond: 0, unit: .bitsPerSecond), "0 bps")
        XCTAssertEqual(SpeedFormatter.formatSpeed(bytesPerSecond: 0, unit: .bitsPerSecond, compact: true), "0 b/s")
        // 125_000 bytes/s == 1_000_000 bits/s == 1.00 Mbps
        XCTAssertEqual(SpeedFormatter.formatSpeed(bytesPerSecond: 125_000, unit: .bitsPerSecond), "1.00 Mbps")
        XCTAssertEqual(SpeedFormatter.formatSpeed(bytesPerSecond: 125_000, unit: .bitsPerSecond, compact: true), "1.00 Mb/s")
    }

    func testFormatTotalBytes() {
        XCTAssertEqual(SpeedFormatter.formatTotalBytes(0), "0 B")
        XCTAssertEqual(SpeedFormatter.formatTotalBytes(999), "999 B")
        XCTAssertEqual(SpeedFormatter.formatTotalBytes(1024), "1.00 KB")
        XCTAssertEqual(SpeedFormatter.formatTotalBytes(1024 * 1024 * 15), "15.0 MB")
        XCTAssertEqual(SpeedFormatter.formatTotalBytes(1024 * 1024 * 1024 * 2), "2.00 GB")
    }

    // MARK: - SpeedCalculator

    func testInterfaceFilteringExcludesLoopbackAndTunnels() {
        XCTAssertTrue(SpeedCalculator.shouldTrackInterface(named: "en0"))
        XCTAssertTrue(SpeedCalculator.shouldTrackInterface(named: "en5"))
        XCTAssertTrue(SpeedCalculator.shouldTrackInterface(named: "pdp_ip0"))

        XCTAssertFalse(SpeedCalculator.shouldTrackInterface(named: "lo0"))
        XCTAssertFalse(SpeedCalculator.shouldTrackInterface(named: "utun0"))
        XCTAssertFalse(SpeedCalculator.shouldTrackInterface(named: "utun3"))
        XCTAssertFalse(SpeedCalculator.shouldTrackInterface(named: "awdl0"))
        XCTAssertFalse(SpeedCalculator.shouldTrackInterface(named: "llw0"))
        XCTAssertFalse(SpeedCalculator.shouldTrackInterface(named: "anpi0"))
        XCTAssertFalse(SpeedCalculator.shouldTrackInterface(named: "bridge100"))
    }

    func testCounterDeltaHandles32BitWrapAround() {
        XCTAssertEqual(SpeedCalculator.counterDelta(from: 100, to: 350), 250)
        XCTAssertEqual(SpeedCalculator.counterDelta(from: 500, to: 500), 0)
        // Wraps past UInt32.max
        XCTAssertEqual(SpeedCalculator.counterDelta(from: UInt32.max - 100, to: 400), 501)
    }

    func testSpeedCalculatorComputesRatesAndTotals() {
        let calc = SpeedCalculator()

        // First sample seeds baseline.
        let s0 = calc.record(
            counters: [
                InterfaceByteCounters(interfaceName: "en0", bytesIn: 1_000, bytesOut: 500),
                InterfaceByteCounters(interfaceName: "utun0", bytesIn: 9_999, bytesOut: 9_999)
            ],
            at: 10.0
        )
        XCTAssertEqual(s0.downloadBytesPerSecond, 0)
        XCTAssertEqual(s0.uploadBytesPerSecond, 0)

        // 2 seconds later: +20_000 in, +5_000 out on en0; utun0 should be ignored.
        let s1 = calc.record(
            counters: [
                InterfaceByteCounters(interfaceName: "en0", bytesIn: 21_000, bytesOut: 5_500),
                InterfaceByteCounters(interfaceName: "utun0", bytesIn: 50_000, bytesOut: 50_000)
            ],
            at: 12.0
        )
        XCTAssertEqual(s1.downloadBytesPerSecond, 10_000, accuracy: 0.001)
        XCTAssertEqual(s1.uploadBytesPerSecond, 2_500, accuracy: 0.001)
        XCTAssertEqual(calc.totalDownloadedBytes, 20_000)
        XCTAssertEqual(calc.totalUploadedBytes, 5_000)
    }

    func testNewlyAppearedInterfaceDoesNotSpike() {
        let calc = SpeedCalculator()
        _ = calc.record(
            counters: [InterfaceByteCounters(interfaceName: "en0", bytesIn: 1_000, bytesOut: 1_000)],
            at: 1.0
        )

        // en5 suddenly appears with huge existing counter value.
        let sample = calc.record(
            counters: [
                InterfaceByteCounters(interfaceName: "en0", bytesIn: 2_000, bytesOut: 1_500),
                InterfaceByteCounters(interfaceName: "en5", bytesIn: 99_000_000, bytesOut: 88_000_000)
            ],
            at: 2.0
        )
        XCTAssertEqual(sample.downloadBytesPerSecond, 1_000, accuracy: 0.001)
        XCTAssertEqual(sample.uploadBytesPerSecond, 500, accuracy: 0.001)
    }

    func testSleepWakeGapResetsBaselineWithoutSpike() {
        let calc = SpeedCalculator(maxValidInterval: 30.0)
        _ = calc.record(
            counters: [InterfaceByteCounters(interfaceName: "en0", bytesIn: 1_000, bytesOut: 1_000)],
            at: 100.0
        )

        // 120 seconds later (simulating sleep/wake): should emit zero and re-seed baseline.
        let afterWake = calc.record(
            counters: [InterfaceByteCounters(interfaceName: "en0", bytesIn: 500_000, bytesOut: 250_000)],
            at: 220.0
        )
        XCTAssertEqual(afterWake.downloadBytesPerSecond, 0)
        XCTAssertEqual(afterWake.uploadBytesPerSecond, 0)
        XCTAssertEqual(calc.totalDownloadedBytes, 0)

        // Next 1-second tick should compute normally from the re-seeded baseline.
        let next = calc.record(
            counters: [InterfaceByteCounters(interfaceName: "en0", bytesIn: 502_000, bytesOut: 251_000)],
            at: 221.0
        )
        XCTAssertEqual(next.downloadBytesPerSecond, 2_000, accuracy: 0.001)
        XCTAssertEqual(next.uploadBytesPerSecond, 1_000, accuracy: 0.001)
    }

    func testResetTotalsPreservesRateBaseline() {
        let calc = SpeedCalculator()
        _ = calc.record(counters: [InterfaceByteCounters(interfaceName: "en0", bytesIn: 1_000, bytesOut: 1_000)], at: 1.0)
        _ = calc.record(counters: [InterfaceByteCounters(interfaceName: "en0", bytesIn: 4_000, bytesOut: 2_000)], at: 2.0)
        XCTAssertEqual(calc.totalDownloadedBytes, 3_000)

        calc.resetTotals()
        XCTAssertEqual(calc.totalDownloadedBytes, 0)
        XCTAssertEqual(calc.totalUploadedBytes, 0)

        let next = calc.record(counters: [InterfaceByteCounters(interfaceName: "en0", bytesIn: 6_000, bytesOut: 3_000)], at: 3.0)
        XCTAssertEqual(next.downloadBytesPerSecond, 2_000, accuracy: 0.001)
        XCTAssertEqual(calc.totalDownloadedBytes, 2_000)
    }

    // MARK: - SpeedHistory

    func testSpeedHistoryRespectsCapacityAndPeak() {
        var history = SpeedHistory(capacity: 3)
        XCTAssertEqual(history.peakBytesPerSecond(minimumScale: 1024), 1024)

        history.append(SpeedSample(downloadBytesPerSecond: 10_000, uploadBytesPerSecond: 1_000))
        history.append(SpeedSample(downloadBytesPerSecond: 2_000, uploadBytesPerSecond: 500))
        history.append(SpeedSample(downloadBytesPerSecond: 3_000, uploadBytesPerSecond: 500))
        XCTAssertEqual(history.samples.count, 3)
        XCTAssertEqual(history.peakBytesPerSecond(), 10_000)

        // Appending a 4th evicts the 10_000 sample.
        history.append(SpeedSample(downloadBytesPerSecond: 4_000, uploadBytesPerSecond: 5_000))
        XCTAssertEqual(history.samples.count, 3)
        XCTAssertEqual(history.peakBytesPerSecond(), 5_000)
    }

    // MARK: - AppSettings & Models

    @MainActor
    func testAppSettingsPersistsPreferences() {
        let suiteName = "com.macnetworkwidget.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.speedUnit, .bytesPerSecond)
        XCTAssertEqual(settings.menuBarLayout, .stacked)
        XCTAssertEqual(settings.refreshInterval, .oneSecond)
        XCTAssertFalse(settings.isDiagnosticsExpanded)

        settings.speedUnit = .bitsPerSecond
        settings.menuBarLayout = .inline
        settings.refreshInterval = .twoSeconds
        settings.isDiagnosticsExpanded = true

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.speedUnit, .bitsPerSecond)
        XCTAssertEqual(reloaded.menuBarLayout, .inline)
        XCTAssertEqual(reloaded.refreshInterval, .twoSeconds)
        XCTAssertTrue(reloaded.isDiagnosticsExpanded)
    }

    func testConnectivitySnapshotSummary() {
        let wifi = ConnectivitySnapshot(status: .online, interfaceKind: .wifi, interfaceName: "en0", latencyMs: 18)
        XCTAssertTrue(wifi.status.isInternetAvailable)
        XCTAssertEqual(wifi.interfaceSummary, "Wi-Fi (en0)")

        let offline = ConnectivitySnapshot(status: .offline, interfaceKind: .none)
        XCTAssertFalse(offline.status.isInternetAvailable)
        XCTAssertEqual(offline.interfaceSummary, "Disconnected")
    }

    // MARK: - SignalStrength & Diagnostics

    func testSignalStrengthScoringAndSNR() {
        XCTAssertNil(SignalStrength(rssi: 0))
        XCTAssertNil(SignalStrength(rssi: 10))

        let excellent = SignalStrength(rssi: -48, noise: -92)
        XCTAssertEqual(excellent?.bars, 4)
        XCTAssertEqual(excellent?.quality, .excellent)
        XCTAssertEqual(excellent?.percentage, 100)
        XCTAssertEqual(excellent?.snr, 44)

        let good = SignalStrength(rssi: -60, noise: -90)
        XCTAssertEqual(good?.bars, 3)
        XCTAssertEqual(good?.quality, .good)
        XCTAssertEqual(good?.percentage, 80)
        XCTAssertEqual(good?.snr, 30)

        let fair = SignalStrength(rssi: -72, noise: 0)
        XCTAssertEqual(fair?.bars, 2)
        XCTAssertEqual(fair?.quality, .fair)
        XCTAssertEqual(fair?.percentage, 56)
        XCTAssertNil(fair?.snr)

        let weak = SignalStrength(rssi: -85)
        XCTAssertEqual(weak?.bars, 1)
        XCTAssertEqual(weak?.quality, .weak)
        XCTAssertEqual(weak?.percentage, 30)
    }

    func testWiFiAndConnectionDiagnosticsFormatting() {
        let signal = SignalStrength(rssi: -54, noise: -91)
        let wifi = WiFiDiagnostics(
            ssid: "Office-5G",
            signal: signal,
            transmitRateMbps: 1200,
            channelNumber: 36,
            channelBand: "5 GHz",
            channelWidth: "80 MHz",
            phyMode: "Wi-Fi 6 (802.11ax)",
            security: "WPA3 Personal"
        )
        XCTAssertEqual(wifi.channelSummary, "Ch 36 (5 GHz, 80 MHz)")
        XCTAssertEqual(wifi.formattedTransmitRate, "1.2 Gbps")

        let diag = ConnectionDiagnostics(
            ipv4Address: "192.168.1.42",
            routerAddress: "192.168.1.1",
            dnsServers: ["1.1.1.1", "8.8.8.8"],
            supportsIPv4: true,
            supportsIPv6: false,
            isExpensive: false,
            isConstrained: false,
            isVPNActive: true,
            wifi: wifi
        )
        let connectivity = ConnectivitySnapshot(
            status: .online,
            interfaceKind: .wifi,
            interfaceName: "en0",
            latencyMs: 14
        )
        let report = diag.plainTextReport(connectivity: connectivity)
        XCTAssertTrue(report.contains("Wi-Fi Network: Office-5G"))
        XCTAssertTrue(report.contains("Signal: -54 dBm (Excellent, 92%)"))
        XCTAssertTrue(report.contains("Link Speed: 1.2 Gbps"))
        XCTAssertTrue(report.contains("Channel: Ch 36 (5 GHz, 80 MHz)"))
        XCTAssertTrue(report.contains("IPv4: 192.168.1.42"))
        XCTAssertTrue(report.contains("Router: 192.168.1.1"))
        XCTAssertTrue(report.contains("DNS: 1.1.1.1, 8.8.8.8"))
        XCTAssertTrue(report.contains("Flags: VPN"))
    }

    // MARK: - LsofPortParser

    func testLsofPortParserHandlesListeningActiveIPv6UDPAndEscapes() {
        let sampleOutput = """
        p101
        cControl\\x20Center
        f10
        PTCP
        n*:5000
        TST=LISTEN
        f11
        PTCP
        n*:5000
        TST=LISTEN
        p202
        cnode
        f20
        PTCP
        n[::1]:3000
        TST=LISTEN
        f21
        PTCP
        n192.168.1.42:54120->142.250.190.14:443
        TST=ESTABLISHED
        p303
        cmDNSResponder
        f30
        PUDP
        n*:5353
        f31
        PUDP
        n*:*
        """

        let parsed = LsofPortParser.parse(sampleOutput)
        // Expect 4 unique valid entries (*:* ignored, duplicate Control Center :5000 deduped).
        XCTAssertEqual(parsed.count, 4)

        // Listening ports come first sorted ascending by port: 3000, 5000, 5353.
        XCTAssertEqual(parsed[0].localPort, 3000)
        XCTAssertEqual(parsed[0].localAddress, "::1")
        XCTAssertEqual(parsed[0].bindScopeLabel, "Localhost")
        XCTAssertEqual(parsed[0].processName, "node")
        XCTAssertTrue(parsed[0].isListening)

        XCTAssertEqual(parsed[1].localPort, 5000)
        XCTAssertEqual(parsed[1].processName, "Control Center")
        XCTAssertEqual(parsed[1].bindScopeLabel, "All interfaces")
        XCTAssertTrue(parsed[1].isListening)

        XCTAssertEqual(parsed[2].localPort, 5353)
        XCTAssertEqual(parsed[2].protocolType, .udp)
        XCTAssertTrue(parsed[2].isListening)

        // Active established TCP connection comes after listening ports.
        XCTAssertEqual(parsed[3].localPort, 54120)
        XCTAssertEqual(parsed[3].remoteEndpoint, "142.250.190.14:443")
        XCTAssertEqual(parsed[3].state, .established)
        XCTAssertTrue(parsed[3].isActiveConnection)
        XCTAssertFalse(parsed[3].isListening)
    }

    @MainActor
    func testAppSettingsPersistsPortsExpanded() {
        let suiteName = "com.macnetworkwidget.tests.ports.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertFalse(settings.isPortsExpanded)

        settings.isPortsExpanded = true
        let reloaded = AppSettings(defaults: defaults)
        XCTAssertTrue(reloaded.isPortsExpanded)
    }

    // MARK: - ProbeHistoryTracker & ConnectionQuality

    func testProbeHistoryTrackerEvaluatesStableConnection() {
        var tracker = ProbeHistoryTracker(capacity: 6)
        tracker.record(isReachable: true, latencyMs: 18)
        tracker.record(isReachable: true, latencyMs: 22)
        tracker.record(isReachable: true, latencyMs: 20)

        let wifi = WiFiDiagnostics(
            ssid: "Studio-5G",
            signal: SignalStrength(rssi: -52, noise: -92),
            transmitRateMbps: 866
        )
        let quality = tracker.evaluate(status: .online, latestLatencyMs: 20, wifi: wifi)
        XCTAssertEqual(quality.level, .good)
        XCTAssertFalse(quality.isDegraded)
        XCTAssertNil(quality.reason)
        XCTAssertEqual(quality.jitterMs, 3)
        XCTAssertEqual(quality.probeLossPercent, 0)
    }

    func testProbeHistoryTrackerFlagsUnstableOnDropsAndHighJitter() {
        var dropTracker = ProbeHistoryTracker(capacity: 5)
        dropTracker.record(isReachable: true, latencyMs: 25)
        dropTracker.record(isReachable: false, latencyMs: nil)
        dropTracker.record(isReachable: true, latencyMs: 30)

        let dropped = dropTracker.evaluate(status: .online, latestLatencyMs: 30, wifi: nil)
        XCTAssertEqual(dropped.level, .unstable)
        XCTAssertTrue(dropped.isDegraded)
        XCTAssertEqual(dropped.probeLossPercent, 33)
        XCTAssertTrue(dropped.reason?.contains("Intermittent drops") == true)

        var jitterTracker = ProbeHistoryTracker(capacity: 5)
        jitterTracker.record(isReachable: true, latencyMs: 20)
        jitterTracker.record(isReachable: true, latencyMs: 260)
        jitterTracker.record(isReachable: true, latencyMs: 35)

        let jittery = jitterTracker.evaluate(status: .online, latestLatencyMs: 35, wifi: nil)
        XCTAssertEqual(jittery.level, .unstable)
        XCTAssertTrue(jittery.reason?.contains("jitter") == true)
    }

    func testProbeHistoryTrackerFlagsSlowOnLowWiFiRateHighLatencyOrWeakSignal() {
        var tracker = ProbeHistoryTracker(capacity: 5)
        tracker.record(isReachable: true, latencyMs: 40)
        tracker.record(isReachable: true, latencyMs: 45)

        let lowLinkWiFi = WiFiDiagnostics(
            ssid: "FarCorner-2G",
            signal: SignalStrength(rssi: -72, noise: -90),
            transmitRateMbps: 11
        )
        let slowLink = tracker.evaluate(status: .online, latestLatencyMs: 45, wifi: lowLinkWiFi)
        XCTAssertEqual(slowLink.level, .slow)
        XCTAssertTrue(slowLink.reason?.contains("11 Mbps") == true)

        let highLatency = tracker.evaluate(status: .online, latestLatencyMs: 480, wifi: nil)
        XCTAssertEqual(highLatency.level, .slow)
        XCTAssertTrue(highLatency.reason?.contains("480 ms") == true)

        let weakSignalWiFi = WiFiDiagnostics(
            ssid: "Basement",
            signal: SignalStrength(rssi: -84, noise: -90),
            transmitRateMbps: 72
        )
        let weakSignal = tracker.evaluate(status: .online, latestLatencyMs: 50, wifi: weakSignalWiFi)
        XCTAssertEqual(weakSignal.level, .slow)
        XCTAssertTrue(weakSignal.reason?.contains("-84 dBm") == true)

        tracker.reset()
        XCTAssertTrue(tracker.samples.isEmpty)
    }
}
