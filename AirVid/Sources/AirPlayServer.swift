import Foundation
import Network

struct HTTPRequest {
    var method: String
    var path: String
    var headers: [String: String]   // lowercased keys
    var body: Data
}

/// Minimal AirPlay (video URL hand-off) receiver: Bonjour advertising + HTTP on port 7000.
/// Does NOT implement screen mirroring or FairPlay pairing.
final class AirPlayServer {
    var onLog: ((String) -> Void)?
    var onPlay: ((URL, Double) -> Void)?
    var onStop: (() -> Void)?
    var onRate: ((Float) -> Void)?
    var onScrub: ((Double) -> Void)?
    var playbackInfo: (() -> (Double, Double, Float))?

    private let name: String
    private var listener: NWListener?
    private var reverseConnection: NWConnection?
    private let queue = DispatchQueue(label: "airvid.server")

    private let model = "AppleTV3,2"
    private let srcvers = "220.68"
    private let features: UInt64 = 0x5A7FFFF7

    private lazy var deviceID: String = {
        let key = "deviceid"
        if let s = UserDefaults.standard.string(forKey: key) { return s }
        let s = (0..<6).map { _ in String(format: "%02X", Int.random(in: 0...255)) }.joined(separator: ":")
        UserDefaults.standard.set(s, forKey: key)
        return s
    }()

    init(name: String) { self.name = name }

    func start() {
        do {
            let l = try NWListener(using: .tcp, on: 7000)
            let txt: [String: Data] = [
                "deviceid": Data(deviceID.utf8),
                "features": Data("0x5A7FFFF7,0x1E".utf8),
                "model": Data(model.utf8),
                "srcvers": Data(srcvers.utf8),
                "flags": Data("0x4".utf8),
                "vv": Data("2".utf8),
                "pi": Data(UUID().uuidString.lowercased().utf8),
            ]
            l.service = NWListener.Service(name: name, type: "_airplay._tcp", domain: nil,
                                           txtRecord: NetService.data(fromTXTRecord: txt))
            l.stateUpdateHandler = { [weak self] s in self?.onLog?("listener: \(s)") }
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.start(queue: queue)
            listener = l
        } catch {
            onLog?("failed to start: \(error)")
        }
    }

    private func accept(_ c: NWConnection) {
        onLog?("connection from \(c.endpoint)")
        c.start(queue: queue)
        receive(c, buffer: Data())
    }

    private func receive(_ c: NWConnection, buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            guard let self = self else { return }
            var buf = buffer
            if let d = data { buf.append(d) }
            while let parsed = self.parse(buf) {
                let (req, rest) = parsed
                buf = rest
                self.handle(req, on: c)
            }
            if error != nil || done { c.cancel(); return }
            self.receive(c, buffer: buf)
        }
    }

    private func parse(_ buf: Data) -> (HTTPRequest, Data)? {
        guard let r = buf.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: buf[buf.startIndex..<r.lowerBound], as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ")
        guard first.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for l in lines {
            if let i = l.firstIndex(of: ":") {
                headers[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
        }
        let len = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = r.upperBound
        guard buf.endIndex - bodyStart >= len else { return nil }
        let body = Data(buf[bodyStart..<(bodyStart + len)])
        let rest = Data(buf[(bodyStart + len)...])
        return (HTTPRequest(method: String(first[0]), path: String(first[1]), headers: headers, body: body), rest)
    }

    private func handle(_ req: HTTPRequest, on c: NWConnection) {
        onLog?("\(req.method) \(req.path)")
        let route = req.path.components(separatedBy: "?").first ?? req.path
        let query = req.path.components(separatedBy: "?").dropFirst().first ?? ""

        switch (req.method, route) {
        case ("GET", "/info"):
            let info: [String: Any] = [
                "deviceid": deviceID, "features": features, "model": model,
                "protovers": "1.1", "srcvers": srcvers, "name": name,
            ]
            respond(c, plist: info)

        case ("POST", "/reverse"):
            reverseConnection = c
            send(c, "HTTP/1.1 101 Switching Protocols\r\nUpgrade: PTTH/1.0\r\nConnection: Upgrade\r\n\r\n")

        case ("POST", "/play"):
            let (url, start) = parsePlay(req.body)
            if let url = url { onPlay?(url, start) } else { onLog?("play: could not find URL") }
            respond(c)

        case ("GET", "/playback-info"):
            let (d, p, r) = playbackInfo?() ?? (0, 0, 0)
            respond(c, plist: [
                "duration": d, "position": p, "rate": Double(r),
                "readyToPlay": true, "playbackBufferEmpty": false,
                "playbackBufferFull": true, "playbackLikelyToKeepUp": true,
                "loadedTimeRanges": [[String: Any]](), "seekableTimeRanges": [[String: Any]](),
            ])

        case ("POST", "/rate"):
            if let v = value(of: "value", in: query), let f = Float(v) { onRate?(f) }
            respond(c)

        case ("POST", "/scrub"):
            if let v = value(of: "position", in: query), let t = Double(v) { onScrub?(t) }
            respond(c)

        case ("POST", "/stop"):
            onStop?()
            respond(c)

        default:
            respond(c)
        }
    }

    private func parsePlay(_ body: Data) -> (URL?, Double) {
        // Binary/XML plist (AirPlay 2 style)
        if let obj = try? PropertyListSerialization.propertyList(from: body, options: [], format: nil),
           let d = obj as? [String: Any] {
            var url: URL?
            if let s = d["Content-Location"] as? String { url = URL(string: s) }
            let start = (d["Start-Position-Seconds"] as? Double) ?? 0
            return (url, start)
        }
        // Legacy text/parameters style
        let text = String(decoding: body, as: UTF8.self)
        var url: URL?
        for line in text.components(separatedBy: "\n") where line.hasPrefix("Content-Location:") {
            url = URL(string: line.dropFirst("Content-Location:".count).trimmingCharacters(in: .whitespaces))
        }
        return (url, 0)
    }

    private func value(of key: String, in query: String) -> String? {
        for pair in query.components(separatedBy: "&") {
            let kv = pair.components(separatedBy: "=")
            if kv.count == 2, kv[0] == key { return kv[1] }
        }
        return nil
    }

    private func respond(_ c: NWConnection, plist: [String: Any]? = nil) {
        var body = Data()
        var type = ""
        if let p = plist, let d = try? PropertyListSerialization.data(fromPropertyList: p, format: .binary, options: 0) {
            body = d
            type = "Content-Type: application/x-apple-binary-plist\r\n"
        }
        let head = "HTTP/1.1 200 OK\r\nDate: \(Date())\r\n\(type)Content-Length: \(body.count)\r\n\r\n"
        var out = Data(head.utf8)
        out.append(body)
        c.send(content: out, completion: .contentProcessed { _ in })
    }

    private func send(_ c: NWConnection, _ s: String) {
        c.send(content: Data(s.utf8), completion: .contentProcessed { _ in })
    }
}
