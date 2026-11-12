import Foundation
import Combine
import AppKit

@MainActor
final class ChatStore: ObservableObject {
    static let shared = ChatStore()
    @Published var draft = ""
    @Published private(set) var answer = ""
    @Published private(set) var isLoading = false
    @Published private(set) var status = ""
    @Published private(set) var sources: [WebSource] = []
    @Published var needsSearchKey = false
    @Published var includeClipboard = false
    @Published private(set) var requestHistory: [String]
    private var task: Task<Void, Never>?
    private var requestID: UUID?
    private let agent: AgentCore
    private let historyStore: RequestHistoryStore
    let externalImport: ExternalRecipeImport
    private var importTask: Task<Void, Never>?

    struct ToolShortcut: Identifiable {
        var id: String { command }
        let title: String
        let detail: String
        let command: String
    }

    var toolShortcuts: [ToolShortcut] {
        [ToolShortcut(title: "Calculate", detail: "Arithmetic without the model", command: "calculate "),
         .init(title: "Mac workflows", detail: "Useful patterns for Mac + LLM work", command: "workflows"),
         .init(title: "Request history", detail: "Review and reuse your last 50 typed requests", command: "/history"),
         .init(title: "Explain clipboard", detail: "Turn on clipboard, then explain copied text", command: "explain this"),
         .init(title: "Fix clipboard", detail: "Turn on clipboard, then propose a fix", command: "fix this"),
         .init(title: "Task cycle", detail: "Plan action, sub-workstreams, and validation", command: "build a task cycle for "),
         .init(title: "Open Mac app", detail: "Launch an installed application", command: "open "),
         .init(title: "Play song", detail: "Searches your Music library first", command: "play "),
         .init(title: "Message", detail: "Open a Messages draft", command: "message NAME saying "),
         .init(title: "Share clipboard item", detail: "Send a copied file or link through WhatsApp", command: "send this to "),
         .init(title: "Email", detail: "Open a Mail draft", command: "email ADDRESS subject SUBJECT saying "),
         .init(title: "Call", detail: "Open the Mac call handoff", command: "call "),
         .init(title: "Action file", detail: "Create a project action note", command: "make a temp file for "),
         .init(title: "Terminal", detail: "Open Terminal in the action workspace", command: "terminal "),
         .init(title: "Search the web", detail: "Sources and a local summary · requires Tavily", command: "search for "),
         .init(title: "Count words", detail: "Paste text after the colon", command: "count words: "),
         .init(title: "Remove duplicate lines", detail: "Paste lines after the colon", command: "deduplicate: "),
         .init(title: "Create reusable tool", detail: "Describe a calculation or text task", command: "Create a tool called ")]
        + agent.recipes.recipes.map { .init(title: $0.name, detail: $0.summary, command: "run \($0.name): ") }
    }

    func stop() {
        task?.cancel()
        task = nil
        requestID = nil
        isLoading = false
        status = ""
        cancelImport()
    }

    init(agent: AgentCore? = nil, historyStore: RequestHistoryStore = RequestHistoryStore()) {
        let agent = agent ?? AgentCore()
        self.agent = agent
        self.historyStore = historyStore
        self.requestHistory = historyStore.load()
        self.externalImport = agent.makeExternalImport()
    }

    func previewExternalTool(_ source: WebSource) {
        cancelImport()
        importTask = Task { await externalImport.prepare(source: source) }
    }

    func approveExternalTool(_ id: UUID) {
        importTask = Task { await externalImport.approve(candidateID: id) }
    }

    func cancelImport() {
        importTask?.cancel()
        importTask = nil
        externalImport.cancel()
    }

    func send() {
        let rawPrompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = Self.prompt(rawPrompt, includingClipboard: includeClipboard)
        guard !prompt.isEmpty else { return }
        if !["/tools", "/history"].contains(rawPrompt.lowercased()) {
            requestHistory = historyStore.record(rawPrompt)
        }
        cancelImport()
        task?.cancel()
        let id = UUID()
        requestID = id
        answer = ""
        sources = []
        needsSearchKey = false
        isLoading = true
        task = Task {
            do {
                try await agent.respond(to: prompt, status: { value in
                    guard self.requestID == id else { return }
                    self.status = value
                }, sources: { value in
                    guard self.requestID == id else { return }
                    self.sources = value
                }) { chunk in
                    guard self.requestID == id else { return }
                    self.answer += chunk
                }
            } catch {
                guard requestID == id, !Task.isCancelled else { return }
                answer = (error as? URLError)?.code == .cannotConnectToHost
                    ? "Open Ollama on your Mac, then press Return to try again."
                    : error.localizedDescription
                if case AssistantError.searchKeyRequired = error { needsSearchKey = true }
            }
            guard requestID == id else { return }
            isLoading = false
            status = ""
            task = nil
        }
    }

    func clearHistory() {
        historyStore.clear()
        requestHistory = []
    }

    func connectSearch(_ key: String) {
        do {
            try SearchCredentials.save(key)
            needsSearchKey = false
            if AgentRouter.route(draft) == .configureSearch { answer = "Web search is connected. Ask a question or type “search for …”." }
            else { send() }
        } catch { answer = error.localizedDescription }
    }

    static func prompt(_ rawPrompt: String, includingClipboard: Bool) -> String {
        guard includingClipboard,
              let clipboard = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !clipboard.isEmpty else { return rawPrompt }
        let budget = max(0, 11_500 - rawPrompt.count)
        let clipped = clipboard.count > budget ? String(clipboard.prefix(budget)) + "\n\n[Clipboard truncated]" : clipboard
        if rawPrompt.contains("{{clipboard}}") {
            return rawPrompt.replacingOccurrences(of: "{{clipboard}}", with: clipped)
        }
        let lower = rawPrompt.lowercased()
        let clipboardAsInput = lower.range(of: #"^(count words|count characters|deduplicate|remove duplicate|sort lines|uppercase|lowercase|slugify|summarize|summarise|rewrite|translate|explain|review|fix)\b"#,
            options: .regularExpression) != nil
        if clipboardAsInput && !rawPrompt.contains(":") {
            return "\(rawPrompt):\n\(clipped)"
        }
        return """
        Request: \(rawPrompt)

        Clipboard:
        \(clipped)
        """
    }
}
