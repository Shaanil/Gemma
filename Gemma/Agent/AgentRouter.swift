import Foundation

enum AgentRoute: Equatable {
    case local
    case tool(ToolCall)
    case configureSearch
}

struct ToolRecognition: Equatable {
    let tool: String
    let title: String
    let systemImage: String
}

enum AgentRouter {
    static func recognition(for prompt: String) -> ToolRecognition? {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let routed = route(text)
        if case .tool(let call) = routed { return recognition(forTool: call.tool) }
        if routed == .configureSearch { return .init(tool: "web_search", title: "Web search", systemImage: "magnifyingglass") }

        let lower = text.lowercased()
        let prefixes: [(String, String)] = [
            (#"^(?:open|launch)(?:\s|$)"#, "open_app"),
            (#"^(?:play|start\s+(?:the\s+)?song)(?:\s|$)"#, "play_song"),
            (#"^(?:message|msg|text|sms)(?:\s|$)"#, "compose_message"),
            (#"^(?:send|share)\s+(?:this|it)(?:\s|$)"#, "share_whatsapp"),
            (#"^(?:email|send\s+(?:an\s+)?email)(?:\s|$)"#, "compose_email"),
            (#"^(?:call|phone|facetime)(?:\s|$)"#, "call_contact"),
            (#"^(?:terminal|open\s+terminal)(?:\s|$)"#, "open_terminal"),
            (#"^(?:make|create|write)\s+(?:a\s+)?(?:temp|temporary|action)(?:\s|$)"#, "action_file"),
            (#"^(?:calculate|compute)(?:\s|$)"#, "calculator"),
            (#"^(?:search|google|look\s+up)(?:\s|$)"#, "web_search")
        ]
        for (pattern, tool) in prefixes where matches(pattern, lower) { return recognition(forTool: tool) }
        return nil
    }

    private static func recognition(forTool tool: String) -> ToolRecognition? {
        let values: [String: (String, String)] = [
            "open_app": ("Open app", "app.badge"),
            "play_song": ("Music", "music.note"),
            "compose_message": ("Messages", "message.fill"),
            "share_whatsapp": ("WhatsApp share", "bubble.left.and.bubble.right.fill"),
            "compose_email": ("Mail", "envelope.fill"),
            "call_contact": ("Call", "phone.fill"),
            "open_terminal": ("Terminal", "terminal.fill"),
            "action_file": ("Action file", "doc.badge.plus"),
            "calculator": ("Calculator", "function"),
            "date_time": ("Date & time", "calendar"),
            "web_search": ("Web search", "magnifyingglass")
        ]
        guard let value = values[tool] else { return nil }
        return ToolRecognition(tool: tool, title: value.0, systemImage: value.1)
    }

    static func route(_ prompt: String) -> AgentRoute {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"^(?:please\s+)?(?:can|could|would)\s+you\s+|^please\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
        let lower = text.lowercased().replacingOccurrences(of: "’", with: "'")
        if ["configure web search", "set up web search", "change search key"].contains(lower) { return .configureSearch }
        if let request = capture(#"^(?:open\s+)?terminal(?:\s+(?:for|with|at|on))?\s*(.*)$"#, text),
           lower.hasPrefix("terminal") || lower.hasPrefix("open terminal") {
            return .tool(ToolCall(tool: "open_terminal", arguments: ["request": request.isEmpty ? "Open a terminal workspace for Gemma actions." : request]))
        }
        if let request = capture(#"^(?:make|create|write)\s+(?:a\s+)?(?:temp|temporary|action)\s+file(?:\s+(?:for|with))?\s*(.*)$"#, text) {
            return .tool(ToolCall(tool: "action_file", arguments: ["request": request.isEmpty ? text : request]))
        }
        if let song = capture(#"^(?:play|start)\s+(?:(?:the\s+)?song\s+)?(.+?)(?:\s+(?:on|in)\s+(?:music|apple music))?[.!?]?$"#, text),
           lower.hasPrefix("play ") || lower.hasPrefix("start the song ") || lower.hasPrefix("start song ") {
            let excluded = song.lowercased().range(of: #"\b(game|video|movie|podcast|timer)\b"#, options: .regularExpression) != nil
            if !excluded { return .tool(ToolCall(tool: "play_song", arguments: ["song": song])) }
        }
        if let message = messageCommand(text) {
            return .tool(ToolCall(tool: "compose_message", arguments: ["message": message]))
        }
        if let recipient = whatsAppShareCommand(text) {
            return .tool(ToolCall(tool: "share_whatsapp", arguments: ["recipient": recipient]))
        }
        if let email = emailCommand(text) {
            return .tool(ToolCall(tool: "compose_email", arguments: ["email": email]))
        }
        if let target = capture(#"^(?:call|phone|facetime(?: audio)?)\s+(.+?)[.!?]?$"#, text) {
            return .tool(ToolCall(tool: "call_contact", arguments: ["target": target]))
        }
        if let app = capture(#"^(?:open|launch)\s+([\p{L}\p{N} ._-]{1,80})[.!?]?$"#, text) {
            let name = app.trimmingCharacters(in: CharacterSet(charactersIn: ".!? "))
                .replacingOccurrences(of: #"\s+please$"#, with: "", options: [.regularExpression, .caseInsensitive])
            return .tool(ToolCall(tool: "open_app", arguments: ["name": name]))
        }
        if let expression = arithmetic(lower) {
            return .tool(ToolCall(tool: "calculator", arguments: ["expression": expression]))
        }
        let datePattern = #"^(?:(?:what(?:'s| is)|tell me)\s+)?(?:(?:the|today's|current)\s+)?(?:date|time|day)(?:\s+(?:is it|today|tomorrow|yesterday|now))?[?.!]?$"#
        if matches(datePattern, lower) || matches(#"^what (?:date|day) is (?:it|today|tomorrow|yesterday|next (?:monday|tuesday|wednesday|thursday|friday|saturday|sunday))[?.!]?$"#, lower) {
            return .tool(ToolCall(tool: "date_time", arguments: ["request": lower]))
        }
        if let query = capture(#"^(?:search(?: the web)?(?: for)?|look up|google)\s+(.+)$"#, text) {
            return search(query)
        }
        // Explicit local tasks take precedence over keywords in the text being processed.
        if RecipePlanner.shouldPlan(text) { return .local }
        // Require a question about changing facts, not just any mention of “today”.
        let freshness = matches(#"\b(latest|current|today|yesterday|this week|right now|recent)\b"#, lower)
        let question = matches(#"^(what|what's|who|who's|when|where|how|is|are|has|have|did|does|tell me|show me)\b"#, lower)
        let writing = matches(#"\b(rewrite|translate|summarize|poem|story|essay|email|my |i feel|i am)\b"#, lower)
        if (freshness && question && !writing) || matches(#"\b(news|stock price|exchange rate|weather forecast)\b"#, lower) {
            return search(text)
        }
        return .local
    }

    static func arithmetic(_ prompt: String) -> String? {
        var text = prompt
        for prefix in ["what's ", "what is ", "calculate ", "compute "] {
            if text.hasPrefix(prefix) { text.removeFirst(prefix.count); break }
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " ?="))
        // Only strip valid thousands separators, so “1,5” isn't silently treated as 15.
        text = text.replacingOccurrences(of: #"(?<=\d),(?=\d{3}(?:\D|$))"#, with: "", options: .regularExpression)
        if let regex = try? NSRegularExpression(pattern: #"^([\d.]+)%\s+of\s+([\d.]+)$"#),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let a = Range(match.range(at: 1), in: text), let b = Range(match.range(at: 2), in: text) {
            return "(\(text[a])/100)*\(text[b])"
        }
        guard matches(#"^[\d.\s+*/×÷−%()\-]+$"#, text), text.contains(where: { $0.isNumber }) else { return nil }
        return text
    }

    private static func search(_ query: String) -> AgentRoute {
        .tool(ToolCall(tool: "web_search", arguments: ["query": query]))
    }

    private static func messageCommand(_ text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"^(?:send\s+)?(?:a\s+)?(?:message|msg|text|sms)\s+(?:to\s+)?(.+?)(?:\s+(?:saying|that says|with message)|\s*:\s*)(.+)$"#, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let recipient = Range(match.range(at: 1), in: text),
              let body = Range(match.range(at: 2), in: text) else {
            return capture(#"^(?:send\s+)?(?:a\s+)?(?:message|msg|text|sms)\s+(?:to\s+)?(.+?)[.!?]?$"#, text)
        }
        return String(text[recipient]).trimmingCharacters(in: .whitespacesAndNewlines) + "\n" +
            String(text[body]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func whatsAppShareCommand(_ text: String) -> String? {
        capture(#"^(?:send|share)\s+(?:this|it)\s+(?:(?:to|with)\s+)?(.+?)\s+(?:on|through|via)\s+whatsapp[.!?]?$"#, text)
            ?? capture(#"^(?:send|share)\s+(?:this|it)\s+(?:to|with)\s+(.+?)[.!?]?$"#, text)
    }

    private static func emailCommand(_ text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"^(?:send\s+)?(?:an\s+)?email\s+(?:to\s+)?(\S+)(?:\s+(?:subject|about)\s+(.+?))?(?:\s+(?:saying|that says|with body)|\s*:\s*)(.+)$"#, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let recipient = Range(match.range(at: 1), in: text),
              let body = Range(match.range(at: 3), in: text) else {
            if let recipient = capture(#"^(?:send\s+)?(?:an\s+)?email\s+(?:to\s+)?(\S+)[.!?]?$"#, text) {
                return recipient
            }
            return nil
        }
        let subject = Range(match.range(at: 2), in: text).map { String(text[$0]).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        return [String(text[recipient]).trimmingCharacters(in: .whitespacesAndNewlines), subject,
                String(text[body]).trimmingCharacters(in: .whitespacesAndNewlines)].joined(separator: "\n")
    }

    private static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func capture(_ pattern: String, _ text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}
