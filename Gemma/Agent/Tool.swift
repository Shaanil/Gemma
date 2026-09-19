import Foundation

struct ToolCall: Codable, Equatable {
    let tool: String
    let arguments: [String: String]
}

struct WebSource: Identifiable, Equatable {
    var id: URL { url }
    let title: String
    let url: URL
    let snippet: String
    let publishedDate: String?
}

struct ToolResult {
    let text: String
    var sources: [WebSource] = []
}

enum AssistantError: LocalizedError {
    case message(String)
    case searchKeyRequired

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        case .searchKeyRequired: return "Connect Tavily once to search the web. Your search query is sent to Tavily; summaries run locally."
        }
    }
}

@MainActor
protocol AgentTool {
    var name: String { get }
    var argument: String { get }
    var status: String { get }
    var maxArgumentLength: Int { get }
    func execute(_ value: String) async throws -> ToolResult
}

extension AgentTool {
    var maxArgumentLength: Int { 500 }
}

@MainActor
struct ToolRegistry {
    private let tools: [String: any AgentTool]

    init(_ tools: [any AgentTool]) {
        self.tools = Dictionary(uniqueKeysWithValues: tools.map { ($0.name, $0) })
    }

    func validate(_ call: ToolCall) throws -> (any AgentTool, String) {
        guard let tool = tools[call.tool] else { throw AssistantError.message("That capability is not available.") }
        guard Set(call.arguments.keys) == [tool.argument],
              let value = call.arguments[tool.argument]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty, value.count <= tool.maxArgumentLength else {
            throw AssistantError.message("The request has missing, unexpected, or oversized arguments.")
        }
        return (tool, value)
    }

    func execute(_ call: ToolCall, status: (String) -> Void) async throws -> ToolResult {
        let (tool, value) = try validate(call)
        try Task.checkCancellation()
        status(tool.status)
        let start = Date()
        defer {
            #if DEBUG
            NSLog("Gemma tool=%@ duration=%.3fs", tool.name, Date().timeIntervalSince(start))
            #endif
        }
        return try await tool.execute(value)
    }
}
