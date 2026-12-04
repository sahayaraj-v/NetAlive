import AppKit
import Darwin
import Foundation

/// Outcome of attempting to terminate a local process.
enum ProcessTerminationResult: Sendable {
    case terminated
    case permissionDenied
    case notFound
    case failed(String)
}

/// Gracefully closes GUI apps via `NSRunningApplication.terminate()` and CLI/background
/// processes via `SIGTERM`, with optional `SIGKILL` / `forceTerminate()` when `force` is true.
enum ProcessTerminator {
    @MainActor
    static func terminate(pid: Int, force: Bool = false) -> ProcessTerminationResult {
        let currentPID = Int(ProcessInfo.processInfo.processIdentifier)
        guard pid > 0 else {
            return .failed("Invalid process ID.")
        }
        guard pid != currentPID else {
            return .failed("Use Quit to close MacNetworkWidget.")
        }

        let targetPID = pid_t(pid)

        if let runningApp = NSRunningApplication(processIdentifier: targetPID) {
            let sent = force ? runningApp.forceTerminate() : runningApp.terminate()
            if sent {
                return .terminated
            }
        }

        let signal: Int32 = force ? SIGKILL : SIGTERM
        if Darwin.kill(targetPID, signal) == 0 {
            return .terminated
        }

        let code = errno
        switch code {
        case EPERM:
            return .permissionDenied
        case ESRCH:
            return .notFound
        default:
            return .failed(String(cString: strerror(code)))
        }
    }
}
