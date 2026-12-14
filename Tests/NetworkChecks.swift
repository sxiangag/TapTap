import Foundation

// Intercept every request in this ephemeral test session, even unexpected URLs.
private final class MockProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let route = url.pathComponents[1]
        let response = HTTPURLResponse(url: url, statusCode: Int(route) ?? 200,
            httpVersion: "HTTP/1.1", headerFields: ["Content-Type": route == "json" ? "application/json" : "text/event-stream"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let chunk = #"data: {"choices":[{"delta":{"content":"相关"}}]}"# + "\r\n\r\n"
        let body: String
        switch route {
        case "stream":
            body = """
            : keep-alive
            data: {"choices":[{"delta":{"role":"assistant","reasoning_content":"hidden"}}]}

            \(chunk)data: {"choices":[{"delta":{"content":"证据"}}]}

            data: {"choices":[],"usage":{}}

            data: [DONE]

            """
        case "stop": body = chunk + #"data: {"choices":[{"delta":{},"finish_reason":"stop"}]}"#
        case "json": body = "  {\n" + #""choices":[{"message":{"content":"  证据  "}}]}"#
        case "truncated": body = chunk
        case "length": body = chunk + #"data: {"choices":[{"finish_reason":"length"}]}"#
        case "empty": body = "data: [DONE]\n"
        case "broken": body = "data: {bad response}\n"
        default: body = #"data: {"error":{"message":"do not display secret"}}"#
        }
        // Split inside UTF-8 scalars to cover fragmented network delivery.
        for byte in body.utf8 { client?.urlProtocol(self, didLoad: Data([byte])) }
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main
struct NetworkChecks {
    @MainActor static func main() async throws {
        var count = 0
        func check(_ value: Bool, _ reason: String) {
            precondition(value, reason)
            count += 1
        }
        func profile(_ route: String) throws -> Provider {
            try Provider(baseURL: "https://mock.invalid/\(route)/", model: " demo ", key: "test-only")
        }
        let saved = try profile("stream")
        let reused = try Provider(baseURL: "HTTPS://MOCK.INVALID/stream/chat/completions/", model: "other", key: "", saved: saved)
        check(reused.baseURL == saved.baseURL && reused.key == saved.key, "reuse on identical URL")
        for addr in ["https://other.invalid/stream", "https://mock.invalid/other", "https://mock.invalid:8080/stream"] {
            check((try? Provider(baseURL: addr, model: "demo", key: "", saved: saved)) == nil, "no key reuse")
        }
        for addr in ["", "http://remote.invalid", "https://user@mock.invalid", "https://mock.invalid/?key=abc",
                     "https://mock.invalid/#abc", "https://mock.invalid:99999", "http://127.0.0.1.example.org"] {
            check((try? Provider.normalize(addr)) == nil, "unsafe address")
        }
        check(try Provider.normalize("http://127.0.0.1:8080/v1/") == "http://127.0.0.1:8080/v1", "local address")
        check((try? Provider(baseURL: saved.baseURL, model: "", key: "abc")) == nil, "empty model")
        check((try? Provider(baseURL: saved.baseURL, model: "abc", key: "a\nb")) == nil, "header injection")
        let sample = SentenceTranslator.sample
        let req = try SentenceTranslator.request(sample, provider: saved)
        check(req.httpMethod == "POST" && req.url?.absoluteString == "https://mock.invalid/stream/chat/completions", "endpoint")
        check(req.value(forHTTPHeaderField: "Authorization") == "Bearer test-only", "authorization")
        let data = req.httpBody!
        let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        check(!String(decoding: data, as: UTF8.self).contains(saved.key), "key leaked into body")
        check(json["model"] as? String == "demo" && json["stream"] as? Bool == true, "stream request")
        check(json["messages"] as? [[String: String]] == [
            ["role": "system", "content": SentenceTranslator.prompt], ["role": "user", "content": sample]
        ], "exact messages")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockProtocol.self]
        let service = SentenceTranslator(configuration: config)
        var partial: [String] = []
        let result = try await service.translate(sample, provider: saved) { partial.append($0) }
        check(result == "相关证据" && partial.first == "相关", "incremental translation")
        check(try await service.translate(sample, provider: profile("stop")) == "相关", "stop")
        check(try await service.translate(sample, provider: profile("json")) == "证据", "non-stream response")
        let failures: [String: TranslationFailure] = ["401": .http(401), "429": .http(429), "307": .http(307),
            "length": .incomplete, "truncated": .incomplete, "empty": .empty, "broken": .malformed, "error": .malformed]
        for (route, expected) in failures {
            do {
                _ = try await service.translate(sample, provider: profile(route))
                fatalError("Unexpected success")
            } catch let error as TranslationFailure {
                check(error == expected && !error.message.contains("secret"), route)
            }
        }
        let task = Task { @MainActor in try await service.translate(sample, provider: saved) }
        task.cancel()
        do {
            _ = try await task.value
            fatalError("Cancelled request completed")
        } catch is CancellationError { count += 1 }
        check(TranslationFailure.describe(URLError(.timedOut)) == TranslationFailure.timeout.message, "timeout")
        print("Passed \(count) translation checks")
    }
}
