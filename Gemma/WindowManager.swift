import AppKit
import SwiftUI

extension Notification.Name {
    static let gemmaWindowOpened = Notification.Name("gemmaWindowOpened")
}

private final class LauncherPanel: NSPanel {
    var hidesWhenResigned = true
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func resignKey() {
        super.resignKey()
        if hidesWhenResigned { orderOut(nil) }
    }
}

final class WindowManager {
    static let shared = WindowManager()
    private var panel: LauncherPanel?
    private var expanded = false
    private init() {}

    func toggle() {
        if let panel, panel.isVisible { hide() } else { show() }
    }

    func show() {
        if panel == nil { createPanel() }
        guard let panel else { return }
        position(panel)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        NotificationCenter.default.post(name: .gemmaWindowOpened, object: nil)
    }

    func showForUITesting() {
        if panel == nil { createPanel() }
        panel?.hidesWhenResigned = false
        panel?.hidesOnDeactivate = false
        show()
    }

    func hide() { panel?.orderOut(nil) }

    func resize(expanded: Bool) {
        self.expanded = expanded
        guard let panel else { return }
        let screen = panel.screen ?? NSScreen.main
        let height = min(expanded ? 400.0 : 72.0, screen?.visibleFrame.height ?? 400)
        var frame = panel.frame
        frame.origin.y += frame.height - height
        frame.size.height = height
        if let screen { frame.origin.y = max(screen.visibleFrame.minY, frame.origin.y) }
        panel.setFrame(frame, display: true)
    }

    private func createPanel() {
        let panel = LauncherPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 72),
            styleMask: [.borderless],
            backing: .buffered, defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        self.panel = panel
        panel.contentView = NSHostingView(rootView: ContentView(isLauncher: true))
    }

    private func position(_ panel: NSPanel) {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        guard let screen else { return }
        let visible = screen.visibleFrame
        let width = min(640.0, visible.width - 40)
        let height = min(expanded ? 400.0 : 72.0, visible.height)
        let top = visible.maxY - min(180, visible.height * 0.2)
        panel.setFrame(NSRect(x: visible.midX - width / 2, y: max(visible.minY, top - height), width: width, height: height), display: true)
    }
}
