import Combine
import Foundation

/// Persistent user preferences backed by `UserDefaults`.
@MainActor
public final class AppSettings: ObservableObject {
    private enum Keys {
        static let speedUnit = "com.macnetworkwidget.speedUnit"
        static let menuBarLayout = "com.macnetworkwidget.menuBarLayout"
        static let refreshInterval = "com.macnetworkwidget.refreshInterval"
        static let isDiagnosticsExpanded = "com.macnetworkwidget.isDiagnosticsExpanded"
        static let isPortsExpanded = "com.macnetworkwidget.isPortsExpanded"
    }

    private let defaults: UserDefaults

    @Published public var speedUnit: SpeedUnit {
        didSet {
            defaults.set(speedUnit.rawValue, forKey: Keys.speedUnit)
        }
    }

    @Published public var menuBarLayout: MenuBarLayout {
        didSet {
            defaults.set(menuBarLayout.rawValue, forKey: Keys.menuBarLayout)
        }
    }

    @Published public var refreshInterval: RefreshInterval {
        didSet {
            defaults.set(refreshInterval.rawValue, forKey: Keys.refreshInterval)
        }
    }

    @Published public var isDiagnosticsExpanded: Bool {
        didSet {
            defaults.set(isDiagnosticsExpanded, forKey: Keys.isDiagnosticsExpanded)
        }
    }

    @Published public var isPortsExpanded: Bool {
        didSet {
            defaults.set(isPortsExpanded, forKey: Keys.isPortsExpanded)
        }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let rawUnit = defaults.string(forKey: Keys.speedUnit),
           let unit = SpeedUnit(rawValue: rawUnit) {
            self.speedUnit = unit
        } else {
            self.speedUnit = .bytesPerSecond
        }

        if let rawLayout = defaults.string(forKey: Keys.menuBarLayout),
           let layout = MenuBarLayout(rawValue: rawLayout) {
            self.menuBarLayout = layout
        } else {
            self.menuBarLayout = .stacked
        }

        let storedInterval = defaults.double(forKey: Keys.refreshInterval)
        if let interval = RefreshInterval(rawValue: storedInterval) {
            self.refreshInterval = interval
        } else {
            self.refreshInterval = .oneSecond
        }

        self.isDiagnosticsExpanded = defaults.bool(forKey: Keys.isDiagnosticsExpanded)
        self.isPortsExpanded = defaults.bool(forKey: Keys.isPortsExpanded)
    }
}
