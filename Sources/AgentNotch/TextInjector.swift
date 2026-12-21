import AppKit
import ApplicationServices

struct ClipboardSnapshot {
    let items: [[NSPasteboard.PasteboardType: Data]]
    init(_ pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            Dictionary(item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }, uniquingKeysWith: { first, _ in first })
        }
    }
    func restore(to pasteboard: NSPasteboard, ifUnchanged changeCount: Int) {
        guard pasteboard.changeCount == changeCount else { return }
        pasteboard.clearContents()
        let restored = items.map { values in
            let item = NSPasteboardItem()
            for (type, data) in values { item.setData(data, forType: type) }
            return item
        }
        if !restored.isEmpty { pasteboard.writeObjects(restored) }
    }
}

@MainActor
enum TextInjector {
    enum Result { case attempted, destinationChanged, unavailable }
    private static var restoring: Task<Void, Never>?
    /// What the user had copied before the first of several quick pastes.
    private static var saved: ClipboardSnapshot?
    /// Tells clipboard managers not to keep the dictated text.
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    static func paste(_ text: String, into target: pid_t, pressEnter: Bool = false) -> Result {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == target else { return .destinationChanged }
        guard !text.isEmpty, AXIsProcessTrusted(),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false) else { return .unavailable }
        let pasteboard = NSPasteboard.general
        restoring?.cancel()
        let previous = saved ?? ClipboardSnapshot(pasteboard)
        saved = previous
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        pasteboard.setData(Data(), forType: transient)
        let count = pasteboard.changeCount
        down.flags = .maskCommand; up.flags = .maskCommand
        // Address the original process; never send the paste to a new frontmost app.
        down.postToPid(target); up.postToPid(target)
        if pressEnter {
            // Submit after the paste lands. Return is virtual key 36.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                guard let enterDown = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: true),
                      let enterUp = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: false),
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == target else { return }
                enterDown.postToPid(target); enterUp.postToPid(target)
            }
        }
        restoring = Task {
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            previous.restore(to: pasteboard, ifUnchanged: count)
            restoring = nil
            saved = nil
        }
        return .attempted
    }
}
