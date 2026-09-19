import Foundation

/// Generated tools are bounded data recipes, never executable source code.
struct ToolRecipe: Codable, Equatable {
    struct Step: Codable, Equatable {
        enum Operation: String, Codable, CaseIterable {
            case calculate, transform, uppercase, lowercase, sort_lines, unique_lines, word_count, character_count, slugify
        }
        let operation: Operation
        let template: String
    }
    let name: String
    let summary: String
    let steps: [Step]

    func validated() throws -> ToolRecipe {
        guard name.range(of: #"^[a-z][a-z0-9-]{1,39}$"#, options: .regularExpression) != nil,
              !Self.reservedNames.contains(name), !summary.isEmpty, summary.count <= 160,
              (1...3).contains(steps.count) else { throw Self.invalid }
        for (index, step) in steps.enumerated() {
            guard !step.template.isEmpty, step.template.count <= 1_200 else { throw Self.invalid }
            let input = step.template.contains("{{input}}")
            let previous = step.template.contains("{{previous}}")
            guard input || previous, index > 0 ? previous : !previous else { throw Self.invalid }
            let literal = step.template.replacingOccurrences(of: "{{input}}", with: "")
                .replacingOccurrences(of: "{{previous}}", with: "")
            guard !literal.contains("{{"), !literal.contains("}}") else { throw Self.invalid }
            if step.operation == .calculate {
                guard literal.allSatisfy({ "0123456789.+-−*/×÷%() \n".contains($0) }) else { throw Self.invalid }
                let syntax = step.template.replacingOccurrences(of: "{{input}}", with: "2")
                    .replacingOccurrences(of: "{{previous}}", with: "3")
                _ = try Calculator.evaluate(syntax, syntaxOnly: true)
            } else if step.operation != .transform {
                // Deterministic text operations only consume a whole input or a prior result.
                guard ["{{input}}", "{{previous}}"].contains(step.template) else { throw Self.invalid }
            }
        }
        return self
    }

    static let reservedNames: Set<String> = ["open", "launch", "search", "google", "calculate", "compute", "configure", "run", "forget", "list", "my", "help"]
    static var invalid: AssistantError { .message("That tool recipe didn't pass validation. Try describing one calculation or text operation, such as “create a tool called fahrenheit that converts Celsius to Fahrenheit”.") }
}

@MainActor
final class ToolRecipeStore {
    static let shared = ToolRecipeStore()
    private let defaults: UserDefaults
    private let key = "generatedToolRecipes.v1"
    private(set) var recipes: [ToolRecipe] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key), data.count <= 300_000,
           let stored = try? JSONDecoder().decode([ToolRecipe].self, from: data) {
            var names: Set<String> = []
            recipes = stored.prefix(50).compactMap { recipe in
                guard let valid = try? recipe.validated(), names.insert(valid.name).inserted else { return nil }
                return valid
            }
        }
    }

    func save(_ recipe: ToolRecipe) throws -> ToolRecipe {
        let recipe = try recipe.validated()
        if let existing = recipes.first(where: { $0.name == recipe.name }) {
            guard existing.steps == recipe.steps else {
                throw AssistantError.message("A tool named \(recipe.name) already exists. Choose another name, or type “forget tool \(recipe.name)” before replacing it.")
            }
            return existing
        }
        guard recipes.count < 50 else { throw AssistantError.message("You have 50 saved tools. Type “my tools”, then “forget tool NAME” to make room.") }
        let updated = recipes + [recipe]
        defaults.set(try JSONEncoder().encode(updated), forKey: key)
        recipes = updated
        return recipe
    }

    func remove(_ name: String) throws -> Bool {
        guard recipes.contains(where: { $0.name == name }) else { return false }
        let updated = recipes.filter { $0.name != name }
        defaults.set(try JSONEncoder().encode(updated), forKey: key)
        recipes = updated
        return true
    }

    func invocation(_ prompt: String) -> (ToolRecipe, String)? {
        var text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("run ") { text.removeFirst(4) }
        for recipe in recipes {
            if text.lowercased() == recipe.name { return (recipe, "") }
            for separator in [" ", ":", "\n"] where text.lowercased().hasPrefix(recipe.name + separator) {
                let value = String(text.dropFirst(recipe.name.count + separator.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                return (recipe, value)
            }
        }
        return nil
    }

    var listing: String {
        guard !recipes.isEmpty else { return "Describe a tool to create one—for example, “Create a tool called fahrenheit that converts Celsius to Fahrenheit”." }
        return recipes.map { "\($0.name) — \($0.summary)\nUse: \($0.name) YOUR INPUT" }.joined(separator: "\n\n")
            + "\n\nRemove one with “forget tool NAME”."
    }
}

@MainActor
struct ToolRecipeRunner {
    let generate: AgentCore.Generate

    func run(_ recipe: ToolRecipe, input: String, status: (String) -> Void) async throws -> String {
        let recipe = try recipe.validated()
        guard !input.isEmpty, input.count <= 12_000 else { throw AssistantError.message("Add the input after the tool name, up to 12,000 characters.") }
        var previous = ""
        for (index, step) in recipe.steps.enumerated() {
            try Task.checkCancellation()
            status("Running \(recipe.name) · \(index + 1)/\(recipe.steps.count)…")
            // A single pass prevents user text containing template syntax from being expanded again.
            let rendered = Self.render(step.template, input: input, previous: previous)
            guard rendered.count <= 14_000 else { throw AssistantError.message("The tool's intermediate result is too long. Try shorter input.") }
            switch step.operation {
            case .calculate:
                previous = String(try Calculator.evaluate(rendered))
                if previous.hasSuffix(".0") { previous.removeLast(2) }
            case .transform:
                previous = ""
                try await generate(rendered, "Transform the supplied text as requested. Return only the result. You have no tools, internet, files, or app access. Do not claim to take external actions.") { previous += $0 }
                guard !previous.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw AssistantError.message("The text transformation returned no result. Press Return to try again.")
                }
            case .uppercase: previous = rendered.uppercased()
            case .lowercase: previous = rendered.lowercased()
            case .sort_lines: previous = rendered.components(separatedBy: .newlines).sorted().joined(separator: "\n")
            case .unique_lines:
                var seen: Set<String> = []
                previous = rendered.components(separatedBy: .newlines).filter { seen.insert($0).inserted }.joined(separator: "\n")
            case .word_count: previous = String(rendered.split(whereSeparator: { $0.isWhitespace }).count)
            case .character_count: previous = String(rendered.count)
            case .slugify:
                previous = rendered.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                    .lowercased().replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            }
            guard previous.count <= 14_000 else { throw AssistantError.message("The tool returned too much text. Try shorter input.") }
        }
        return previous
    }

    static func render(_ template: String, input: String, previous: String) -> String {
        let pattern = #"\{\{(input|previous)\}\}"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return template }
        var result = template
        for match in regex.matches(in: template, range: NSRange(template.startIndex..., in: template)).reversed() {
            guard let range = Range(match.range, in: result), let key = Range(match.range(at: 1), in: template) else { continue }
            result.replaceSubrange(range, with: template[key] == "input" ? input : previous)
        }
        return result
    }
}
