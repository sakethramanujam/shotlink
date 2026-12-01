import Foundation
import Network

/// Minimal, fast HTTP/1.1 server built on Network.framework. Serves:
///   GET /           -> index of recent shots
///   GET /<id>       -> HTML viewer page
///   GET /<id>.png   -> raw PNG bytes
///   GET /healthz    -> liveness probe
final class LocalShareServer: @unchecked Sendable {
    private let store: ShotStore
    private let queue = DispatchQueue(label: "com.shotlink.server", qos: .userInitiated)
    private var listener: NWListener?
    private(set) var port: UInt16 = 0

    var isRunning: Bool { listener != nil }

    init(store: ShotStore) {
        self.store = store
    }

    /// Tries the preferred port, then a few subsequent ones.
    func start(preferredPort: UInt16) {
        stop()
        let first = min(max(preferredPort, 1024), 65526)
        for candidate in first..<(first + 10) {
            if tryListen(on: candidate) {
                port = candidate
                NSLog("ShotLink: share server listening on port %d", candidate)
                return
            }
        }
        NSLog("ShotLink: could not bind any share port")
    }

    func stop() {
        listener?.cancel()
        listener = nil
        port = 0
    }

    func url(for id: String) -> URL? {
        guard isRunning, port > 0 else { return nil }
        let host = Self.localIPAddress() ?? "localhost"
        return URL(string: "http://\(host):\(port)/\(id)")
    }

    // MARK: - Listening

    private func tryListen(on candidate: UInt16) -> Bool {
        guard let endpointPort = NWEndpoint.Port(rawValue: candidate),
              let listener = try? NWListener(using: .tcp, on: endpointPort) else { return false }

        let semaphore = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var bound = false
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                bound = true
                semaphore.signal()
            case .failed:
                semaphore.signal()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
        _ = semaphore.wait(timeout: .now() + 1)
        if bound {
            self.listener = listener
            return true
        }
        listener.cancel()
        return false
    }

    // MARK: - Connection handling

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        var buffer = Data()
        let headerTerminator = Data("\r\n\r\n".utf8)

        var receive: (() -> Void)?
        receive = { [weak self] in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
                if let data { buffer.append(data) }
                if buffer.range(of: headerTerminator) != nil {
                    self?.respond(to: connection, request: buffer)
                } else if isComplete || error != nil || buffer.count > 1_048_576 {
                    connection.cancel()
                } else {
                    receive?()
                }
            }
        }
        receive?()
    }

    private func respond(to connection: NWConnection, request: Data) {
        guard let requestString = String(data: request, encoding: .utf8),
              let firstLine = requestString.components(separatedBy: "\r\n").first else {
            send(connection, status: "400 Bad Request", type: "text/plain", body: Data("bad request".utf8))
            return
        }
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET" else {
            send(connection, status: "405 Method Not Allowed", type: "text/plain", body: Data("GET only".utf8))
            return
        }
        let path = String(parts[1]).split(separator: "?").first.map(String.init) ?? "/"

        switch path {
        case "/healthz":
            send(connection, status: "200 OK", type: "text/plain", body: Data("ok".utf8))
        case "/":
            Task {
                let records = await store.history(limit: 30)
                let html = indexHTML(records: records)
                self.send(connection, status: "200 OK", type: "text/html; charset=utf-8", body: Data(html.utf8))
            }
        default:
            if let id = matchID(in: path, suffix: ".png") {
                Task {
                    if let data = await self.store.data(for: id) {
                        self.send(connection, status: "200 OK", type: "image/png", body: data)
                    } else {
                        self.send(connection, status: "404 Not Found", type: "text/plain", body: Data("not found".utf8))
                    }
                }
            } else if let id = matchID(in: path, suffix: nil) {
                let html = viewerHTML(id: id)
                send(connection, status: "200 OK", type: "text/html; charset=utf-8", body: Data(html.utf8))
            } else {
                send(connection, status: "404 Not Found", type: "text/plain", body: Data("not found".utf8))
            }
        }
    }

    private func matchID(in path: String, suffix: String?) -> String? {
        var p = path
        guard p.hasPrefix("/") else { return nil }
        p.removeFirst()
        if let suffix {
            guard p.hasSuffix(suffix) else { return nil }
            p = String(p.dropLast(suffix.count))
        }
        guard p.count == 6, p.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return p
    }

    private func send(_ connection: NWConnection, status: String, type: String, body: Data) {
        let head = """
            HTTP/1.1 \(status)\r
            Content-Type: \(type)\r
            Content-Length: \(body.count)\r
            Cache-Control: no-cache\r
            Connection: close\r
            \r

            """
        var payload = Data(head.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - HTML

    private func viewerHTML(id: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>ShotLink · \(id)</title>
        <style>
          body{margin:0;background:#111114;color:#eee;font-family:-apple-system,system-ui,sans-serif;
               display:flex;flex-direction:column;align-items:center;min-height:100vh}
          header{width:100%;padding:12px 20px;box-sizing:border-box;display:flex;gap:10px;
                 align-items:center;background:#1c1c1f;position:sticky;top:0}
          .logo{font-weight:600}
          .id{color:#777;font-size:13px}
          a.btn{margin-left:auto;color:#fff;text-decoration:none;background:#0a84ff;
                padding:6px 12px;border-radius:6px;font-size:13px}
          img{max-width:min(96vw,1400px);max-height:82vh;margin:24px;border-radius:8px;
              box-shadow:0 10px 40px rgba(0,0,0,.6);background:#fff}
        </style></head><body>
        <header><span class="logo">🔗 ShotLink</span><span class="id">\(id)</span>
        <a class="btn" href="/\(id).png" download>Download PNG</a></header>
        <img src="/\(id).png" alt="Screenshot \(id)">
        </body></html>
        """
    }

    private func indexHTML(records: [ShotRecord]) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        let rows = records.map { record in
            "<li><a href=\"/\(record.id)\">\(record.id)</a> · \(record.width)×\(record.height) · \(formatter.string(from: record.createdAt))</li>"
        }.joined()
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>ShotLink</title>
        <style>body{margin:40px auto;max-width:560px;background:#111114;color:#eee;
               font-family:-apple-system,system-ui,sans-serif;line-height:1.8}
               a{color:#0a84ff;text-decoration:none}</style></head>
        <body><h2>🔗 ShotLink</h2>
        \(rows.isEmpty ? "<p>No shots yet.</p>" : "<ul>\(rows)</ul>")
        </body></html>
        """
    }

    // MARK: - Local IP

    /// First IPv4 address on an active, non-loopback interface (en0 preferred).
    static func localIPAddress() -> String? {
        var result: String?
        var fallback: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            let family = interface.ifa_addr.pointee.sa_family
            guard family == UInt8(AF_INET) else { continue }
            let name = String(cString: interface.ifa_name)
            let flags = Int32(interface.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp, !isLoopback else { continue }

            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                        &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            let address = String(cString: host)
            if name == "en0" { result = address; break }
            if fallback == nil { fallback = address }
        }
        return result ?? fallback
    }
}
