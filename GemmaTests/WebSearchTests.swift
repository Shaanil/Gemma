import Foundation
import Testing
@testable import Gemma

@Suite(.serialized)
struct WebSearchTests {
    private func provider(status: Int, body: String) -> TavilySearchProvider {
        SearchURLProtocol.status = status
        SearchURLProtocol.body = Data(body.utf8)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SearchURLProtocol.self]
        return TavilySearchProvider(session: URLSession(configuration: configuration), apiKey: { "tvly-test-only" })
    }

    @Test func filtersUnsafeURLsAndBoundsExcerpts() async throws {
        let payload: [String: Any] = ["results": [
            ["title": "One", "url": "https://example.com/one", "content": String(repeating: "a", count: 2000)],
            ["title": "Duplicate", "url": "https://example.com/one", "content": "duplicate"],
            ["title": "Local file", "url": "file:///etc/passwd", "content": "bad"],
            ["title": "Script", "url": "javascript:alert(1)", "content": "bad"],
            ["title": "Two", "url": "https://example.org/two", "content": "A source"]
        ]]
        let body = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
        let results = try await provider(status: 200, body: body).search("news today")
        #expect(results.count == 2)
        #expect(results.first?.snippet.count == 900)
    }

    @Test func rateLimitIsExplainedWithoutLeakingProviderBody() async {
        do {
            _ = try await provider(status: 429, body: "secret diagnostic data").search("example")
            Issue.record("Expected a rate-limit error")
        } catch {
            #expect(error.localizedDescription.contains("rate limit"))
            #expect(!error.localizedDescription.contains("secret"))
        }
    }

    @Test func rejectedKeyProvidesRecoveryCommand() async {
        do {
            _ = try await provider(status: 401, body: "").search("example")
            Issue.record("Expected an authentication error")
        } catch { #expect(error.localizedDescription.contains("configure web search")) }
    }
}

private final class SearchURLProtocol: URLProtocol {
    static var status = 200
    static var body = Data()
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "api.tavily.com" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
