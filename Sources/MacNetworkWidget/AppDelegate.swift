import AppKit
import NetworkWidgetCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var settings: AppSettings?
    private var launchAtLogin: LaunchAtLoginManager?
    private var monitor: NetworkMonitorService?
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure menu-bar-only behavior (no Dock icon) even when launched via `swift run`.
        NSApplication.shared.setActivationPolicy(.accessory)

        let settings = AppSettings()
        let launchAtLogin = LaunchAtLoginManager()
        let monitor = NetworkMonitorService(settings: settings)
        let statusBarController = StatusBarController(
            monitor: monitor,
            settings: settings,
            launchAtLogin: launchAtLogin
        )

        self.settings = settings
        self.launchAtLogin = launchAtLogin
        self.monitor = monitor
        self.statusBarController = statusBarController

        monitor.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor?.stop()
        statusBarController?.teardown()
    }
}
