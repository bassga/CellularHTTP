import Foundation
import Network

public struct CellularHTTPClient {

    public struct Response {
        public let status: Int
        public let headers: [String:String]
        public let body: Data
        public let usedCellular: Bool
        public init(status: Int, headers: [String:String], body: Data, usedCellular: Bool) {
            self.status = status; self.headers = headers; self.body = body; self.usedCellular = usedCellular
        }
    }

    public init() {}

    public func get(url: URL, headers: [String:String] = [:]) async throws -> Response {
        let host = try host(from: url)
        let port = NWEndpoint.Port(rawValue: UInt16(url.port ?? (url.scheme == "https" ? 443 : 80)))!
        let params = NWParameters.tcp
        params.requiredInterfaceType = .cellular
        if url.scheme == "https" {
            let tls = NWProtocolTLS.Options()
            params.defaultProtocolStack.applicationProtocols.insert(tls, at: 0)
        }

        let conn = NWConnection(host: .name(host, nil), port: port, using: params)
        let queue = DispatchQueue(label: "cellularhttp.client")

        return try await withCheckedThrowingContinuation { cont in
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let usedCell = conn.currentPath?.usesInterfaceType(.cellular) ?? false
                    let req = buildGetRequest(url: url, host: host, extraHeaders: headers)
                    conn.send(content: Data(req.utf8), completion: .contentProcessed { err in
                        if let err = err { cont.resume(throwing: err); return }
                        receiveAll(on: conn) { result in
                            switch result {
                            case .failure(let e): cont.resume(throwing: e)
                            case .success(let raw):
                                let parsed = parseHTTP(raw)
                                cont.resume(returning: Response(status: parsed.status, headers: parsed.headers, body: parsed.body, usedCellular: usedCell))
                            }
                        }
                    })
                case .failed(let e):
                    cont.resume(throwing: e)
                default: break
                }
            }
            conn.start(queue: queue)
        }
    }
}

private func host(from url: URL) throws -> String {
    guard let h = url.host else { throw NSError(domain: "CellularHTTP", code: -1, userInfo: [NSLocalizedDescriptionKey: "bad url host"]) }
    return h
}

private func buildGetRequest(url: URL, host: String, extraHeaders: [String:String]) -> String {
    let path = (url.path.isEmpty ? "/" : url.path) + (url.query.map { "?\($0)" } ?? "")
    var s = "GET \(path) HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\nUser-Agent: CellularHTTP/1\r\n"
    for (k,v) in extraHeaders { s += "\(k): \(v)\r\n" }
    s += "\r\n"
    return s
}

private func receiveAll(on conn: NWConnection, completion: @escaping (Result<Data,Error>) -> Void) {
    var buf = Data()
    func loop() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 64*1024) { data, _, finished, error in
            if let error = error { completion(.failure(error)); return }
            if let data = data { buf.append(data) }
            if finished { conn.cancel(); completion(.success(buf)) } else { loop() }
        }
    }
    loop()
}

private func parseHTTP(_ raw: Data) -> (status: Int, headers: [String:String], body: Data) {
    guard let sep = raw.range(of: Data("\r\n\r\n".utf8)) else { return (0, [:], raw) }
    let head = raw[..<sep.lowerBound]
    let body = raw[sep.upperBound...]
    let headerStr = String(decoding: head, as: UTF8.self)
    let lines = headerStr.split(separator: "\r\n", omittingEmptySubsequences: false)
    let status = (lines.first?.split(separator: " ").dropFirst().first).flatMap { Int($0) } ?? 0
    var headers: [String:String] = [:]
    for line in lines.dropFirst() {
        if let idx = line.firstIndex(of: ":") {
            let k = String(line[..<idx]).trimmingCharacters(in: .whitespaces)
            let v = String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
            headers[k] = v
        }
    }
    return (status, headers, Data(body))
}// The Swift Programming Language
// https://docs.swift.org/swift-book
