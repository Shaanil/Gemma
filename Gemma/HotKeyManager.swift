import AppKit
import Carbon

final class HotKeyManager {
    static let shared = HotKeyManager()
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private static let signature = OSType(0x47454D4D)
    private init() {}

    /// Register only after AppKit finishes launching and installs its event loop.
    func register() {
        guard hotKeyRef == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ in
                NSLog("Gemma Option-Space pressed")
                DispatchQueue.main.async {
                    WindowManager.shared.toggle()
                }
                return noErr
            },
            1, &eventType, nil, &eventHandler
        )
        guard handlerStatus == noErr else {
            reportFailure(handlerStatus)
            return
        }
        let status = RegisterEventHotKey(
            UInt32(kVK_Space), UInt32(optionKey),
            EventHotKeyID(signature: Self.signature, id: 1),
            GetApplicationEventTarget(), 0, &hotKeyRef
        )
        NSLog("Gemma Option-Space registration status: %d", status)
        if status != noErr {
            unregister()
            reportFailure(status)
        }
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
        hotKeyRef = nil
        eventHandler = nil
    }

    private func reportFailure(_ status: OSStatus) {
        let alert = NSAlert()
        alert.messageText = "Option–Space couldn’t be enabled"
        alert.informativeText = "Another app may be using this shortcut. Quit other copies of Gemma or disable the conflicting shortcut, then reopen Gemma. You can still use the menu bar icon. (Error \(status))"
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
