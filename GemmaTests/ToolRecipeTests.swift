import Foundation
import Testing
@testable import Gemma

@MainActor
struct ToolRecipeTests {
    private let fahrenheit = ToolRecipe(name: "fahrenheit", summary: "Convert Celsius to Fahrenheit",
        steps: [.init(operation: .calculate, template: "({{input}})*9/5+32")])

    @Test func questionsAboutToolsDoNotCreateTools() {
        for question in ["What is a conversion tool?", "Explain a workflow", "Which tool should I use?", "How do I convert inches?"] {
            #expect(!RecipePlanner.shouldPlan(question))
        }
        for command in ["uppercase: hello", "lowercase: HELLO", "deduplicate: a\na", "Create a tool called tidy that sorts lines"] {
            #expect(RecipePlanner.shouldPlan(command))
        }
    }

    @Test func textPayloadCannotChangeOperationNameOrRoute() async throws {
        let request = "count words: duplicate lines named unwanted weather forecast"
        #expect(AgentRouter.route(request) == .local)
        let plan = try #require(RecipePlanner.fastProposal(request))
        #expect(plan.name == "word-count")
        #expect(plan.steps.map(\.operation) == [.word_count])
        #expect(plan.input == "duplicate lines named unwanted weather forecast")
        let runner = ToolRecipeRunner(generate: { _, _, _ in Issue.record("Unexpected model call") })
        #expect(try await runner.run(plan.recipe, input: plan.input, status: { _ in }) == "6")
        let upper = try #require(RecipePlanner.fastProposal("uppercase: convert 25 celsius to fahrenheit"))
        #expect(upper.steps.map(\.operation) == [.uppercase])
        #expect(try await runner.run(upper.recipe, input: upper.input, status: { _ in }) == "CONVERT 25 CELSIUS TO FAHRENHEIT")
    }

    @Test func deduplicationShorthandWorksWithoutModel() async throws {
        let plan = try #require(RecipePlanner.fastProposal("deduplicate: a\nb\na"))
        let runner = ToolRecipeRunner(generate: { _, _, _ in Issue.record("Unexpected model call") })
        #expect(try await runner.run(plan.recipe, input: plan.input, status: { _ in }) == "a\nb")
    }

    @Test func missingInputDoesNotSilentlySaveATool() async throws {
        let suite = "MissingInputTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ToolRecipeStore(defaults: defaults)
        let agent = AgentCore(recipes: store)
        var answer = ""
        try await agent.respond(to: "count words", status: { _ in }, sources: { _ in }, chunk: { answer += $0 })
        #expect(answer.contains("after a colon"))
        #expect(store.recipes.isEmpty)
    }

    @Test func commonRecipesAreCompiledWithNoInventedInput() throws {
        #expect(!RecipePlanner.shouldPlan("Can you explain DNS simply?"))
        #expect(RecipePlanner.shouldPlan("Could you convert 25 Celsius to Fahrenheit?"))
        #expect(AgentRouter.route("Can you open Safari?") == .tool(ToolCall(tool: "open_app", arguments: ["name": "Safari"])))
        let tidy = try #require(RecipePlanner.fastProposal("Create a tool called tidy that removes duplicate lines then sorts them"))
        #expect(tidy.name == "tidy")
        #expect(tidy.input.isEmpty)
        #expect(tidy.steps.map(\.operation) == [.unique_lines, .sort_lines])
        let celsius = try #require(RecipePlanner.fastProposal("Create a tool called celsius that converts Fahrenheit to Celsius"))
        #expect(celsius.steps.first?.template == "({{input}}-32)*5/9")
        let polish = try #require(RecipePlanner.fastProposal("Create a tool called polish to rewrite text professionally"))
        #expect(polish.input.isEmpty)
        #expect(polish.steps.first?.operation == .transform)
        let tax = try #require(RecipePlanner.fastProposal("Create a tool called vat that adds 18 percent tax to a price"))
        #expect(try Calculator.evaluate(ToolRecipeRunner.render(tax.steps[0].template, input: "100", previous: "")) == 118)
        let inches = try #require(RecipePlanner.fastProposal("Convert 10 inches to centimeters"))
        #expect(inches.input == "10")
        #expect(abs(try Calculator.evaluate(ToolRecipeRunner.render(inches.steps[0].template, input: inches.input, previous: "")) - 25.4) < 0.000001)
        #expect(RecipePlanner.missingCapabilityGuidance("Remind me tomorrow")?.contains("open Reminders") == true)
    }

    @Test func convertsAndChainsWithoutInference() async throws {
        let runner = ToolRecipeRunner(generate: { _, _, _ in Issue.record("Unexpected model call") })
        #expect(try await runner.run(fahrenheit, input: "25", status: { _ in }) == "77")
        #expect(try await runner.run(fahrenheit, input: "-40", status: { _ in }) == "-40")
        let tidy = ToolRecipe(name: "tidy", summary: "Deduplicate and sort",
            steps: [.init(operation: .unique_lines, template: "{{input}}"), .init(operation: .sort_lines, template: "{{previous}}")])
        #expect(try await runner.run(tidy, input: "zebra\napple\nzebra", status: { _ in }) == "apple\nzebra")
    }

    @Test func rejectsUnsafeOrBrokenTemplates() {
        for template in ["system({{input}})", "{{input}} +", "{{file}} + {{input}}", "{{previous}} + 1"] {
            let recipe = ToolRecipe(name: "bad-tool", summary: "Invalid", steps: [.init(operation: .calculate, template: template)])
            #expect(throws: (any Error).self) { try recipe.validated() }
        }
        let tooMany = ToolRecipe(name: "loop", summary: "Too many", steps: Array(repeating: .init(operation: .uppercase, template: "{{input}}"), count: 4))
        #expect(throws: (any Error).self) { try tooMany.validated() }
        let discarded = ToolRecipe(name: "discarded", summary: "Discarded result", steps: [
            .init(operation: .uppercase, template: "{{input}}"), .init(operation: .lowercase, template: "{{input}}")])
        #expect(throws: (any Error).self) { try discarded.validated() }
        let unknown = Data(#"{"name":"bad","summary":"bad","steps":[{"operation":"execute_shell","template":"{{input}}"}]}"#.utf8)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(ToolRecipe.self, from: unknown) }
    }

    @Test func runtimeErrorsRemainErrors() async throws {
        let recipe = ToolRecipe(name: "reciprocal", summary: "Reciprocal", steps: [.init(operation: .calculate, template: "1/({{input}})")])
        _ = try recipe.validated()
        let runner = ToolRecipeRunner(generate: { _, _, _ in })
        await #expect(throws: (any Error).self) { try await runner.run(recipe, input: "0", status: { _ in }) }
    }

    @Test func templateExpansionDoesNotReinterpretUserText() {
        #expect(ToolRecipeRunner.render("{{input}} / {{previous}}", input: "{{previous}}", previous: "SECRET") == "{{previous}} / SECRET")
        #expect(ToolRecipeRunner.render("{{input}} {{input}}", input: "café 🐱", previous: "") == "café 🐱 café 🐱")
    }

    @Test func savesReloadsAndRemovesDefinitionsOnly() throws {
        let name = "RecipeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let store = ToolRecipeStore(defaults: defaults)
        _ = try store.save(fahrenheit)
        let restored = ToolRecipeStore(defaults: defaults)
        #expect(restored.recipes == [fahrenheit])
        #expect(restored.invocation("run fahrenheit 25")?.1 == "25")
        #expect(restored.invocation("fahrenheit: 25")?.1 == "25")
        #expect(restored.invocation("fahrenheit-explanation") == nil)
        #expect(try restored.remove("fahrenheit"))
        #expect(ToolRecipeStore(defaults: defaults).recipes.isEmpty)
    }

    @Test func conflictingDefinitionDoesNotOverwriteExistingTool() throws {
        let name = "RecipeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let store = ToolRecipeStore(defaults: defaults)
        _ = try store.save(fahrenheit)
        let conflicting = ToolRecipe(name: "fahrenheit", summary: "Different", steps: [.init(operation: .uppercase, template: "{{input}}")])
        #expect(throws: (any Error).self) { try store.save(conflicting) }
        #expect(store.recipes == [fahrenheit])
    }

    @Test func agentCreatesRecipeAndReusesItWithoutPlanningAgain() async throws {
        let name = "RecipeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let store = ToolRecipeStore(defaults: defaults)
        var plans = 0
        let agent = AgentCore(generate: { _, _, _ in Issue.record("Unexpected model call") }, recipes: store, propose: { _ in
            plans += 1
            return RecipeProposal(name: fahrenheit.name, summary: fahrenheit.summary, input: "25", steps: fahrenheit.steps, message: "")
        })
        var answer = ""
        try await agent.respond(to: "Convert 25 Celsius to Fahrenheit", status: { _ in }, sources: { _ in }, chunk: { answer += $0 })
        #expect(answer.hasPrefix("77\n"))
        #expect(store.recipes.count == 1)
        answer = ""
        try await agent.respond(to: "fahrenheit 100", status: { _ in }, sources: { _ in }, chunk: { answer += $0 })
        #expect(answer == "212")
        #expect(plans == 1)
    }

    @Test func failedExecutionDoesNotSaveRecipe() async throws {
        let name = "RecipeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let store = ToolRecipeStore(defaults: defaults)
        let agent = AgentCore(recipes: store, propose: { _ in
            RecipeProposal(name: "divide", summary: "Divide", input: "0", steps: [.init(operation: .calculate, template: "1/{{input}}")], message: "")
        })
        await #expect(throws: (any Error).self) {
            try await agent.respond(to: "create a division tool", status: { _ in }, sources: { _ in }, chunk: { _ in })
        }
        #expect(store.recipes.isEmpty)
    }
}
