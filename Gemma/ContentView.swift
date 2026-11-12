import SwiftUI
import AppKit

struct ContentView: View {
    var isLauncher = false
    @ObservedObject private var chat = ChatStore.shared
    @ObservedObject private var externalImport = ChatStore.shared.externalImport
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var promptFocused: Bool
    @State private var searchKey = ""
    @State private var pendingReturn: Task<Void, Never>?
    @State private var selectedTool = 0
    @State private var selectedHistory = 0
    @State private var historyCursor: Int?
    @State private var historyDraft = ""

    private var showingTools: Bool { chat.draft.trimmingCharacters(in: .whitespacesAndNewlines) == "/tools" }
    private var showingHistory: Bool { chat.draft.trimmingCharacters(in: .whitespacesAndNewlines) == "/history" }
    private var recognition: ToolRecognition? { AgentRouter.recognition(for: chat.draft) }
    private var expanded: Bool { showingTools || showingHistory || !chat.answer.isEmpty || chat.isLoading || chat.needsSearchKey }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(recognition == nil ? Color.clear : Color.accentColor.opacity(0.12))
                        .frame(width: 38, height: 38)
                    Image(systemName: recognition?.systemImage ?? "sparkle")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(recognition == nil ? Color.secondary : Color.accentColor)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.pulse, options: .repeating, isActive: chat.isLoading && !reduceMotion)
                }
                .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.28), value: recognition?.tool)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(recognition?.title ?? "Gemma")
                TextField("Ask Gemma", text: $chat.draft)
                    .font(.system(size: 23))
                    .textFieldStyle(.plain)
                    .focused($promptFocused)
                    .onSubmit { submitReturn() }
                    .onKeyPress(.downArrow) {
                        if showingTools {
                            selectedTool = min(selectedTool + 1, chat.toolShortcuts.count - 1)
                            return .handled
                        }
                        if showingHistory {
                            selectedHistory = min(selectedHistory + 1, max(0, chat.requestHistory.count - 1))
                            return .handled
                        }
                        return moveThroughHistory(older: false) ? .handled : .ignored
                    }
                    .onKeyPress(.upArrow) {
                        if showingTools {
                            selectedTool = max(selectedTool - 1, 0)
                            return .handled
                        }
                        if showingHistory {
                            selectedHistory = max(selectedHistory - 1, 0)
                            return .handled
                        }
                        return moveThroughHistory(older: true) ? .handled : .ignored
                    }
                    .accessibilityLabel("Ask Gemma")
                    .accessibilityIdentifier("gemmaPrompt")
                    .help("Return to ask · Double Return to search Google · ↑ for history · /tools for tools")
                if let recognition, !chat.isLoading {
                    Text(recognition.title)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.1), in: Capsule())
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        .lineLimit(1)
                }
                Button {
                    chat.includeClipboard.toggle()
                    promptFocused = true
                } label: {
                    Image(systemName: chat.includeClipboard ? "clipboard.fill" : "clipboard")
                }
                .buttonStyle(.plain)
                .foregroundStyle(chat.includeClipboard ? Color.accentColor : Color.secondary)
                .help(chat.includeClipboard ? "Clipboard will be included with your prompt" : "Include clipboard with prompt")
                .accessibilityLabel(chat.includeClipboard ? "Use clipboard enabled" : "Use clipboard disabled")
                if chat.isLoading {
                    ProgressView().controlSize(.small).accessibilityLabel("Thinking")
                    Button { chat.stop() } label: { Image(systemName: "stop.circle") }
                        .buttonStyle(.plain).help("Stop · ⌘.").keyboardShortcut(".", modifiers: .command)
                } else {
                    Button { chat.draft = showingTools ? "" : "/tools"; promptFocused = true } label: {
                        Image(systemName: "square.grid.2x2")
                    }.buttonStyle(.plain).help("Browse tools").accessibilityLabel("Browse tools")
                }
            }
            .padding(.horizontal, 22)
            .frame(height: 72)

            if expanded {
                Divider().padding(.horizontal, 22)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if showingTools {
                            ForEach(Array(chat.toolShortcuts.enumerated()), id: \.element.id) { index, tool in
                                Button {
                                    chat.draft = tool.command
                                    promptFocused = true
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(tool.title).fontWeight(.medium)
                                        Text(tool.detail).font(.caption).foregroundStyle(.secondary)
                                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }.buttonStyle(.plain).padding(6)
                                    .background(selectedTool == index ? Color.accentColor.opacity(0.12) : .clear,
                                                in: RoundedRectangle(cornerRadius: 6))
                            }
                        } else if showingHistory {
                            HStack {
                                Label("Request history", systemImage: "clock.arrow.circlepath")
                                    .font(.headline)
                                Spacer()
                                if !chat.requestHistory.isEmpty {
                                    Button("Clear") { chat.clearHistory(); selectedHistory = 0 }
                                        .buttonStyle(.borderless)
                                        .font(.caption)
                                }
                            }
                            if chat.requestHistory.isEmpty {
                                Text("Your typed requests will appear here. Clipboard-expanded content is never saved.")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(Array(chat.requestHistory.enumerated()), id: \.offset) { index, request in
                                    Button {
                                        chat.draft = request
                                        promptFocused = true
                                    } label: {
                                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                                            Text("\(index + 1)")
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(.tertiary)
                                                .frame(width: 22, alignment: .trailing)
                                            Text(request)
                                                .lineLimit(2)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .padding(6)
                                    .background(selectedHistory == index ? Color.accentColor.opacity(0.12) : .clear,
                                                in: RoundedRectangle(cornerRadius: 6))
                                }
                            }
                        } else {
                            if chat.includeClipboard {
                                Label("Clipboard included", systemImage: "clipboard")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if chat.isLoading { Text(chat.status).font(.caption).foregroundStyle(.secondary) }
                            Text(chat.answer)
                                .font(.system(size: 15))
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if !chat.answer.isEmpty && !chat.isLoading {
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(chat.answer, forType: .string)
                                } label: { Label("Copy answer", systemImage: "doc.on.doc") }
                                    .buttonStyle(.borderless).font(.caption)
                            }
                            if chat.needsSearchKey {
                                Link("Get a free Tavily API key", destination: URL(string: "https://app.tavily.com")!)
                                SecureField("Tavily API key", text: $searchKey)
                                    .textFieldStyle(.roundedBorder)
                                    .onSubmit { connectSearch() }
                                Button("Save in Keychain and Continue", action: connectSearch)
                                    .disabled(searchKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                            ForEach(Array(chat.sources.enumerated()), id: \.element.id) { index, source in
                                Link("[\(index + 1)] \(source.title)", destination: source.url)
                                    .font(.caption).lineLimit(2)
                                Button("Review tool proposal from this source") { chat.previewExternalTool(source) }
                                    .font(.caption)
                                    .disabled(chat.isLoading || externalImport.phase == .testing || externalImport.phase == .extracting)
                            }
                            if externalImport.phase != .idle && externalImport.phase != .cancelled {
                                ExternalRecipePreview(importer: externalImport,
                                    cancel: chat.cancelImport, approve: chat.approveExternalTool)
                            }
                        }
                    }.padding(22)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(height: isLauncher ? nil : (expanded ? 400 : 72))
        .background {
            if reduceTransparency { Color(nsColor: .windowBackgroundColor) }
            else { Rectangle().fill(.ultraThinMaterial) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: expanded)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: recognition?.tool)
        .onAppear { promptFocused = true; resize() }
        .onChange(of: expanded) { _, _ in resize() }
        .onChange(of: showingTools) { _, _ in selectedTool = 0 }
        .onChange(of: showingHistory) { _, _ in selectedHistory = 0 }
        .onChange(of: chat.draft) { _, newValue in
            cancelPendingReturn()
            if let cursor = historyCursor,
               chat.requestHistory.indices.contains(cursor),
               newValue != chat.requestHistory[cursor] {
                historyCursor = nil
                historyDraft = ""
            }
        }
        .onDisappear { cancelPendingReturn() }
        .onReceive(NotificationCenter.default.publisher(for: .gemmaWindowOpened)) { _ in
            promptFocused = true
            resize()
        }
        .onExitCommand {
            cancelPendingReturn()
            chat.cancelImport()
            if isLauncher { WindowManager.shared.hide() }
            else { NSApp.keyWindow?.orderOut(nil) }
        }
    }

    private func submitReturn() {
        if NSApp.currentEvent?.type == .keyDown, NSApp.currentEvent?.isARepeat == true { return }
        let query = chat.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        if showingTools {
            cancelPendingReturn()
            if chat.toolShortcuts.indices.contains(selectedTool) { chat.draft = chat.toolShortcuts[selectedTool].command }
            return
        }
        if showingHistory {
            cancelPendingReturn()
            if chat.requestHistory.indices.contains(selectedHistory) {
                chat.draft = chat.requestHistory[selectedHistory]
            }
            return
        }
        if pendingReturn != nil {
            cancelPendingReturn()
            var components = URLComponents(string: "https://www.google.com/search")!
            components.queryItems = [URLQueryItem(name: "q", value: query)]
            if let url = components.url { NSWorkspace.shared.open(url) }
        } else {
            // Wait briefly so a double Return never starts a normal agent action first.
            pendingReturn = Task { @MainActor in
                do { try await Task.sleep(for: .milliseconds(350)) }
                catch { return }
                guard !Task.isCancelled else { return }
                pendingReturn = nil
                chat.send()
            }
        }
    }

    private func cancelPendingReturn() {
        pendingReturn?.cancel()
        pendingReturn = nil
    }

    private func moveThroughHistory(older: Bool) -> Bool {
        guard !chat.requestHistory.isEmpty, !chat.isLoading else { return false }
        if older {
            if historyCursor == nil {
                historyDraft = chat.draft
                historyCursor = 0
            } else {
                historyCursor = min((historyCursor ?? 0) + 1, chat.requestHistory.count - 1)
            }
            if let historyCursor { chat.draft = chat.requestHistory[historyCursor] }
        } else if let cursor = historyCursor {
            if cursor == 0 {
                historyCursor = nil
                chat.draft = historyDraft
            } else {
                historyCursor = cursor - 1
                chat.draft = chat.requestHistory[cursor - 1]
            }
        } else {
            return false
        }
        return true
    }

    private func resize() {
        if isLauncher { WindowManager.shared.resize(expanded: expanded) }
    }

    private func connectSearch() {
        chat.connectSearch(searchKey)
        searchKey = ""
    }
}
