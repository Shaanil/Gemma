import Foundation

struct RecipeProposal: Codable {
    let name: String
    let summary: String
    let input: String
    let steps: [ToolRecipe.Step]
    let message: String

    var recipe: ToolRecipe { ToolRecipe(name: name, summary: summary, steps: steps) }
}

enum RecipePlanner {
    static func requestedName(_ prompt: String) -> String? {
        capture(#"\b(?:called|named)\s+[\"“']?([a-z][a-z0-9-]{1,39})"#, prompt.lowercased())
    }

    /// Common requests are compiled directly; no model arithmetic or guessed sample input.
    static func fastProposal(_ request: String) -> RecipeProposal? {
        let description = request.components(separatedBy: ":").first ?? request
        let lower = description.lowercased()
        let defining = lower.range(of: #"\b(create|build|make)\b.*\b(tool|workflow)\b"#, options: .regularExpression) != nil
        var steps: [ToolRecipe.Step] = []
        var name = ""
        var summary = ""
        let input = defining ? "" : capture(#"[-+]?\d+(?:\.\d+)?"#, description, group: 0) ?? ""
        if let conversion = conversionProposal(description) { return conversion }
        if let rate = capture(#"\b(\d+(?:\.\d+)?)\s*(?:%|percent)"#, lower),
           lower.range(of: #"\b(tax|discount|increase|decrease|markup|tip)\b"#, options: .regularExpression) != nil {
            let decrease = lower.contains("discount") || lower.contains("decrease")
            let amountOnly = lower.contains("amount only") || lower.contains("tax amount") || lower.contains("tip amount")
            name = decrease ? "discount-\(rate.replacingOccurrences(of: ".", with: "-"))" : "add-\(rate.replacingOccurrences(of: ".", with: "-"))-percent"
            summary = amountOnly ? "Calculate \(rate) percent of a value" : "\(decrease ? "Decrease" : "Increase") a value by \(rate) percent"
            steps = [.init(operation: .calculate, template: amountOnly ? "({{input}})*\(rate)/100" : "({{input}})*(1\(decrease ? "-" : "+")\(rate)/100)")]
            let value = defining ? "" : capture(#"\b(?:to|from|on|of)\s+([-+]?\d+(?:\.\d+)?)"#, lower) ?? ""
            return RecipeProposal(name: requestedName(description) ?? name, summary: summary, input: value, steps: steps, message: "")
        } else if lower.contains("celsius") && lower.contains("fahrenheit") {
            let fromCelsius = lower.range(of: "celsius", options: .backwards)!.lowerBound < lower.range(of: "fahrenheit", options: .backwards)!.lowerBound
            name = fromCelsius ? "celsius-to-fahrenheit" : "fahrenheit-to-celsius"
            summary = fromCelsius ? "Convert Celsius to Fahrenheit" : "Convert Fahrenheit to Celsius"
            steps = [.init(operation: .calculate, template: fromCelsius ? "({{input}})*9/5+32" : "({{input}}-32)*5/9")]
        } else if lower.contains("deduplicate") || lower.contains("remove duplicates") || (lower.contains("duplicate") && lower.contains("line")) {
            name = "unique-lines"; summary = "Remove duplicate lines"
            steps = [.init(operation: .unique_lines, template: "{{input}}")]
            if lower.contains("sort") { steps.append(.init(operation: .sort_lines, template: "{{previous}}")); summary += " and sort them" }
        } else if lower.contains("slug") {
            name = "slugify"; summary = "Turn text into an ASCII URL slug"
            steps = [.init(operation: .slugify, template: "{{input}}")]
        } else if lower.contains("count") && (lower.contains("word") || lower.contains("character")) {
            let words = lower.contains("word")
            name = words ? "word-count" : "character-count"; summary = words ? "Count whitespace-separated words" : "Count characters"
            steps = [.init(operation: words ? .word_count : .character_count, template: "{{input}}")]
        } else if lower.contains("uppercase") || lower.contains("lowercase") {
            let upper = lower.contains("uppercase")
            name = upper ? "uppercase" : "lowercase"; summary = "Convert text to \(name)"
            steps = [.init(operation: upper ? .uppercase : .lowercase, template: "{{input}}")]
        } else if lower.contains("sort") && lower.contains("line") {
            name = "sort-lines"; summary = "Sort lines alphabetically"
            steps = [.init(operation: .sort_lines, template: "{{input}}")]
        } else if defining && (lower.contains("professional") || lower.contains("polish")) {
            name = "polish"; summary = "Rewrite text professionally while preserving meaning"
            steps = [.init(operation: .transform, template: "Rewrite professionally, preserving meaning. Return only the rewritten text. Text: {{input}}")]
        } else if defining && (lower.contains("summariz") || lower.contains("summaris")) {
            name = "summarize"; summary = "Summarize text concisely"
            steps = [.init(operation: .transform, template: "Summarize the following text concisely. Text: {{input}}")]
        }
        guard !steps.isEmpty else { return nil }
        let supplied = steps.first?.operation == .calculate ? input : (defining ? "" : request.components(separatedBy: ":").dropFirst().joined(separator: ":").trimmingCharacters(in: .whitespacesAndNewlines))
        return RecipeProposal(name: requestedName(description) ?? name, summary: summary, input: supplied, steps: steps, message: "")
    }

    private static func conversionProposal(_ request: String) -> RecipeProposal? {
        let pattern = #"\bconvert(?:s|ing)?\s+(?:([-+]?\d+(?:\.\d+)?)\s+)?([a-z]+)\s+(?:to|into)\s+([a-z]+)\b"#
        let lower = request.lowercased()
        guard let from = capture(pattern, lower, group: 2), let to = capture(pattern, lower, group: 3) else { return nil }
        // Canonical base units: metres and kilograms. Ratios generate reusable expressions.
        let units: [String: (name: String, category: String, scale: String)] = [
            "inches": ("inches", "length", "0.0254"), "inch": ("inches", "length", "0.0254"),
            "centimeters": ("centimeters", "length", "0.01"), "centimetres": ("centimeters", "length", "0.01"), "cm": ("centimeters", "length", "0.01"),
            "meters": ("meters", "length", "1"), "metres": ("meters", "length", "1"), "m": ("meters", "length", "1"),
            "feet": ("feet", "length", "0.3048"), "foot": ("feet", "length", "0.3048"),
            "miles": ("miles", "length", "1609.344"), "mile": ("miles", "length", "1609.344"),
            "kilometers": ("kilometers", "length", "1000"), "kilometres": ("kilometers", "length", "1000"), "km": ("kilometers", "length", "1000"),
            "pounds": ("pounds", "mass", "0.45359237"), "lb": ("pounds", "mass", "0.45359237"), "lbs": ("pounds", "mass", "0.45359237"),
            "kilograms": ("kilograms", "mass", "1"), "kg": ("kilograms", "mass", "1"), "grams": ("grams", "mass", "0.001"), "g": ("grams", "mass", "0.001")]
        guard let source = units[from], let target = units[to], source.category == target.category else { return nil }
        let defining = lower.range(of: #"\b(create|build|make)\b.*\b(tool|workflow)\b"#, options: .regularExpression) != nil
        return RecipeProposal(name: requestedName(request) ?? "\(source.name)-to-\(target.name)", summary: "Convert \(source.name) to \(target.name)",
            input: defining ? "" : capture(pattern, lower) ?? "",
            steps: [.init(operation: .calculate, template: "({{input}})*\(source.scale)/\(target.scale)")], message: "")
    }

    private static func capture(_ pattern: String, _ text: String, group: Int = 1) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: group), in: text) else { return nil }
        return String(text[range])
    }

    static func missingCapabilityGuidance(_ request: String) -> String? {
        let lower = request.lowercased()
        if lower.range(of: #"\b(remind|reminder|reminders|calendar)\b"#, options: .regularExpression) != nil {
            return "To schedule this, type “open Reminders” or “open Calendar” and add the item there. Gemma doesn't have a reminders/calendar connection yet. I can help draft the title and details if you paste them."
        }
        if lower.range(of: #"\b(send|delete|download|install|rename|move|book)\b"#, options: .regularExpression) != nil {
            return "That action needs a dedicated app connection. Tell me which app you use and I can help with the steps, or ask me to draft the text. Generated tools currently handle local calculations and text transformations."
        }
        if lower.range(of: #"\b(clipboard|file|files|folder|folders|screen)\b"#, options: .regularExpression) != nil {
            return "Paste the relevant text after your request so I can work on it. Generated tools don't have access to your files, clipboard, or screen."
        }
        return nil
    }
    static func shouldPlan(_ prompt: String) -> Bool {
        let description = prompt.components(separatedBy: ":").first ?? prompt
        let lower = description.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: #"^(?:please\s+)?(?:can|could|would)\s+you\s+|^please\s+"#, with: "", options: .regularExpression)
        return lower.range(of: #"^(?:create|build|make)\b.*\b(?:tool|workflow)\b"#, options: .regularExpression) != nil
            || lower.range(of: #"^(?:convert|calculate|compute|count|sort|deduplicate|slugify|uppercase|lowercase|remove duplicates|make .*uppercase|make .*lowercase|send|delete|remind|schedule|download|install|book|rename|move|find my|read my)\b"#, options: .regularExpression) != nil
    }

    static let instructions = """
    Create a reusable tool definition, not an answer. Return JSON with name, summary, steps.
    name: short lowercase-hyphenated name. Use the user's requested name when given.
    Each step has operation and template. At most 3 steps.
    Operations: calculate (+ - * / % parentheses only); transform (local language rewrite/summary/translation); uppercase; lowercase; sort_lines; unique_lines; word_count; character_count; slugify.
    A template is instructions or a formula containing the exact text {{input}}. Keep {{input}} literally in the output; never replace it with sample data. Later steps can use {{previous}}. No other placeholders. Calculate uses only numbers, arithmetic and placeholders. Text utilities use only {{input}} or {{previous}}. Transform is a local writing operation, never an external action.
    Examples:
    Tool called flashcards: {"name":"flashcards","summary":"Make study flashcards","steps":[{"operation":"transform","template":"Make question and answer flashcards from these notes: {{input}}"}]}
    Tool called double: {"name":"double","summary":"Double a number","steps":[{"operation":"calculate","template":"({{input}})*2"}]}
    """

    static var schema: [String: Any] {
        let string: [String: Any] = ["type": "string"]
        return ["type": "object", "additionalProperties": false,
                "required": ["name", "summary", "steps"],
                "properties": ["name": string, "summary": string,
                    "steps": ["type": "array", "minItems": 1, "maxItems": 3, "items": ["type": "object", "additionalProperties": false,
                        "required": ["operation", "template"], "properties": [
                            "operation": ["type": "string", "enum": ToolRecipe.Step.Operation.allCases.map(\.rawValue)],
                            "template": string]]]]]
    }

    @MainActor
    static func propose(_ request: String) async throws -> RecipeProposal {
        let description = request.components(separatedBy: ":").first ?? request
        if let guidance = missingCapabilityGuidance(description) {
            return RecipeProposal(name: "", summary: "", input: "", steps: [], message: guidance)
        }
        if let compiled = fastProposal(request) { return compiled }
        var lastError = ""
        for attempt in 0..<2 {
            let prompt = attempt == 0 ? description : description + "\nThe previous recipe failed validation: " + lastError + ". Return a valid recipe using {{input}}."
            let data = try await OllamaService.structured(prompt: prompt, system: instructions, schema: schema)
            do {
                let proposed = try JSONDecoder().decode(ToolRecipe.self, from: data)
                let defining = description.lowercased().range(of: #"\b(create|build|make)\b.*\b(tool|workflow)\b"#, options: .regularExpression) != nil
                let purpose = capture(#"\bthat\s+(.+)$"#, description) ?? capture(#"\b(?:to|for)\s+(.+)$"#, description)
                var uniqueSteps: [ToolRecipe.Step] = []
                for step in proposed.steps {
                    // Repeating an identical step against original input discards work, not a useful pipeline.
                    if step == uniqueSteps.last && !step.template.contains("{{previous}}") { continue }
                    uniqueSteps.append(step)
                }
                let steps = uniqueSteps.enumerated().map { index, step in
                    if step.operation == .transform, defining, uniqueSteps.count == 1, let purpose {
                        // Preserve constraints such as “five flashcards” from the actual request.
                        return ToolRecipe.Step(operation: .transform, template: "Apply this task to the supplied text: \(purpose)\nText: {{input}}")
                    }
                    return [ToolRecipe.Step.Operation.calculate, .transform].contains(step.operation) ? step :
                        ToolRecipe.Step(operation: step.operation, template: index == 0 ? "{{input}}" : "{{previous}}")
                }
                let summary = steps.count == 1 && steps[0].operation == .transform ? (purpose ?? proposed.summary) : proposed.summary
                let proposal = RecipeProposal(name: requestedName(description) ?? proposed.name, summary: String(summary.prefix(160)),
                    input: defining ? "" : request.components(separatedBy: ":").dropFirst().joined(separator: ":").trimmingCharacters(in: .whitespacesAndNewlines), steps: steps, message: "")
                _ = try proposal.recipe.validated()
                return proposal
            } catch { lastError = error.localizedDescription }
        }
        throw ToolRecipe.invalid
    }
}
