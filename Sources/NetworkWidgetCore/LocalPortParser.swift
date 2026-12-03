import Foundation

/// Transport protocol for a local socket entry.
public enum PortProtocol: String, Equatable, Hashable, Sendable {
    case tcp = "TCP"
    case udp = "UDP"
}

/// Connection state of a local socket entry.
public enum PortState: Equatable, Hashable, Sendable {
    case listening
    case established
    case other(String)

    public var label: String {
        switch self {
        case .listening:
            return "LISTEN"
        case .established:
            return "ESTABLISHED"
        case .other(let raw):
            return raw
        }
    }
}

/// Filter tabs shown inside the Open & Active Ports collapsible section.
public enum PortsFilter: String, CaseIterable, Identifiable, Sendable {
    case listening
    case active
    case all

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .listening:
            return "Open"
        case .active:
            return "Active"
        case .all:
            return "All"
        }
    }
}

/// Represents a single open (listening) or active local network socket owned by a process.
public struct LocalPortEntry: Identifiable, Equatable, Hashable, Sendable {
    public let protocolType: PortProtocol
    public let localAddress: String
    public let localPort: Int
    public let remoteEndpoint: String?
    public let state: PortState
    public let processName: String
    public let pid: Int

    public init(
        protocolType: PortProtocol,
        localAddress: String,
        localPort: Int,
        remoteEndpoint: String? = nil,
        state: PortState,
        processName: String,
        pid: Int
    ) {
        self.protocolType = protocolType
        self.localAddress = localAddress
        self.localPort = localPort
        self.remoteEndpoint = remoteEndpoint
        self.state = state
        self.processName = processName
        self.pid = pid
    }

    public var id: String {
        "\(protocolType.rawValue)-\(localAddress):\(localPort)-\(remoteEndpoint ?? "")-\(state.label)-\(pid)"
    }

    /// True for TCP LISTEN sockets and bound UDP listening sockets (no remote peer).
    public var isListening: Bool {
        if state == .listening {
            return true
        }
        return protocolType == .udp && remoteEndpoint == nil
    }

    /// True for established TCP connections or connected UDP sockets.
    public var isActiveConnection: Bool {
        if state == .established {
            return true
        }
        return remoteEndpoint != nil && !isListening
    }

    /// Human-readable scope for the local bind address.
    public var bindScopeLabel: String {
        switch localAddress {
        case "*", "0.0.0.0", "::", "[::]":
            return "All interfaces"
        case "127.0.0.1", "::1", "[::1]":
            return "Localhost"
        default:
            return localAddress
        }
    }
}

/// Parses machine-readable output from `lsof -nP -i -F pcfnPT`.
public enum LsofPortParser {
    public static func parse(_ output: String) -> [LocalPortEntry] {
        var entries: [LocalPortEntry] = []
        var seen = Set<LocalPortEntry>()

        var currentPID: Int?
        var currentCommand: String?

        var fdOpen = false
        var currentProtocol: PortProtocol?
        var currentName: String?
        var currentTCPState: String?

        func flushCurrentSocket() {
            defer {
                fdOpen = false
                currentProtocol = nil
                currentName = nil
                currentTCPState = nil
            }

            guard fdOpen,
                  let pid = currentPID,
                  let command = currentCommand,
                  let proto = currentProtocol,
                  let rawName = currentName,
                  let parsed = parseEndpointName(rawName)
            else {
                return
            }

            let state: PortState
            if let tcpState = currentTCPState?.uppercased() {
                switch tcpState {
                case "LISTEN":
                    state = .listening
                case "ESTABLISHED":
                    state = .established
                default:
                    state = .other(tcpState)
                }
            } else if proto == .udp {
                state = parsed.remote == nil ? .listening : .established
            } else {
                state = parsed.remote == nil ? .listening : .other("ACTIVE")
            }

            let entry = LocalPortEntry(
                protocolType: proto,
                localAddress: parsed.localAddress,
                localPort: parsed.localPort,
                remoteEndpoint: parsed.remote,
                state: state,
                processName: unescapeLsofString(command),
                pid: pid
            )

            if seen.insert(entry).inserted {
                entries.append(entry)
            }
        }

        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard let field = rawLine.first else { continue }
            let value = String(rawLine.dropFirst())

            switch field {
            case "p":
                flushCurrentSocket()
                currentPID = Int(value)
                currentCommand = nil
            case "c":
                currentCommand = value
            case "f":
                flushCurrentSocket()
                fdOpen = true
            case "P":
                let upper = value.uppercased()
                if upper == "TCP" {
                    currentProtocol = .tcp
                } else if upper == "UDP" {
                    currentProtocol = .udp
                } else {
                    currentProtocol = nil
                }
            case "n":
                currentName = value
            case "T":
                if value.hasPrefix("ST=") {
                    currentTCPState = String(value.dropFirst(3))
                }
            default:
                continue
            }
        }

        flushCurrentSocket()

        return entries.sorted { lhs, rhs in
            if lhs.isListening != rhs.isListening {
                return lhs.isListening && !rhs.isListening
            }
            if lhs.isListening {
                if lhs.localPort != rhs.localPort {
                    return lhs.localPort < rhs.localPort
                }
                if lhs.protocolType != rhs.protocolType {
                    return lhs.protocolType == .tcp
                }
                return lhs.processName.localizedCaseInsensitiveCompare(rhs.processName) == .orderedAscending
            } else {
                let cmp = lhs.processName.localizedCaseInsensitiveCompare(rhs.processName)
                if cmp != .orderedSame {
                    return cmp == .orderedAscending
                }
                return lhs.localPort < rhs.localPort
            }
        }
    }

    private static func parseEndpointName(
        _ name: String
    ) -> (localAddress: String, localPort: Int, remote: String?)? {
        let localPart: String
        let remotePart: String?

        if let arrowRange = name.range(of: "->") {
            localPart = String(name[..<arrowRange.lowerBound])
            let remote = String(name[arrowRange.upperBound...])
            remotePart = remote.isEmpty ? nil : remote
        } else {
            localPart = name
            remotePart = nil
        }

        guard let lastColon = localPart.lastIndex(of: ":") else {
            return nil
        }

        let portString = String(localPart[localPart.index(after: lastColon)...])
        guard let port = Int(portString), port > 0 && port <= 65535 else {
            return nil
        }

        var address = String(localPart[..<lastColon])
        if address.hasPrefix("[") && address.hasSuffix("]") && address.count >= 2 {
            address = String(address.dropFirst().dropLast())
        }

        return (address.isEmpty ? "*" : address, port, remotePart)
    }

    /// Unescapes `\xHH` hex sequences emitted by `lsof` (for example `Control\x20Center`).
    public static func unescapeLsofString(_ input: String) -> String {
        guard input.contains("\\x") else { return input }

        var bytes: [UInt8] = []
        let utf8 = Array(input.utf8)
        var i = 0

        while i < utf8.count {
            if utf8[i] == 0x5C, // '\'
               i + 3 < utf8.count,
               utf8[i + 1] == 0x78, // 'x'
               let hi = hexValue(utf8[i + 2]),
               let lo = hexValue(utf8[i + 3]) {
                bytes.append((hi << 4) | lo)
                i += 4
            } else {
                bytes.append(utf8[i])
                i += 1
            }
        }

        return String(decoding: bytes, as: UTF8.self)
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: return byte - 0x30       // '0'-'9'
        case 0x41...0x46: return byte - 0x41 + 10  // 'A'-'F'
        case 0x61...0x66: return byte - 0x61 + 10  // 'a'-'f'
        default: return nil
        }
    }
}
