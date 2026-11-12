import Foundation

struct RequestHistoryStore {
    private let defaults: UserDefaults
    private let key: String
    private let limit: Int

    init(defaults: UserDefaults = .standard, key: String = "requestHistory.v1", limit: Int = 50) {
        self.defaults = defaults
        self.key = key
        self.limit = limit
    }

    func load() -> [String] {
        Array((defaults.stringArray(forKey: key) ?? []).prefix(limit))
    }

    @discardableResult
    func record(_ request: String) -> [String] {
        let cleaned = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return load() }
        let entry = String(cleaned.prefix(1_000))
        var history = load().filter { $0 != entry }
        history.insert(entry, at: 0)
        history = Array(history.prefix(limit))
        defaults.set(history, forKey: key)
        return history
    }

    func clear() {
        defaults.removeObject(forKey: key)
    }
}
