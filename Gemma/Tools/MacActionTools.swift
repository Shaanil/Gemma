import AppKit
import Contacts
import Foundation

enum MacActionParser {
    static func splitLines(_ value: String, maxParts: Int) -> [String] {
        value.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.prefix(maxParts).map { $0 }
    }

    static func cleanTarget(_ value: String, limit: Int = 160) throws -> String {
        let target = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty, target.count <= limit, !target.contains("\n") else {
            throw AssistantError.message("Give me one contact, phone number, email address, or app target.")
        }
        return target
    }

    static func open(_ url: URL, failure: String) throws {
        guard NSWorkspace.shared.open(url) else { throw AssistantError.message(failure) }
    }

    static func url(_ scheme: String, _ target: String, queryItems: [URLQueryItem] = []) throws -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.path = target
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components.url else { throw AssistantError.message("That request could not be turned into a Mac action.") }
        return url
    }
}

struct PlaySongTool: AgentTool {
    let name = "play_song"
    let argument = "song"
    let status = "Opening Music…"

    func execute(_ value: String) async throws -> ToolResult {
        let song = try MacActionParser.cleanTarget(value, limit: 120)
        let script = """
        tell application "Music"
            activate
            set foundTracks to (search library playlist 1 for "\(Self.appleScriptEscaped(song))" only songs)
            if (count of foundTracks) is greater than 0 then
                play item 1 of foundTracks
                return "Playing " & (name of item 1 of foundTracks)
            else
                error "I couldn't find that song in your Music library."
            end if
        end tell
        """
        var error: NSDictionary?
        if let result = NSAppleScript(source: script)?.executeAndReturnError(&error), error == nil {
            return ToolResult(text: result.stringValue ?? "Opened Music.")
        }
        var components = URLComponents(string: "music://music.apple.com/search")!
        components.queryItems = [URLQueryItem(name: "term", value: song)]
        if let url = components.url, NSWorkspace.shared.open(url) {
            return ToolResult(text: "Opened Music search for “\(song)”. If macOS asks for automation permission, allow Gemma to play directly next time.")
        }
        throw AssistantError.message("I couldn't open Music for that song. Check that Music is installed and try the exact song name.")
    }

    private static func appleScriptEscaped(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}

struct MessageTool: AgentTool {
    let name = "compose_message"
    let argument = "message"
    let status = "Searching Contacts…"
    let maxArgumentLength = 2_000
    private let contacts: any ContactResolving

    init(contacts: (any ContactResolving)? = nil) {
        self.contacts = contacts ?? SystemContactResolver()
    }

    func execute(_ value: String) async throws -> ToolResult {
        let parts = MacActionParser.splitLines(value, maxParts: 2)
        guard let recipient = parts.first else { throw AssistantError.message("Say who to message, and optionally what to write.") }
        let body = parts.dropFirst().first ?? ""
        let target = try MacActionParser.cleanTarget(recipient)
        let isDirectNumber = CallTool.isPhoneNumber(target)
        let resolved = isDirectNumber
            ? ResolvedContact(name: target, phoneNumber: target)
            : try await contacts.resolve(target)
        let number = try Self.dialablePhoneNumber(resolved.phoneNumber)
        let url = try Self.composeURL(phoneNumber: number, body: body)
        try MacActionParser.open(url, failure: "I couldn't open Messages.")
        let contactNote = isDirectNumber ? resolved.name : "\(resolved.name), found in Contacts"
        guard !body.isEmpty else { return ToolResult(text: "Opened Messages for \(contactNote).") }
        NSPasteboard.general.clearContents()
        _ = NSPasteboard.general.setString(body, forType: .string)
        return ToolResult(text: "Opened a Messages draft to \(contactNote) with the message filled in. Review it, then send when ready.")
    }

    static func dialablePhoneNumber(_ value: String) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.filter(\.isNumber)
        guard digits.count >= 3 else {
            throw AssistantError.message("That contact's phone number isn't valid for Messages.")
        }
        return (trimmed.hasPrefix("+") ? "+" : "") + digits
    }

    static func composeURL(phoneNumber: String, body: String) throws -> URL {
        guard !body.isEmpty else { return try MacActionParser.url("sms", phoneNumber) }
        var components = URLComponents()
        components.scheme = "sms"
        components.host = "open"
        components.queryItems = [
            URLQueryItem(name: "addresses", value: phoneNumber),
            URLQueryItem(name: "body", value: body)
        ]
        guard let url = components.url else {
            throw AssistantError.message("I couldn't prepare that Messages draft.")
        }
        return url
    }
}

struct EmailTool: AgentTool {
    let name = "compose_email"
    let argument = "email"
    let status = "Opening Mail…"
    let maxArgumentLength = 4_000

    func execute(_ value: String) async throws -> ToolResult {
        let parts = MacActionParser.splitLines(value, maxParts: 3)
        guard let recipient = parts.first else { throw AssistantError.message("Say who to email, and optionally include a subject and body.") }
        let subject = parts.dropFirst().first ?? ""
        let body = parts.dropFirst(2).first ?? ""
        let items = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body)]
            .filter { !($0.value ?? "").isEmpty }
        let url = try MacActionParser.url("mailto", try MacActionParser.cleanTarget(recipient), queryItems: items)
        try MacActionParser.open(url, failure: "I couldn't open Mail for that email draft.")
        return ToolResult(text: "Opened an email draft to \(recipient). Review it, then send when ready.")
    }
}

struct ResolvedContact: Equatable {
    let name: String
    let phoneNumber: String
}

@MainActor
protocol ContactResolving {
    func resolve(_ query: String) async throws -> ResolvedContact
}

@MainActor
struct SystemContactResolver: ContactResolving {
    private let store = CNContactStore()

    func resolve(_ query: String) async throws -> ResolvedContact {
        let status = CNContactStore.authorizationStatus(for: .contacts)
        if status == .notDetermined {
            guard try await store.requestAccess(for: .contacts) else {
                throw AssistantError.message("Contacts access is required to find who to call. Allow Gemma in System Settings > Privacy & Security > Contacts, then try again.")
            }
        } else if status != .authorized {
            throw AssistantError.message("Gemma can't search Contacts. Allow access in System Settings > Privacy & Security > Contacts, then try again.")
        }

        let keys: [CNKeyDescriptor] = [
            CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
            CNContactPhoneNumbersKey as CNKeyDescriptor
        ]
        var contacts = try store.unifiedContacts(
            matching: CNContact.predicateForContacts(matchingName: query),
            keysToFetch: keys
        )
        if contacts.isEmpty {
            let request = CNContactFetchRequest(keysToFetch: keys)
            try store.enumerateContacts(with: request) { contact, _ in
                contacts.append(contact)
            }
        }
        return try Self.choose(query: query, contacts: contacts)
    }

    static func choose(query: String, contacts: [CNContact]) throws -> ResolvedContact {
        guard !contacts.isEmpty else {
            throw AssistantError.message("I couldn't find “\(query)” in Contacts, so I didn't open a call.")
        }

        let normalizedQuery = normalized(query)
        let named = contacts.compactMap { contact -> (CNContact, String)? in
            guard let name = CNContactFormatter.string(from: contact, style: .fullName), !name.isEmpty else { return nil }
            return (contact, name)
        }
        let exact = named.filter { matchDistance(normalizedQuery, normalized($0.1)) == 0 }
        let matches: [(CNContact, String)]
        if !exact.isEmpty {
            matches = exact
        } else if named.count == 1 {
            matches = named
        } else {
            let ranked = named.map { ($0.0, $0.1, matchDistance(normalizedQuery, normalized($0.1))) }
                .sorted { $0.2 < $1.2 }
            guard let best = ranked.first,
                  best.2 <= max(1, min(3, normalizedQuery.count / 4)) else {
                throw AssistantError.message("I couldn't find a close match for “\(query)” in Contacts, so I didn't continue.")
            }
            matches = ranked.filter { $0.2 == best.2 }.map { ($0.0, $0.1) }
        }
        guard matches.count == 1, let match = matches.first else {
            let names = matches.prefix(3).map(\.1).joined(separator: ", ")
            throw AssistantError.message("More than one contact is equally close to “\(query)” (\(names)). Use the full contact nam e.")
        }
        guard let phone = preferredPhone(from: match.0) else {
            throw AssistantError.message("I found \(match.1), but that contact has no phone number, so I didn't open a call.")
        }
        return ResolvedContact(name: match.1, phoneNumber: phone)
    }

    private static func preferredPhone(from contact: CNContact) -> String? {
        let preferredLabels = [CNLabelPhoneNumberiPhone, CNLabelPhoneNumberMobile, CNLabelPhoneNumberMain]
        for label in preferredLabels {
            if let number = contact.phoneNumbers.first(where: { $0.label == label })?.value.stringValue {
                return number
            }
        }
        return contact.phoneNumbers.first?.value.stringValue
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func editDistance(_ left: String, _ right: String) -> Int {
        let a = Array(left)
        let b = Array(right)
        var previous = Array(0...b.count)
        for (i, leftCharacter) in a.enumerated() {
            var current = [i + 1]
            for (j, rightCharacter) in b.enumerated() {
                current.append(min(
                    current[j] + 1,
                    previous[j + 1] + 1,
                    previous[j] + (leftCharacter == rightCharacter ? 0 : 1)
                ))
            }
            previous = current
        }
        return previous[b.count]
    }

    private static func matchDistance(_ query: String, _ name: String) -> Int {
        ([name] + name.split(separator: " ").map(String.init))
            .map { editDistance(query, $0) }.min() ?? Int.max
    }
}

struct CallTool: AgentTool {
    let name = "call_contact"
    let argument = "target"
    let status = "Searching Contacts…"
    private let contacts: any ContactResolving

    init(contacts: (any ContactResolving)? = nil) {
        self.contacts = contacts ?? SystemContactResolver()
    }

    func execute(_ value: String) async throws -> ToolResult {
        let target = try MacActionParser.cleanTarget(value)
        let resolved: ResolvedContact
        let isDirectNumber = Self.isPhoneNumber(target)
        if isDirectNumber {
            resolved = ResolvedContact(name: target, phoneNumber: target)
        } else {
            resolved = try await contacts.resolve(target)
        }
        let url = try MacActionParser.url("tel", resolved.phoneNumber)
        try MacActionParser.open(url, failure: "I couldn't open the Mac calling handoff.")
        let text = isDirectNumber
            ? "Opened the Mac call handoff for \(resolved.phoneNumber)."
            : "Found \(resolved.name) in Contacts and opened the Mac call handoff."
        return ToolResult(text: text)
    }

    static func isPhoneNumber(_ value: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "+0123456789()- .")
        return value.unicodeScalars.allSatisfy(allowed.contains) && value.filter(\.isNumber).count >= 3
    }
}

struct WhatsAppShareTool: AgentTool {
    let name = "share_whatsapp"
    let argument = "recipient"
    let status = "Preparing WhatsApp…"
    private let contacts: any ContactResolving

    init(contacts: (any ContactResolving)? = nil) {
        self.contacts = contacts ?? SystemContactResolver()
    }

    func execute(_ value: String) async throws -> ToolResult {
        let recipient = try MacActionParser.cleanTarget(value)
        guard let item = ClipboardShareItem.current() else {
            throw AssistantError.message("I couldn't find a file or web link on the clipboard. Copy a Finder file with ⌘C or copy an http/https link, then use “send this to NAME”.")
        }
        let resolved = CallTool.isPhoneNumber(recipient)
            ? ResolvedContact(name: recipient, phoneNumber: recipient)
            : try await contacts.resolve(recipient)
        let number = try Self.internationalNumber(resolved.phoneNumber, contactName: resolved.name)

        switch item {
        case .link(let url):
            let whatsappURL = try Self.whatsAppURL(phoneNumber: number, text: url.absoluteString)
            try MacActionParser.open(whatsappURL, failure: "I couldn't open WhatsApp. Check that WhatsApp is installed on this Mac.")
            return ToolResult(text: "Opened a WhatsApp draft to \(resolved.name) with the link filled in. Review it, then send when ready.")
        case .file(let url):
            let whatsappURL = try Self.whatsAppURL(phoneNumber: number, text: nil)
            try MacActionParser.open(whatsappURL, failure: "I couldn't open WhatsApp. Check that WhatsApp is installed on this Mac.")
            return ToolResult(text: "Opened WhatsApp for \(resolved.name). Paste \(url.lastPathComponent) with ⌘V, review the attachment, then send.")
        }
    }

    static func whatsAppURL(phoneNumber: String, text: String?) throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "wa.me"
        components.path = "/\(phoneNumber)"
        if let text, !text.isEmpty { components.queryItems = [URLQueryItem(name: "text", value: text)] }
        guard let url = components.url else { throw AssistantError.message("I couldn't prepare that WhatsApp share.") }
        return url
    }

    static func internationalNumber(
        _ value: String,
        contactName: String,
        regionCode: String? = Locale.current.region?.identifier
    ) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        var digits = trimmed.filter(\.isNumber)
        if digits.hasPrefix("00") {
            digits.removeFirst(2)
        } else if digits.hasPrefix("0") {
            let callingCodes = [
                "LK": "94", "US": "1", "CA": "1", "GB": "44", "IN": "91",
                "AU": "61", "NZ": "64", "SG": "65", "AE": "971", "MY": "60"
            ]
            guard let regionCode, let callingCode = callingCodes[regionCode.uppercased()] else {
                throw AssistantError.message("I found \(contactName), but couldn't convert the saved local number for WhatsApp. Add its country code in Contacts and try again.")
            }
            digits.removeFirst()
            digits = callingCode + digits
        }
        guard (8...15).contains(digits.count) else {
            throw AssistantError.message("I found \(contactName), but the saved phone number isn't valid for WhatsApp.")
        }
        return digits
    }
}

struct TerminalTool: AgentTool {
    let name = "open_terminal"
    let argument = "request"
    let status = "Opening Terminal…"
    let maxArgumentLength = 2_000

    func execute(_ value: String) async throws -> ToolResult {
        let file = try ActionWorkspace.writeActionFile(title: "terminal", body: value)
        let script = """
        tell application "Terminal"
            activate
            do script "cd \(ActionWorkspace.shellEscaped(file.deletingLastPathComponent().path)); ls; echo ''; echo 'Gemma action file:'; echo \(ActionWorkspace.shellEscaped(file.lastPathComponent))"
        end tell
        """
        var error: NSDictionary?
        _ = NSAppleScript(source: script)?.executeAndReturnError(&error)
        if error != nil {
            try MacActionParser.open(file.deletingLastPathComponent(), failure: "I created the action file, but couldn't open its folder.")
            return ToolResult(text: "Created \(file.path). Opened the action folder because Terminal automation was not available.")
        }
        return ToolResult(text: "Created \(file.path) and opened Terminal there.")
    }
}

struct ActionFileTool: AgentTool {
    let name = "action_file"
    let argument = "request"
    let status = "Creating action file…"
    let maxArgumentLength = 12_000

    func execute(_ value: String) async throws -> ToolResult {
        let file = try ActionWorkspace.writeActionFile(title: "action", body: value)
        return ToolResult(text: "Created \(file.path).")
    }
}

enum ActionWorkspace {
    static func writeActionFile(title: String, body: String) throws -> URL {
        let directory = try directory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let file = directory.appendingPathComponent("\(slug(title))-\(stamp).md")
        let content = """
        # Gemma Action

        Created: \(Date().formatted(date: .abbreviated, time: .standard))

        \(body.trimmingCharacters(in: .whitespacesAndNewlines))
        """
        try content.write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    static func directory() throws -> URL {
        let sourceRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: sourceRoot.appendingPathComponent("Gemma.xcodeproj").path) {
            return sourceRoot.appendingPathComponent(".gemma-actions", isDirectory: true)
        }
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return base.appendingPathComponent("Gemma/Actions", isDirectory: true)
    }

    static func shellEscaped(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func slug(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }
}
