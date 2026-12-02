import AppKit
import Combine
import NetworkWidgetCore
import SwiftUI

/// Owns the macOS menu bar `NSStatusItem`, popover presentation, and right-click context menu.
@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let monitor: NetworkMonitorService
    private let settings: AppSettings
    private let launchAtLogin: LaunchAtLoginManager

    private let statusItem: NSStatusItem
    private let statusBarView: StatusBarView
    private let popover: NSPopover
    private var cancellables: Set<AnyCancellable> = []
    private var globalClickMonitor: Any?

    init(
        monitor: NetworkMonitorService,
        settings: AppSettings,
        launchAtLogin: LaunchAtLoginManager
    ) {
        self.monitor = monitor
        self.settings = settings
        self.launchAtLogin = launchAtLogin

        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.statusBarView = StatusBarView(frame: NSRect(x: 0, y: 0, width: 76, height: 22))
        self.popover = NSPopover()

        super.init()

        configureStatusItem()
        configurePopover()
        bindUpdates()
        refreshStatusBar()
    }

    func teardown() {
        removeGlobalClickMonitor()
        cancellables.removeAll()
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    // MARK: - Configuration

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }

        statusBarView.frame = button.bounds
        statusBarView.autoresizingMask = [.width, .height]
        button.addSubview(statusBarView)

        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        let rootView = PopoverView(
            monitor: monitor,
            settings: settings,
            launchAtLogin: launchAtLogin,
            onQuit: {
                NSApplication.shared.terminate(nil)
            }
        )
        popover.contentViewController = NSHostingController(rootView: rootView)
    }

    private func bindUpdates() {
        Publishers.CombineLatest4(
            monitor.$connectivity,
            monitor.$currentSpeed,
            settings.$speedUnit,
            settings.$menuBarLayout
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            self?.refreshStatusBar()
        }
        .store(in: &cancellables)
    }

    private func refreshStatusBar() {
        let desiredWidth = statusBarView.update(
            connectivity: monitor.connectivity,
            speed: monitor.currentSpeed,
            unit: settings.speedUnit,
            layout: settings.menuBarLayout
        )
        statusItem.length = desiredWidth

        let down = SpeedFormatter.formatSpeed(
            bytesPerSecond: monitor.currentSpeed.downloadBytesPerSecond,
            unit: settings.speedUnit
        )
        let up = SpeedFormatter.formatSpeed(
            bytesPerSecond: monitor.currentSpeed.uploadBytesPerSecond,
            unit: settings.speedUnit
        )
        statusItem.button?.toolTip = "\(monitor.connectivity.status.displayTitle) • \(monitor.connectivity.interfaceSummary)\n↓ \(down)   ↑ \(up)"
    }

    // MARK: - Actions

    @objc private func handleStatusItemClick(_ sender: Any?) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }

        if event.type == .rightMouseUp {
            closePopover()
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            openPopover()
        }
    }

    private func openPopover() {
        guard let button = statusItem.button else { return }
        launchAtLogin.refreshStatus()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        installGlobalClickMonitor()
    }

    private func closePopover() {
        popover.performClose(nil)
        removeGlobalClickMonitor()
    }

    func popoverDidClose(_ notification: Notification) {
        removeGlobalClickMonitor()
    }

    private func installGlobalClickMonitor() {
        removeGlobalClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                if self?.popover.isShown == true {
                    self?.closePopover()
                }
            }
        }
    }

    private func removeGlobalClickMonitor() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    // MARK: - Right-Click Context Menu

    private func showContextMenu() {
        guard let button = statusItem.button else { return }
        launchAtLogin.refreshStatus()

        let menu = NSMenu()

        let statusTitle = "\(monitor.connectivity.status.displayTitle) — \(monitor.connectivity.interfaceSummary)"
        let statusEntry = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusEntry.isEnabled = false
        menu.addItem(statusEntry)

        menu.addItem(.separator())

        let loginItem = NSMenuItem(
            title: "Start at Login",
            action: #selector(toggleStartAtLoginFromMenu),
            keyEquivalent: ""
        )
        loginItem.target = self
        loginItem.state = launchAtLogin.isEnabled ? .on : .off
        menu.addItem(loginItem)

        let checkItem = NSMenuItem(
            title: "Check Connection Now",
            action: #selector(checkConnectionFromMenu),
            keyEquivalent: "r"
        )
        checkItem.target = self
        menu.addItem(checkItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit MacNetworkWidget",
            action: #selector(quitFromMenu),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func toggleStartAtLoginFromMenu() {
        launchAtLogin.setEnabled(!launchAtLogin.isEnabled)
    }

    @objc private func checkConnectionFromMenu() {
        monitor.checkInternetNow()
    }

    @objc private func quitFromMenu() {
        NSApplication.shared.terminate(nil)
    }
}
