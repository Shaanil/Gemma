import Foundation

enum OllamaService {
    private static let model = "qwen3:1.7b"
    private static var usesQwenThinking: Bool { model.lowercased().contains("qwen3") }

    @MainActor
    static func structured(prompt: String, system: String, schema: [String: Any]) async throws -> Data {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/chat")!, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = [
            "model": model, "stream": false, "format": schema, "keep_alive": "5m",
            "options": ["num_ctx": 4096, "num_predict": 700, "temperature": 0],
            "messages": [
                ["role": "system", "content": systemPrompt(system, structured: true)],
                ["role": "user", "content": userPrompt(prompt)]
            ]
        ]
        if usesQwenThinking { body["think"] = false }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 100_000 else {
            throw AssistantError.message("Ollama couldn't build the tool. Check that \(model) is running, then try a simpler description.")
        }
        let decoded = try JSONDecoder().decode(StreamResponse.self, from: data)
        guard decoded.done == true, let content = decoded.message?.content else { throw ToolRecipe.invalid }
        let cleaned = cleanedStructuredContent(content)
        guard cleaned.utf8.count <= 16_000 else { throw ToolRecipe.invalid }
        return Data(cleaned.utf8)
    }

    struct ServiceError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
    struct StreamResponse: Decodable {
        struct Message: Decodable { let content: String? }
        let message: Message?
        let done: Bool?
        let error: String?
    }
    private struct RequestBody: Encodable {
        struct Message: Encodable { let role: String; let content: String }
        let model: String
        let messages: [Message]
        let think: Bool?
        let stream = true
        let keep_alive = "5m"
        let options = Options()
        struct Options: Encodable {
            let num_ctx = 4096
            let num_predict = 512
            let temperature = 0.3
        }
    }
    @MainActor
    static func stream(prompt: String, system: String = "Answer clearly and concisely.", onChunk: (String) -> Void) async throws {
        let start = Date()
        var request = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/chat")!, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(RequestBody(
            model: model,
            messages: [
                RequestBody.Message(role: "system", content: systemPrompt(system)),
                RequestBody.Message(role: "user", content: userPrompt(prompt))
            ],
            think: usesQwenThinking ? false : nil
        ))
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200...299).contains(http.statusCode) else {
            var body = ""
            for try await line in bytes.lines { body += line; if body.count > 4096 { break } }
            let detail = (try? JSONDecoder().decode(StreamResponse.self, from: Data(body.utf8)))?.error
            throw ServiceError(message: detail ?? "Ollama returned HTTP \(http.statusCode). Check that \(model) is installed, then press Return to try again.")
        }
        var receivedContent = false
        var filter = ThinkingTagFilter()
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard !line.isEmpty else { continue }
            let chunk = try JSONDecoder().decode(StreamResponse.self, from: Data(line.utf8))
            if let error = chunk.error { throw ServiceError(message: error) }
            if let content = chunk.message?.content, !content.isEmpty {
                let visible = filter.consume(content)
                if !receivedContent, !visible.isEmpty {
                    #if DEBUG
                    NSLog("Gemma time-to-first-token=%.3fs", Date().timeIntervalSince(start))
                    #endif
                    receivedContent = true
                }
                if !visible.isEmpty { onChunk(visible) }
            }
            if chunk.done == true {
                let remaining = filter.finish()
                if !remaining.isEmpty {
                    receivedContent = true
                    onChunk(remaining)
                }
                guard receivedContent else { throw ServiceError(message: "The model returned no answer. Press Return to try again.") }
                return
            }
        }
        throw ServiceError(message: "The response ended early. Press Return to try again.")
    }

    private static func systemPrompt(_ system: String, structured: Bool = false) -> String {
        guard usesQwenThinking else { return system }
        let finalOnly = "Return only the final answer. Do not include hidden reasoning, analysis, or <think> tags."
        let jsonOnly = "For JSON responses, return exactly one JSON object and no markdown or explanatory text."
        return structured ? "\(system)\n\(finalOnly)\n\(jsonOnly)" : "\(system)\n\(finalOnly)"
    }

    private static func userPrompt(_ prompt: String) -> String {
        usesQwenThinking ? "/no_think\n\(prompt)" : prompt
    }

    static func cleanedStructuredContent(_ content: String) -> String {
        let noThinking = ThinkingTagFilter.strip(content).trimmingCharacters(in: .whitespacesAndNewlines)
        let unfenced = stripMarkdownFence(noThinking).trimmingCharacters(in: .whitespacesAndNewlines)
        return firstJSONObject(in: unfenced) ?? unfenced
    }

    private static func stripMarkdownFence(_ text: String) -> String {
        guard text.hasPrefix("```") else { return text }
        var lines = text.components(separatedBy: .newlines)
        guard !lines.isEmpty else { return text }
        lines.removeFirst()
        if lines.last?.trimmingCharacters(in: .whitespacesAndNewlines) == "```" { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    private static func firstJSONObject(in text: String) -> String? {
        guard let start = text.firstIndex(of: "{") else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < text.endIndex {
            let character = text[index]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = inString
            } else if character == "\"" {
                inString.toggle()
            } else if !inString {
                if character == "{" {
                    depth += 1
                } else if character == "}" {
                    depth -= 1
                    if depth == 0 { return String(text[start...index]) }
                }
            }
            index = text.index(after: index)
        }
        return nil
    }

    struct ThinkingTagFilter {
        private var buffer = ""
        private var insideThinking = false

        mutating func consume(_ text: String) -> String {
            buffer += text
            var output = ""
            while !buffer.isEmpty {
                if insideThinking {
                    guard let close = buffer.range(of: "</think>", options: [.caseInsensitive]) else {
                        buffer = Self.possibleClosingTagSuffix(in: buffer)
                        return output
                    }
                    buffer.removeSubrange(buffer.startIndex..<close.upperBound)
                    insideThinking = false
                    continue
                }
                guard let open = buffer.range(of: "<think", options: [.caseInsensitive]) else {
                    let held = Self.possibleOpeningTagSuffix(in: buffer)
                    output += String(buffer.dropLast(held.count))
                    buffer = held
                    return output
                }
                output += String(buffer[..<open.lowerBound])
                guard let tagEnd = buffer[open.lowerBound...].firstIndex(of: ">") else {
                    buffer = String(buffer[open.lowerBound...])
                    return output
                }
                buffer.removeSubrange(buffer.startIndex...tagEnd)
                insideThinking = true
            }
            return output
        }

        mutating func finish() -> String {
            defer { buffer = "" }
            return insideThinking ? "" : buffer
        }

        static func strip(_ text: String) -> String {
            var filter = ThinkingTagFilter()
            return filter.consume(text) + filter.finish()
        }

        private static func possibleOpeningTagSuffix(in text: String) -> String {
            longestSuffix(in: text, matchingPrefixOf: "<think")
        }

        private static func possibleClosingTagSuffix(in text: String) -> String {
            longestSuffix(in: text, matchingPrefixOf: "</think>")
        }

        private static func longestSuffix(in text: String, matchingPrefixOf token: String) -> String {
            let maxLength = min(text.count, token.count - 1)
            guard maxLength > 0 else { return "" }
            for length in stride(from: maxLength, through: 1, by: -1) {
                let suffix = String(text.suffix(length))
                let prefix = String(token.prefix(length))
                if suffix.lowercased() == prefix.lowercased() { return suffix }
            }
            return ""
        }
    }
}
