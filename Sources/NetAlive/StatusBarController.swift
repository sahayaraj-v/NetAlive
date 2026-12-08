import AppKit
import Combine
import NetworkWidgetCore
import SwiftUI

/// Borderless floating panel that can become key without activating the whole application.
private final class FloatingMenuPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Owns the macOS menu bar `NSStatusItem`, pinned floating panel, and right-click context menu.
///
/// Uses a pinned `NSPanel` anchored below the menu bar rather than `NSPopover` so that:
/// 1. The top header can never be clipped above the menu bar on macOS Ventura–Tahoe.
/// 2. Changing menu bar settings (e.g. Stacked ↔ Inline) never causes the open panel to slide
///    sideways under the user's pointer.
@MainActor
final class StatusBarController: NSObject {
    private let monitor: NetworkMonitorService
    private let settings: AppSettings
    private let launchAtLogin: LaunchAtLoginManager

    private let statusItem: NSStatusItem
    private let statusBarView: StatusBarView
    private let panel: FloatingMenuPanel
    private let hostingController: NSHostingController<PopoverView>

    private var cancellables: Set<AnyCancellable> = []
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var portsRefreshTimer: Timer?
    private var pinnedTopY: CGFloat?

    init(
        monitor: NetworkMonitorService,
        settings: AppSettings,
        launchAtLogin: LaunchAtLoginManager
    ) {
        self.monitor = monitor
        self.settings = settings
        self.launchAtLogin = launchAtLogin

        let initialWidth = StatusBarView.fixedWidth(for: settings.menuBarLayout)
        self.statusItem = NSStatusBar.system.statusItem(withLength: initialWidth)
        self.statusBarView = StatusBarView(frame: NSRect(x: 0, y: 0, width: initialWidth, height: 22))

        let rootView = PopoverView(
            monitor: monitor,
            settings: settings,
            launchAtLogin: launchAtLogin,
            onQuit: {
                NSApplication.shared.terminate(nil)
            },
            onLayoutChange: {}
        )
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = []
        self.hostingController = hostingController

        let panel = FloatingMenuPanel(
            contentRect: NSRect(x: 0, y: 0, width: PopoverView.panelWidth, height: 390),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        self.panel = panel

        super.init()

        configureStatusItem()
        configurePanelContent()
        bindUpdates()
        refreshStatusBar()
    }

    func teardown() {
        closePanel()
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

    private func configurePanelContent() {
        hostingController.rootView = PopoverView(
            monitor: monitor,
            settings: settings,
            launchAtLogin: launchAtLogin,
            onQuit: {
                NSApplication.shared.terminate(nil)
            },
            onLayoutChange: { [weak self] in
                self?.resizeOpenPanelKeepingTopPinned()
            }
        )

        let visualEffect = NSVisualEffectView()
        visualEffect.material = .popover
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 14
        visualEffect.layer?.masksToBounds = true

        let hostedView = hostingController.view
        hostedView.translatesAutoresizingMaskIntoConstraints = false
        visualEffect.addSubview(hostedView)

        NSLayoutConstraint.activate([
            hostedView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            hostedView.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
            hostedView.topAnchor.constraint(equalTo: visualEffect.topAnchor),
            hostedView.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor)
        ])

        panel.contentView = visualEffect
    }

    private func bindUpdates() {
        let statusBarTriggers: [AnyPublisher<Void, Never>] = [
            monitor.$connectivity.map { _ in () }.eraseToAnyPublisher(),
            monitor.$connectionQuality.map { _ in () }.eraseToAnyPublisher(),
            monitor.$currentSpeed.map { _ in () }.eraseToAnyPublisher(),
            settings.$speedUnit.map { _ in () }.eraseToAnyPublisher(),
            settings.$menuBarLayout.map { _ in () }.eraseToAnyPublisher()
        ]
        Publishers.MergeMany(statusBarTriggers)
            .receive(on: RunLoop.main)
            .sink { [weak self] in
                self?.refreshStatusBar()
            }
            .store(in: &cancellables)

        // Whenever expandable sections or dynamic content change height while open,
        // resize cleanly downward while keeping the panel's top edge and horizontal position locked.
        let layoutTriggers: [AnyPublisher<Void, Never>] = [
            launchAtLogin.$errorMessage.map { _ in () }.eraseToAnyPublisher(),
            launchAtLogin.$requiresApproval.map { _ in () }.eraseToAnyPublisher(),
            settings.$isDiagnosticsExpanded.map { _ in () }.eraseToAnyPublisher(),
            settings.$isPortsExpanded.map { _ in () }.eraseToAnyPublisher(),
            monitor.$diagnostics.map { _ in () }.eraseToAnyPublisher(),
            monitor.$connectionQuality.map { _ in () }.eraseToAnyPublisher(),
            monitor.$localPorts.map { _ in () }.eraseToAnyPublisher(),
            monitor.$portActionMessage.map { _ in () }.eraseToAnyPublisher()
        ]
        Publishers.MergeMany(layoutTriggers)
            .receive(on: RunLoop.main)
            .sink { [weak self] in
                self?.resizeOpenPanelKeepingTopPinned()
            }
            .store(in: &cancellables)
    }

    private func refreshStatusBar() {
        let desiredWidth = statusBarView.update(
            connectivity: monitor.connectivity,
            quality: monitor.connectionQuality,
            speed: monitor.currentSpeed,
            unit: settings.speedUnit,
            layout: settings.menuBarLayout
        )

        if abs(statusItem.length - desiredWidth) > 0.5 {
            statusItem.length = desiredWidth
        }

        let down = SpeedFormatter.formatSpeed(
            bytesPerSecond: monitor.currentSpeed.downloadBytesPerSecond,
            unit: settings.speedUnit
        )
        let up = SpeedFormatter.formatSpeed(
            bytesPerSecond: monitor.currentSpeed.uploadBytesPerSecond,
            unit: settings.speedUnit
        )

        var tooltipLines = [
            "\(monitor.connectivity.status.displayTitle) • \(monitor.connectivity.interfaceSummary)",
            "↓ \(down)   ↑ \(up)"
        ]
        if monitor.connectivity.status == .online,
           monitor.connectionQuality.isDegraded,
           let reason = monitor.connectionQuality.reason {
            tooltipLines.append("⚠ \(monitor.connectionQuality.level.title): \(reason)")
        }
        statusItem.button?.toolTip = tooltipLines.joined(separator: "\n")
    }

    // MARK: - Panel Presentation

    @objc private func handleStatusItemClick(_ sender: Any?) {
        guard let event = NSApp.currentEvent else {
            togglePanel()
            return
        }

        if event.type == .rightMouseUp {
            closePanel()
            showContextMenu()
        } else {
            togglePanel()
        }
    }

    private func togglePanel() {
        if panel.isVisible {
            closePanel()
        } else {
            openPanel()
        }
    }

    private func openPanel() {
        guard let button = statusItem.button, let buttonWindow = button.window else { return }

        launchAtLogin.refreshStatus()
        monitor.refreshDiagnostics()
        monitor.refreshLocalPorts()

        let panelWidth = PopoverView.panelWidth
        let buttonFrameInWindow = button.convert(button.bounds, to: nil)
        let buttonFrameInScreen = buttonWindow.convertToScreen(buttonFrameInWindow)
        let screen = buttonWindow.screen ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        // Always anchor cleanly below the menu bar (visibleFrame.maxY is the bottom edge of the menu bar).
        let topY = min(buttonFrameInScreen.minY, visibleFrame.maxY) - 6
        let maxHeight = max(260, topY - (visibleFrame.minY + 8))
        let panelHeight = min(measuredPanelHeight(), maxHeight)
        let originY = topY - panelHeight

        let idealX = buttonFrameInScreen.midX - (panelWidth / 2.0)
        let minX = visibleFrame.minX + 8
        let maxX = visibleFrame.maxX - panelWidth - 8
        let originX = min(max(idealX, minX), max(minX, maxX))

        pinnedTopY = topY
        panel.setFrame(NSRect(x: originX, y: originY, width: panelWidth, height: panelHeight), display: true)
        panel.makeKeyAndOrderFront(nil)
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.statusItem.button?.highlight(self.panel.isVisible)
        }

        installDismissMonitors()
        startPortsRefreshTimer()
    }

    private func resizeOpenPanelKeepingTopPinned() {
        guard panel.isVisible, let topY = pinnedTopY else { return }

        let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        let visibleMinY = (screen?.visibleFrame.minY ?? 0) + 8
        let maxHeight = max(260, topY - visibleMinY)

        let panelWidth = PopoverView.panelWidth
        let newHeight = min(measuredPanelHeight(), maxHeight)
        let currentFrame = panel.frame
        let newOriginY = topY - newHeight

        guard abs(currentFrame.height - newHeight) > 0.5 else { return }
        panel.setFrame(
            NSRect(x: currentFrame.origin.x, y: newOriginY, width: panelWidth, height: newHeight),
            display: true
        )
    }

    private func measuredPanelHeight() -> CGFloat {
        hostingController.view.layoutSubtreeIfNeeded()
        let size = hostingController.sizeThatFits(
            in: CGSize(width: PopoverView.panelWidth, height: 1200)
        )
        return max(260, ceil(size.height))
    }

    private func startPortsRefreshTimer() {
        portsRefreshTimer?.invalidate()
        let timer = Timer(timeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.panel.isVisible, self.settings.isPortsExpanded else { return }
                self.monitor.refreshLocalPorts()
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        portsRefreshTimer = timer
    }

    private func closePanel() {
        portsRefreshTimer?.invalidate()
        portsRefreshTimer = nil
        removeDismissMonitors()
        pinnedTopY = nil
        panel.orderOut(nil)
        statusItem.button?.highlight(false)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                if self?.panel.isVisible == true {
                    self?.closePanel()
                }
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Escape key (keyCode 53) closes the dropdown panel.
            guard event.keyCode == 53 else { return event }
            return MainActor.assumeIsolated {
                if self?.panel.isVisible == true {
                    self?.closePanel()
                    return nil
                }
                return event
            }
        }
    }

    private func removeDismissMonitors() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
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
            title: "Quit NetAlive",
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
