 import Foundation

struct CalculatorTool: AgentTool {
    let name = "calculator"
    let argument = "expression"
    let status = "Calculating…"

    func execute(_ value: String) async throws -> ToolResult {
        let result = try Calculator.evaluate(value)
        return ToolResult(text: result.formatted(.number.precision(.significantDigits(1...14))))
    }
}

/// A bounded arithmetic parser. No expression runtime, scripts, variables, or function calls.
enum Calculator {
    static func evaluate(_ expression: String, syntaxOnly: Bool = false) throws -> Double {
        guard expression.count <= 500 else { throw invalid }
        var parser = Parser(input: Array(expression.replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/").replacingOccurrences(of: "−", with: "-")
            .filter { !$0.isWhitespace }), syntaxOnly: syntaxOnly)
        let result = try parser.sum()
        guard parser.index == parser.input.count, syntaxOnly || result.isFinite else { throw invalid }
        return result
    }

    private static var invalid: AssistantError { .message("Use numbers with +, −, ×, ÷, %, or parentheses. Division by zero is not supported.") }

    private struct Parser {
        let input: [Character]
        let syntaxOnly: Bool
        var index = 0

        mutating func take(_ character: Character) -> Bool {
            guard index < input.count, input[index] == character else { return false }
            index += 1
            return true
        }

        mutating func sum() throws -> Double {
            var value = try product()
            while index < input.count {
                if take("+") { value += try product() }
                else if take("-") { value -= try product() }
                else { break }
            }
            return value
        }

        mutating func product() throws -> Double {
            var value = try factor()
            while index < input.count {
                if take("*") { value *= try factor() }
                else if take("/") {
                    let divisor = try factor()
                    guard syntaxOnly || divisor != 0 else { throw Calculator.invalid }
                    value /= divisor
                } else { break }
            }
            return value
        }

        mutating func factor() throws -> Double {
            if take("+") { return try factor() }
            if take("-") { return try -factor() }
            var value: Double
            if take("(") {
                value = try sum()
                guard take(")") else { throw Calculator.invalid }
            } else {
                let start = index
                while index < input.count, input[index].isASCII && (input[index].isNumber || input[index] == ".") { index += 1 }
                guard start < index, let number = Double(String(input[start..<index])) else { throw Calculator.invalid }
                value = number
            }
            if take("%") { value /= 100 }
            return value
        }
    }
}
