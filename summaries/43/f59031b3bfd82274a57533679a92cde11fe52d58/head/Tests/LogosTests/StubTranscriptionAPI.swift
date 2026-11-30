import Foundation

/// A fake transcription API for tests, reached through URLSession.shared at a
/// host of its own, so tests that run at once don't share one. Each request's
/// `response_format` goes to `respond`, which returns an HTTP status and a
/// JSON body.
final class StubTranscriptionAPI {
    typealias Respond = (_ format: String) -> (status: Int, body: String)

    /// A request the stub received: its path, headers, and multipart text
    /// fields in order. The audio file, a field with a filename, isn't among them.
    struct Request {
        var path: String
        var headers: [String: String]
        var fields: [(name: String, value: String)]

        func values(_ name: String) -> [String] { fields.filter { $0.name == name }.map(\.value) }
        func value(_ name: String) -> String? { values(name).first }
    }

    let host = "\(UUID().uuidString.lowercased()).logos-test.invalid"
    var baseURL: String { "https://\(host)/v1" }

    init(respond: @escaping Respond) {
        StubProtocol.register(host: host, respond: respond)
    }

    deinit { StubProtocol.unregister(host: host) }

    /// The `response_format` of each request, in order.
    var formats: [String] { requests.map { $0.value("response_format") ?? "" } }

    /// Each request, in order.
    var requests: [Request] { StubProtocol.requests(host: host) }
}

private final class StubProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var responders: [String: StubTranscriptionAPI.Respond] = [:]
    private static var seen: [String: [StubTranscriptionAPI.Request]] = [:]
    private static let registered: Void = { URLProtocol.registerClass(StubProtocol.self) }()

    static func register(host: String, respond: @escaping StubTranscriptionAPI.Respond) {
        _ = registered
        lock.withLock { responders[host] = respond }
    }

    static func unregister(host: String) {
        lock.withLock {
            responders[host] = nil
            seen[host] = nil
        }
    }

    static func requests(host: String) -> [StubTranscriptionAPI.Request] { lock.withLock { seen[host] ?? [] } }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host else { return false }
        return lock.withLock { responders[host] != nil }
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host ?? ""
        let received = StubTranscriptionAPI.Request(path: request.url?.path ?? "",
                                                    headers: request.allHTTPHeaderFields ?? [:],
                                                    fields: Self.fields(in: Self.body(of: request)))
        let format = received.value("response_format") ?? ""
        let respond = Self.lock.withLock { () -> StubTranscriptionAPI.Respond? in
            Self.seen[host, default: []].append(received)
            return Self.responders[host]
        }
        let (status, body) = respond?(format) ?? (500, "{}")
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// URLSession hands a protocol the body as a stream.
    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }

    /// A multipart form's text fields, in order. A file field's header names a
    /// filename after the field name, so the header doesn't end there and the
    /// field is skipped.
    private static func fields(in body: Data) -> [(name: String, value: String)] {
        let open = Data("name=\"".utf8), close = Data("\"\r\n\r\n".utf8), lineEnd = Data("\r\n".utf8)
        var fields: [(name: String, value: String)] = []
        var cursor = body.startIndex
        while let nameStart = body.range(of: open, in: cursor..<body.endIndex)?.upperBound {
            cursor = nameStart
            guard let quote = body.range(of: Data("\"".utf8), in: nameStart..<body.endIndex)?.lowerBound,
                  body[quote...].starts(with: close) else { continue }
            let valueStart = quote + close.count
            guard let end = body.range(of: lineEnd, in: valueStart..<body.endIndex)?.lowerBound else { break }
            fields.append((String(decoding: body[nameStart..<quote], as: UTF8.self),
                           String(decoding: body[valueStart..<end], as: UTF8.self)))
            cursor = end
        }
        return fields
    }
}
