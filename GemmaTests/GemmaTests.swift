import Foundation
import Testing
@testable import Gemma

@MainActor
struct GemmaTests {
    @Test func requestHistoryIsBoundedDeduplicatedAndLocal() throws {
        let suite = "GemmaTests.RequestHistory.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = RequestHistoryStore(defaults: defaults, limit: 3)

        history.record("first request")
        history.record("second request")
        history.record("first request")
        history.record("third request")
        history.record("fourth request")

        #expect(history.load() == ["fourth request", "third request", "first request"])
        history.clear()
        #expect(history.load().isEmpty)
    }

    @Test func emptyPromptDoesNotSend() {
        let store = ChatStore()
        store.draft = "  \n "
        store.send()
        #expect(!store.isLoading)
        #expect(store.answer.isEmpty)
    }

    @Test func stoppingPreventsLateModelOutputFromUpdatingTheAnswer() async {
        var started: CheckedContinuation<Void, Never>?
        var resume: CheckedContinuation<Void, Never>?
        let agent = AgentCore(generate: { _, _, chunk in
            await withCheckedContinuation { continuation in
                resume = continuation
                started?.resume()
            }
            chunk("Late result")
        })
        let store = ChatStore(agent: agent)
        store.draft = "Explain DNS"
        await withCheckedContinuation { continuation in
            started = continuation
            store.send()
        }
        store.stop()
        resume?.resume()
        await Task.yield()
        #expect(!store.isLoading)
        #expect(store.answer.isEmpty)
    }

    @Test func decodesStreamAndOllamaErrors() throws {
        let chunk = try JSONDecoder().decode(OllamaService.StreamResponse.self, from: Data(#"{"message":{"role":"assistant","content":"Hello"},"done":false}"#.utf8))
        #expect(chunk.message?.content == "Hello")
        let failure = try JSONDecoder().decode(OllamaService.StreamResponse.self, from: Data(#"{"error":"model not found"}"#.utf8))
        #expect(failure.error == "model not found")
        let thinkingOnly = try JSONDecoder().decode(OllamaService.StreamResponse.self, from: Data(#"{"message":{"role":"assistant","thinking":"hidden"},"done":false}"#.utf8))
        #expect(thinkingOnly.message != nil)
        #expect(thinkingOnly.message?.content == nil)
    }

    @Test func stripsThinkingTagsAcrossChunks() {
        var filter = OllamaService.ThinkingTagFilter()
        var output = ""
        output += filter.consume("Hello <thi")
        output += filter.consume("nk>hidden")
        output += filter.consume(" notes</think> world")
        output += filter.finish()
        #expect(output == "Hello  world")
    }

    @Test func cleansStructuredJSONFromQwenOutput() throws {
        let raw = """
        <think>
        Work out a plan before answering.
        </think>
        ```json
        {"name":"slugify","summary":"Make slugs","steps":[{"operation":"slugify","template":"{{input}}"}]}
        ```
        """
        let cleaned = OllamaService.cleanedStructuredContent(raw)
        let recipe = try JSONDecoder().decode(ToolRecipe.self, from: Data(cleaned.utf8))
        #expect(recipe.name == "slugify")
        #expect(recipe.steps.first?.operation == .slugify)
    }
}
