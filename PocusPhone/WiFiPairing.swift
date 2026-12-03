import Foundation

struct WiFiPairing: Hashable {
    let url: URL
    let key: String
    let timerURL: URL

    init?(_ input: String) {
        let link = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: link),
              parts.scheme == "http",
              let host = parts.host, Self.isPrivateAddress(host),
              let port = parts.port, (1...65535).contains(port),
              parts.user == nil, parts.password == nil, parts.query == nil,
              parts.path == "/" || parts.path.isEmpty,
              let key = parts.fragment, UUID(uuidString: key) != nil,
              let url = parts.url else { return nil }
        parts.path = "/api/timer"
        parts.fragment = nil
        guard let timerURL = parts.url else { return nil }
        self.url = url
        self.key = key
        self.timerURL = timerURL
    }

    func contains(_ url: URL) -> Bool {
        url.scheme == self.url.scheme && url.host == self.url.host && url.port == self.url.port
            && url.user == nil && url.password == nil
    }

    private static func isPrivateAddress(_ address: String) -> Bool {
        let parts = address.split(separator: ".", omittingEmptySubsequences: false)
        let octets = parts.compactMap { UInt8($0) }
        guard octets.count == 4, parts.count == 4,
              octets.map(String.init).joined(separator: ".") == address else { return false }
        return octets[0] == 10
            || (octets[0] == 192 && octets[1] == 168)
            || (octets[0] == 172 && (16...31).contains(octets[1]))
    }
}

final class WiFiTimerClient {
    enum Failure: Error {
        case invalidPairing
        case unexpectedResponse
    }

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 3
        configuration.timeoutIntervalForResource = 5
        session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    deinit {
        session.invalidateAndCancel()
    }

    func timer(from pairing: WiFiPairing) async throws -> PhoneTimerSample {
        var request = URLRequest(url: pairing.timerURL, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(pairing.key, forHTTPHeaderField: "X-Pocus-Key")
        let start = ContinuousClock.now
        let (data, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 401: throw Failure.invalidPairing
        default: throw Failure.unexpectedResponse
        }
        let transit = start.duration(to: .now).components
        let seconds = Double(transit.seconds) + Double(transit.attoseconds) / 1e18
        let state = try JSONDecoder().decode(PhoneTimerResponse.self, from: data)
        return try state.sample(receivedAt: .now, roundTrip: seconds)
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
