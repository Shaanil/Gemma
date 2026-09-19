import Foundation

struct DateTimeTool: AgentTool {
    let name = "date_time"
    let argument = "request"
    let status = "Checking the date…"

    func execute(_ value: String) async throws -> ToolResult {
        ToolResult(text: try Self.answer(value, now: Date(), calendar: .current))
    }

    static func answer(_ request: String, now: Date, calendar: Calendar) throws -> String {
        let request = request.lowercased()
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE, d MMMM yyyy"
        if request.contains("time") && !request.contains("until") {
            formatter.dateFormat = "h:mm a zzz"
            return formatter.string(from: now)
        }
        let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        if let index = weekdays.firstIndex(where: { request.contains("next " + $0) }) {
            let today = calendar.component(.weekday, from: now)
            let delta = (index + 1 - today + 7) % 7
            guard let next = calendar.date(byAdding: .day, value: delta == 0 ? 7 : delta, to: now) else { throw AssistantError.message("Could not calculate that date.") }
            return formatter.string(from: next)
        }
        let offset = request.contains("tomorrow") ? 1 : request.contains("yesterday") ? -1 : 0
        guard let date = calendar.date(byAdding: .day, value: offset, to: now) else { throw AssistantError.message("Could not calculate that date.") }
        return formatter.string(from: date)
    }
}
