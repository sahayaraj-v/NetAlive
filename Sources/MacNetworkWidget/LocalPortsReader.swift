import Foundation
import NetworkWidgetCore

/// Inspects open (listening) and active local TCP/UDP sockets using macOS's built-in `/usr/sbin/lsof`.
enum LocalPortsReader {
    static func readPorts() -> [LocalPortEntry] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-nP", "-i", "-F", "pcfnPT"]

        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return []
        }

        // Close the parent's write end so readDataToEndOfFile receives EOF once lsof exits.
        stdoutPipe.fileHandleForWriting.closeFile()
        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard let output = String(data: data, encoding: .utf8), !output.isEmpty else {
            return []
        }

        return LsofPortParser.parse(output)
    }
}
