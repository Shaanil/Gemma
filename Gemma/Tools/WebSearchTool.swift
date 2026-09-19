import Foundation

protocol SearchProvider {
    func search(_ query: String) async throws -> [WebSource]
}

struct TavilySearchProvider: SearchProvider {
    var session: URLSession = .shared
    var apiKey: () -> String? = { SearchCredentials.load() }
  
    struct Response: Decodable {
        struct Result: Decodable {
            let title: String
            let url: String
            let content: String
            let published_date: String?
        }
        let results: [Result]
    }

    func search(_ query: String) async throws -> [WebSource] {
        guard let key = apiKey(), !key.isEmpty else { throw AssistantError.searchKeyRequired }
        var request = URLRequest(url: URL(string: "https://api.tavily.com/search")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let news = query.range(of: #"\b(news|latest|today|yesterday|announcement)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        var body: [String: Any] = ["query": query, "search_depth": "basic", "max_results": 3,
                                  "include_answer": false, "include_raw_content": false,
                                  "topic": news ? "news" : "general"]
        if news { body["time_range"] = "week" }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch {
            if Task.isCancelled { throw CancellationError() }
            throw AssistantError.message("I couldn’t reach web search. Check your internet connection and try again.")
        }
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 401, 403: throw AssistantError.message("The search key was rejected. Type “configure web search” to replace it.")
        case 429, 432, 433: throw AssistantError.message("The search allowance or rate limit has been reached. Try later or check your Tavily account.")
        default: throw AssistantError.message("The search service is unavailable. Please try again later.")
        }
        guard data.count <= 1_000_000 else { throw AssistantError.message("The search response was too large.") }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        var seen: Set<URL> = []
        return decoded.results.prefix(5).compactMap { result in
            guard let url = URL(string: result.url), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  url.host != nil, url.user == nil, url.password == nil, seen.insert(url).inserted else { return nil }
            return WebSource(title: String(result.title.prefix(160)), url: url,
                             snippet: String(result.content.prefix(900)), publishedDate: result.published_date.map { String($0.prefix(80)) })
        }.prefix(3).map { $0 }
    }
}

struct WebSearchTool: AgentTool {
    let name = "web_search"
    let argument = "query"
    let status = "Searching the web…"
    var provider: any SearchProvider = TavilySearchProvider()

    func execute(_ value: String) async throws -> ToolResult {
        let sources = try await provider.search(value)
        guard !sources.isEmpty else { throw AssistantError.message("No usable search results were found. Try a more specific search.") }
        let text = sources.enumerated().map { index, source in
            "[\(index + 1)] \(source.title)\n\(source.publishedDate ?? "Publication date unavailable")\n\(source.snippet)"
        }.joined(separator: "\n\n")
        return ToolResult(text: text, sources: sources)
    }
}
