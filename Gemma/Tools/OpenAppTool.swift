import AppKit

private struct OpenDestination: Decodable {
    let url: String
}

struct OpenAppTool: AgentTool {
    let name = "open_app"
    let argument = "name"
    let status = "Opening app…"
    typealias ResolveURL = (String) async throws -> URL
    private let resolveURL: ResolveURL

    init(resolveURL: ResolveURL? = nil) {
        self.resolveURL = resolveURL ?? Self.resolveURL
    }

    func execute(_ value: String) async throws -> ToolResult {
        guard value.count <= 80, !value.contains("/"), !value.contains(":"), !value.contains("\n") else {
            throw AssistantError.message("Specify an installed app name, such as “Open Safari”.")
        }
        let matches = Self.applications(named: value)
        if matches.count == 1, let url = matches.first {
            try Task.checkCancellation()
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            return ToolResult(text: "Opened \(url.deletingPathExtension().lastPathComponent).")
        }
        guard matches.isEmpty else {
            throw AssistantError.message("More than one app matches “\(value)”. Use its full app name.")
        }

        let url = try await resolveURL(value)
        try Task.checkCancellation()
        guard NSWorkspace.shared.open(url) else {
            throw AssistantError.message("I couldn’t open \(url.absoluteString).")
        }
        return ToolResult(text: "\(value) is not installed, so I opened \(url.host ?? url.absoluteString) in your browser.")
    }

    static func resolveURL(for name: String) async throws -> URL {
        let schema: [String: Any] = [
            "type": "object",
            "properties": ["url": ["type": "string"]],
            "required": ["url"],
            "additionalProperties": false
        ]
        let data = try await OllamaService.structured(
            prompt: name,
            system: "Return the official public HTTPS homepage for the named app, website, or service. If uncertain, return an empty URL. Never return search results, downloads, deep links, local addresses, or non-HTTPS URLs.",
            schema: schema
        )
        let destination = try JSONDecoder().decode(OpenDestination.self, from: data)
        guard let url = safeWebURL(destination.url) else {
            throw AssistantError.message("I couldn’t find the installed app or a safe official website for “\(name)”.")
        }
        return url
    }

    static func safeWebURL(_ value: String) -> URL? {
        guard let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", let host = url.host, host.contains("."),
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    static func applications(named name: String) -> [URL] {
        let name = canonicalName(name)
        let wanted = name.lowercased().replacingOccurrences(of: ".app", with: "")
        let roots = [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/System/Applications"),
                     URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Applications")]
        var matches: [URL] = []
        for root in roots {
            // Safari is a symlink on recent macOS releases and may be skipped by enumeration.
            let direct = root.appendingPathComponent(name.hasSuffix(".app") ? name : name + ".app")
            if FileManager.default.fileExists(atPath: direct.path), Bundle(url: direct)?.executableURL != nil {
                matches.append(direct.resolvingSymlinksInPath())
            }
            guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in enumerator {
                if enumerator.level > 3 { enumerator.skipDescendants(); continue }
                if url.pathExtension == "app", url.deletingPathExtension().lastPathComponent.lowercased() == wanted {
                    matches.append(url.resolvingSymlinksInPath())
                }
            }
        }
        return Array(Set(matches)).sorted { $0.path < $1.path }
    }

    static func canonicalName(_ name: String) -> String {
        let aliases = ["chrome": "Google Chrome", "vscode": "Visual Studio Code", "vs code": "Visual Studio Code",
                       "settings": "System Settings", "system preferences": "System Settings"]
        return aliases[name.lowercased()] ?? name
    }
}
