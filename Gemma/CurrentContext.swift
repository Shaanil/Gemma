import AppKit
import Foundation

enum ClipboardShareItem: Equatable {
    case file(URL)
    case link(URL)

    var description: String {
        switch self {
        case .file(let url): return url.lastPathComponent
        case .link(let url): return url.absoluteString
        }
    }
}

extension ClipboardShareItem {
    static func current() -> ClipboardShareItem? {
        let pasteboard = NSPasteboard.general
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]),
           let url = urls.first as? URL {
            return .file(url)
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]),
           let url = urls.first as? URL,
           ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            return .link(url)
        }
        guard let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return .link(url)
    }
}
