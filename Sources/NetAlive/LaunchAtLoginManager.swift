import Combine
import Foundation
import ServiceManagement

/// Manages the "Start at Login" preference using macOS 13+'s `SMAppService.mainApp`.
@MainActor
final class LaunchAtLoginManager: ObservableObject {
    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var requiresApproval: Bool = false
    @Published private(set) var errorMessage: String?

    init() {
        refreshStatus()
    }

    /// Synchronizes state with the system's Login Items registry.
    func refreshStatus() {
        let status = SMAppService.mainApp.status
        switch status {
        case .enabled:
            isEnabled = true
            requiresApproval = false
            errorMessage = nil
        case .requiresApproval:
            isEnabled = true
            requiresApproval = true
            errorMessage = "Approve this app in System Settings → General → Login Items."
        case .notRegistered:
            isEnabled = false
            requiresApproval = false
            errorMessage = nil
        case .notFound:
            isEnabled = false
            requiresApproval = false
            errorMessage = nil
        @unknown default:
            isEnabled = false
            requiresApproval = false
        }
    }

    /// Enables or disables automatic launch when the user logs into macOS.
    func setEnabled(_ enabled: Bool) {
        errorMessage = nil
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    try SMAppService.mainApp.unregister()
                }
            }
            refreshStatus()
        } catch {
            refreshStatus()
            errorMessage = "Could not update Start at Login (\(error.localizedDescription)). Run the packaged .app bundle from /Applications to register."
        }
    }

    /// Opens the macOS Login Items settings pane directly.
    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
