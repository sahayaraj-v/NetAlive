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

        settings.speedUnit = .bitsPerSecond
        settings.menuBarLayout = .inline
        settings.refreshInterval = .twoSeconds

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.speedUnit, .bitsPerSecond)
        XCTAssertEqual(reloaded.menuBarLayout, .inline)
        XCTAssertEqual(reloaded.refreshInterval, .twoSeconds)
    }

    func testConnectivitySnapshotSummary() {
        let wifi = ConnectivitySnapshot(status: .online, interfaceKind: .wifi, interfaceName: "en0", latencyMs: 18)
        XCTAssertTrue(wifi.status.isInternetAvailable)
        XCTAssertEqual(wifi.interfaceSummary, "Wi-Fi (en0)")

        let offline = ConnectivitySnapshot(status: .offline, interfaceKind: .none)
        XCTAssertFalse(offline.status.isInternetAvailable)
        XCTAssertEqual(offline.interfaceSummary, "Disconnected")
    }
}
