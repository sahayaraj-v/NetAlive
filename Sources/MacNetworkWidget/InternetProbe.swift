import Foundation

/// Result of an active internet reachability probe.
struct InternetProbeResult: Sendable {
    let isReachable: Bool
    let latencyMs: Int?
}

/// Performs lightweight, non-cached HTTPS probes to confirm real end-to-end internet connectivity
/// (distinguishing active internet access from a local Wi-Fi connection with no WAN route).
final class InternetProbe: Sendable {
    private let endpoints: [URL]
    private let timeoutInterval: TimeInterval

    init(
        endpoints: [URL] = [
            URL(string: "https://captive.apple.com/hotspot-detect.html")!,
            URL(string: "https://1.1.1.1/cdn-cgi/trace")!,
            URL(string: "https://connectivitycheck.gstatic.com/generate_204")!
        ],
        timeoutInterval: TimeInterval = 3.5
    ) {
        self.endpoints = endpoints
        self.timeoutInterval = timeoutInterval
    }

    func checkReachability() async -> InternetProbeResult {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.urlCache = nil
        config.timeoutIntervalForRequest = timeoutInterval
        config.timeoutIntervalForResource = timeoutInterval
        config.waitsForConnectivity = false

        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        for url in endpoints {
            if Task.isCancelled {
                return InternetProbeResult(isReachable: false, latencyMs: nil)
            }

            var request = URLRequest(url: url)
            request.httpMethod = "HEAD"
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            request.timeoutInterval = timeoutInterval

            let start = ProcessInfo.processInfo.systemUptime
            do {
                let (_, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse, (200...399).contains(http.statusCode) {
                    let elapsedMs = max(1, Int(((ProcessInfo.processInfo.systemUptime - start) * 1000.0).rounded()))
                    return InternetProbeResult(isReachable: true, latencyMs: elapsedMs)
                }
            } catch {
                // Try the next fallback endpoint before concluding internet is unavailable.
                continue
            }
        }

        return InternetProbeResult(isReachable: false, latencyMs: nil)
    }
}
