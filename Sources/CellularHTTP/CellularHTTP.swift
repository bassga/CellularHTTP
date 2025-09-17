// CellularHTTP
// ---
// Network.framework を直接使って「セルラー回線を強制」して HTTP を投げる最小実装。
// URLSession では経路を強制できないため、本モジュールでは NWConnection を使う。
// - params.requiredInterfaceType = .cellular でセルラー固定
// - HTTPS は NWProtocolTLS を積む
// - async/await で GET/POST を提供
// メモ: これは検証用の簡易HTTP(ヘッダ/ボディ最小)であり、本番は堅牢なHTTP実装を推奨。

import Foundation
import Network

public struct CellularHTTPClient {
    // このクライアントは:
    //  - セルラーを必ず使う TCP/TLS ソケットを張る
    //  - HTTP/1.1 の最小 GET/POST を自前で組み立てて送る
    //  - レスポンスはヘッダとボディを簡易パースして返す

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

    // MARK: - HTTP Methods (GET / POST)

    public func get(url: URL, headers: [String:String] = [:]) async throws -> Response {
        // ※ url.host / port を取り出し、Network.framework のパラメータを組み立てる
        let host = try host(from: url)
        let port = NWEndpoint.Port(rawValue: UInt16(url.port ?? (url.scheme == "https" ? 443 : 80)))!
        let params = NWParameters.tcp
        params.requiredInterfaceType = .cellular
        // ← ココが肝: この接続は「必ずセルラー」を使用する
        if url.scheme == "https" {
            // HTTPS のときは TLS を積んだ NWParameters でコネクションを作る
            let tls = NWProtocolTLS.Options()
            params.defaultProtocolStack.applicationProtocols.insert(tls, at: 0)
        }

        let conn = NWConnection(host: .name(host, nil), port: port, using: params)
        let queue = DispatchQueue(label: "cellularhttp.client")

        // Swift Concurrency へ橋渡し: コールバック(API)を async/await に変換
        return try await withCheckedThrowingContinuation { cont in
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    // 接続が確立。実際にセルラーが使われたかを currentPath で確認
                    let usedCell = conn.currentPath?.usesInterfaceType(.cellular) ?? false
                    // 最小の HTTP/1.1 GET リクエスト文字列を生成
                    let req = buildGetRequest(url: url, host: host, extraHeaders: headers)
                    conn.send(content: Data(req.utf8), completion: .contentProcessed { err in
                        if let err = err { conn.cancel(); cont.resume(throwing: err); return }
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
                    conn.cancel(); cont.resume(throwing: e)
                default: break
                }
            }
            conn.start(queue: queue)
        }
    }

    public func post(url: URL, headers: [String:String] = [:], body: Data) async throws -> Response {
        // GET と同様にセルラー強制でソケットを張り、HTTP/1.1 の POST を送る
        let host = try host(from: url)
        let port = NWEndpoint.Port(rawValue: UInt16(url.port ?? (url.scheme == "https" ? 443 : 80)))!
        let params = NWParameters.tcp
        params.requiredInterfaceType = .cellular  // セルラー固定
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
                    let req = buildPostRequest(url: url, host: host, body: body, extraHeaders: headers)
                    // 先にヘッダ+ボディをまとめて送る
                    conn.send(content: Data(req.utf8), completion: .contentProcessed { err in
                        if let err = err { conn.cancel(); cont.resume(throwing: err); return }
                        // ヘッダ送信後にボディ本体が別送になる実装もあるが、
                        // 本モジュールではヘッダ文字列に Content-Length を入れており、
                        // ボディは続けて cl.send で一括送出する
                        conn.send(content: body, completion: .contentProcessed { err2 in
                            if let err2 = err2 { conn.cancel(); cont.resume(throwing: err2); return }
                            receiveAll(on: conn) { result in
                                switch result {
                                case .failure(let e): cont.resume(throwing: e)
                                case .success(let raw):
                                    let parsed = parseHTTP(raw)
                                    cont.resume(returning: Response(status: parsed.status, headers: parsed.headers, body: parsed.body, usedCellular: usedCell))
                                }
                            }
                        })
                    })
                case .failed(let e):
                    conn.cancel(); cont.resume(throwing: e)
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

private func buildPostRequest(url: URL, host: String, body: Data, extraHeaders: [String:String]) -> String {
    let path = (url.path.isEmpty ? "/" : url.path) + (url.query.map { "?\($0)" } ?? "")
    var s = "POST \(path) HTTP/1.1\r\n"
    s += "Host: \(host)\r\n"
    s += "Connection: close\r\n"
    s += "User-Agent: CellularHTTP/1\r\n"
    // Content-Type が未指定ならデフォルトで application/octet-stream
    if extraHeaders.keys.first(where: { $0.caseInsensitiveCompare("Content-Type") == .orderedSame }) == nil {
        s += "Content-Type: application/octet-stream\r\n"
    }
    s += "Content-Length: \(body.count)\r\n"
    for (k,v) in extraHeaders { s += "\(k): \(v)\r\n" }
    s += "\r\n" // ヘッダ終端（この後に body を送る）
    return s
}

// ソケットが close されるまで全バイトを読み切る簡易レシーバ。
// 本番では分割転送・チャンク・タイムアウト等を考慮した堅牢化を推奨。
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

// 非常に簡易な HTTP レスポンスパーサ。
// 先頭の空行(\r\n\r\n)でヘッダ/ボディを分割し、ステータスとヘッダを拾う。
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
}
