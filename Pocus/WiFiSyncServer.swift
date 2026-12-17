#if os(macOS)
import Combine
import Darwin
import Foundation
import Network

@MainActor
final class WiFiSyncServer: ObservableObject {
    @Published private(set) var pairingURL: URL?
    @Published private(set) var isStarting = false
    @Published private(set) var error: String?

    private static let port: UInt16 = 43172
    private static let keyPreference = "WiFiSyncPairingKey"
    private let controller: TimerController
    private var key: String
    private var listener: NWListener?
    private var listenerID: UUID?
    private var connections: [UUID: NWConnection] = [:]
    private var origin: String?
    private var revision = UUID()
    private var historyRevision = UUID()
    private var observation: AnyCancellable?
    private var historyObservation: AnyCancellable?
    private var page = Data()
    private var icon: Data?

    init(controller: TimerController) {
        self.controller = controller
        key = UserDefaults.standard.string(forKey: Self.keyPreference) ?? UUID().uuidString
        UserDefaults.standard.set(key, forKey: Self.keyPreference)
        observation = controller.$data.map(\.snapshot).removeDuplicates().sink { [weak self] _ in
            self?.revision = UUID()
        }
        historyObservation = controller.$data.map(\.history).removeDuplicates().sink { [weak self] _ in
            self?.historyRevision = UUID()
        }
    }

    func start() {
        guard listener == nil else { return }
        error = nil
        guard let address = Self.localAddress() else {
            error = "Connect your Mac to a private Wi-Fi network or Ethernet, then try again."
            return
        }
        guard let pageURL = Bundle.main.url(forResource: "PhoneCompanion", withExtension: "html"),
              let page = try? Data(contentsOf: pageURL) else {
            error = "The iPhone companion is missing. Rebuild Pocus and reopen it."
            return
        }
        self.page = page
        icon = Bundle.main.url(forResource: "PhoneIcon", withExtension: "png")
            .flatMap { try? Data(contentsOf: $0) }
        let origin = "http://\(address):\(Self.port)"
        self.origin = origin

        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(address),
                                                      port: NWEndpoint.Port(rawValue: Self.port)!)
        do {
            let listener = try NWListener(using: parameters)
            let id = UUID()
            self.listener = listener
            listenerID = id
            isStarting = true
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self, self.listenerID == id else { return }
                    switch state {
                    case .ready:
                        self.isStarting = false
                        self.updatePairingURL()
                    case .waiting, .failed:
                        self.stop()
                        self.error = "Wi-Fi sync could not start. Check your network connection and try again."
                    default:
                        break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in
                    guard let self, self.listenerID == id else { connection.cancel(); return }
                    self.accept(connection)
                }
            }
            listener.start(queue: .main)
        } catch {
            stop()
            self.error = "Wi-Fi sync could not start. Check your network connection and try again."
        }
    }

    func stop() {
        listenerID = nil
        listener?.cancel()
        listener = nil
        connections.values.forEach { $0.cancel() }
        connections.removeAll()
        isStarting = false
        pairingURL = nil
        origin = nil
    }

    func renewLink() {
        key = UUID().uuidString
        UserDefaults.standard.set(key, forKey: Self.keyPreference)
        updatePairingURL()
    }

    private func updatePairingURL() {
        pairingURL = origin.flatMap { URL(string: "\($0)/#\(key)") }
    }

    private func accept(_ connection: NWConnection) {
        guard connections.count < 24 else { connection.cancel(); return }
        let id = UUID()
        connections[id] = connection
        connection.start(queue: .main)
        read(from: id, buffer: Data())
        // Bound the lifetime of partial requests and clients that stop reading.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            self?.close(id)
        }
    }

    private func read(from id: UUID, buffer: Data) {
        connections[id]?.receive(minimumIncompleteLength: 1, maximumLength: 8192) {
            [weak self] data, _, complete, error in
            Task { @MainActor in
                guard let self, self.connections[id] != nil else { return }
                guard error == nil else { self.close(id); return }
                var requestBytes = buffer
                if let data { requestBytes.append(data) }
                do {
                    if let request = try HTTPRequest.read(requestBytes) {
                        let response = await self.respond(to: request)
                        self.send(response, to: id)
                    } else if complete {
                        self.close(id)
                    } else {
                        self.read(from: id, buffer: requestBytes)
                    }
                } catch {
                    self.send(.status(400, "Bad Request"), to: id)
                }
            }
        }
    }

    private func respond(to request: HTTPRequest) async -> HTTPResponse {
        guard let origin, request.headers["host"] == URL(string: origin)?.hostWithPort else {
            return .status(403, "Forbidden")
        }
        if request.method == "GET" {
            if request.path == "/" { return .ok(page, type: "text/html; charset=utf-8") }
            if request.path == "/icon.png", let icon { return .ok(icon, type: "image/png") }
        }
        guard request.headers["x-pocus-key"] == key else { return .status(401, "Unauthorized") }
        switch (request.method, request.path) {
        case ("GET", "/api/timer"):
            return timerResponse()
        case ("GET", "/api/history"):
            return .json(controller.data.history.map(Session.init))
        case ("GET", let path) where path.hasPrefix("/api/focus-sounds/"):
            let name = String(path.dropFirst("/api/focus-sounds/".count))
            guard let sound = FocusSound(rawValue: name), let url = sound.resource,
                  let data = try? Data(contentsOf: url) else { return .status(404, "Not Found") }
            return .ok(data, type: "audio/mp4")
        case ("POST", "/api/timer"):
            guard request.headers["origin"].map({ $0 == origin }) ?? true,
                  request.headers["content-type"] == "application/json",
                  let change = try? JSONDecoder().decode(Change.self, from: request.body) else {
                return .status(400, "Bad Request")
            }
            if change.action == "clearHistory" {
                guard change.revision == historyRevision, await controller.clearHistory() else {
                    return .status(409, "Conflict")
                }
            } else {
                guard let command = change.command else { return .status(400, "Bad Request") }
                guard change.revision == revision, await controller.perform(command) else {
                    return .status(409, "Conflict")
                }
            }
            return timerResponse()
        default:
            return .status(404, "Not Found")
        }
    }

    private func timerResponse() -> HTTPResponse {
        let snapshot = controller.data.snapshot
        let timer = snapshot.timer
        let now = Date.now
        let stage: String = switch timer.stage {
        case .ready: "ready"
        case .running: "running"
        case .paused: "paused"
        }
        return .json(State(revision: revision, historyRevision: historyRevision, phase: timer.phase.title, stage: stage,
                           remaining: timer.remaining(at: now, using: snapshot.settings),
                           duration: timer.total(using: snapshot.settings),
                           deadline: timer.deadline?.millisecondsSince1970,
                           serverTime: now.millisecondsSince1970,
                           canEdit: controller.canEdit, focusMinutes: snapshot.settings.focusMinutes,
                           breakMinutes: snapshot.settings.breakMinutes,
                           sessions: controller.data.history.count,
                           totalFocusSeconds: controller.data.history.reduce(0) { $0 + $1.seconds }))
    }

    private func send(_ response: HTTPResponse, to id: UUID) {
        connections[id]?.send(content: response.bytes, completion: .contentProcessed { [weak self] _ in
            Task { @MainActor in self?.close(id) }
        })
    }

    private func close(_ id: UUID) {
        connections.removeValue(forKey: id)?.cancel()
    }

    private static func localAddress() -> String? {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let interfaces else { return nil }
        defer { freeifaddrs(interfaces) }
        var addresses: [(interface: String, ip: String)] = []
        for entry in sequence(first: interfaces, next: { $0.pointee.ifa_next }) {
            let info = entry.pointee
            guard info.ifa_flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING),
                  let socket = info.ifa_addr, socket.pointee.sa_family == UInt8(AF_INET) else { continue }
            let interface = String(cString: info.ifa_name)
            guard interface.hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(socket, socklen_t(socket.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            let octets = ip.split(separator: ".").compactMap { UInt8($0) }
            guard octets.count == 4 else { continue }
            let isPrivate = octets[0] == 10 || (octets[0] == 192 && octets[1] == 168)
                || (octets[0] == 172 && (16...31).contains(octets[1]))
            if isPrivate { addresses.append((interface, ip)) }
        }
        return addresses.sorted { $0.interface.localizedStandardCompare($1.interface) == .orderedAscending }.first?.ip
    }

    private struct State: Encodable {
        let revision: UUID
        let historyRevision: UUID
        let phase: String
        let stage: String
        let remaining: TimeInterval
        let duration: TimeInterval
        let deadline: Double?
        let serverTime: Double
        let canEdit: Bool
        let focusMinutes: Int
        let breakMinutes: Int
        let sessions: Int
        let totalFocusSeconds: TimeInterval
    }

    private struct Session: Encodable {
        let finishedAt: Double
        let seconds: TimeInterval

        init(_ session: FocusSession) {
            finishedAt = session.finishedAt.millisecondsSince1970
            seconds = session.seconds
        }
    }

    private struct Change: Decodable {
        let revision: UUID
        let action: String
        let focusMinutes: Int?
        let breakMinutes: Int?

        var command: TimerCommand? {
            switch action {
            case "toggle": .toggle
            case "reset": .reset
            case "focus": .select(.focus)
            case "break": .select(.rest)
            case "settings": settingsCommand
            default: nil
            }
        }

        private var settingsCommand: TimerCommand? {
            guard let focusMinutes, let breakMinutes else { return nil }
            let settings = TimerSettings(focusMinutes: focusMinutes, breakMinutes: breakMinutes)
            return settings.isValid ? .settings(settings) : nil
        }
    }
}

private struct HTTPRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data

    static func read(_ bytes: Data) throws -> Self? {
        guard let separator = bytes.range(of: Data([13, 10, 13, 10])) else {
            if bytes.count > 8192 { throw InvalidRequest() }
            return nil
        }
        guard separator.lowerBound <= 8192,
              let head = String(data: bytes[..<separator.lowerBound], encoding: .utf8) else {
            throw InvalidRequest()
        }
        let lines = head.components(separatedBy: "\r\n")
        let requestLine = lines[0].split(separator: " ")
        guard requestLine.count == 3, ["HTTP/1.0", "HTTP/1.1"].contains(requestLine[2]) else {
            throw InvalidRequest()
        }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { throw InvalidRequest() }
            let name = parts[0].lowercased()
            guard !name.isEmpty, headers[name] == nil else { throw InvalidRequest() }
            headers[name] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil,
              let length = Int(headers["content-length"] ?? "0"), (0...1024).contains(length) else {
            throw InvalidRequest()
        }
        let end = separator.upperBound + length
        guard bytes.count >= end else { return nil }
        guard bytes.count == end else { throw InvalidRequest() }
        return Self(method: String(requestLine[0]), path: String(requestLine[1]), headers: headers,
                    body: bytes[separator.upperBound..<end])
    }

    private struct InvalidRequest: Error {}
}

private struct HTTPResponse {
    let status: String
    let type: String
    let body: Data

    static func status(_ code: Int, _ reason: String) -> Self {
        Self(status: "\(code) \(reason)", type: "text/plain; charset=utf-8", body: Data(reason.utf8))
    }

    static func ok(_ data: Data, type: String) -> Self {
        Self(status: "200 OK", type: type, body: data)
    }

    static func json<T: Encodable>(_ value: T) -> Self {
        guard let data = try? JSONEncoder().encode(value) else { return .status(500, "Internal Server Error") }
        return .ok(data, type: "application/json")
    }

    var bytes: Data {
        let headers = [
            "HTTP/1.1 \(status)",
            "Content-Type: \(type)",
            "Content-Length: \(body.count)",
            "Connection: close",
            "Cache-Control: no-store",
            "Referrer-Policy: no-referrer",
            "X-Content-Type-Options: nosniff",
            "Content-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; img-src 'self'; frame-ancestors 'none'"
        ]
        return Data((headers.joined(separator: "\r\n") + "\r\n\r\n").utf8) + body
    }
}

private extension Date {
    var millisecondsSince1970: Double { timeIntervalSince1970 * 1000 }
}

private extension URL {
    var hostWithPort: String? {
        guard let host, let port else { return nil }
        return "\(host):\(port)"
    }
}
#endif
