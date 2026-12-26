import AppKit
@preconcurrency import ApplicationServices

@MainActor
enum FinderRename {
    private static let finderID = "com.apple.finder"

    static func allowed(prompt: Bool = false) -> Bool {
        guard #available(macOS 27.3, *) else { return AXIsProcessTrusted() }
        let options: [String: Any] = [
            kAXTrustedCheckOptionTargetBundleIdentifier as String: finderID,
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt
        ]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    static func openPermissions() {
        guard !allowed(prompt: true) else { return }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // 仅当新文件在同一访达窗口中稳定地成为唯一选项时，向该进程发送一次回车。
    static func begin(_ file: URL, since start: TimeInterval) async {
        guard allowed(), let finder = NSRunningApplication.runningApplications(withBundleIdentifier: finderID).first
        else { return }
        let app = AXUIElementCreateApplication(finder.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.12)
        func stillCurrent() -> Bool {
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            guard !Task.isCancelled, elapsed < 2.5, finder.isActive else { return false }
            return [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown].allSatisfy {
                CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) >= elapsed
            }
        }

        let path = file.standardizedFileURL.path
        var selectedWindow: AXUIElement?
        while stillCurrent() {
            let window = app.element(kAXFocusedWindowAttribute)
            if let selectedWindow, window != selectedWindow { return }
            if let window, let focus = app.element(kAXFocusedUIElementAttribute) {
                let role = focus.role
                guard role != kAXTextFieldRole, role != kAXTextAreaRole else { return }
                if isSelected(path, in: focus, window: window) {
                    if selectedWindow != nil {
                        guard FileManager.default.fileExists(atPath: path),
                              app.element(kAXFocusedWindowAttribute) == window, stillCurrent() else { return }
                        startEditing(in: finder)
                        return
                    }
                    selectedWindow = window
                } else {
                    selectedWindow = nil
                }
            } else {
                selectedWindow = nil
            }
            // 隔一帧复核焦点和选择，避免在访达刷新列表的中途发出回车。
            do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
        }
    }

    private static func startEditing(in finder: NSRunningApplication) {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: false) else { return }
        down.flags = []
        up.flags = []
        down.postToPid(finder.processIdentifier)
        up.postToPid(finder.processIdentifier)
    }

    private static func isSelected(_ path: String, in focus: AXUIElement, window: AXUIElement) -> Bool {
        // 分栏、列表和图标视图可能分别在选中项、单元格或文件名上提供 URL。
        var view: AXUIElement? = focus
        for _ in 0..<5 {
            guard let node = view, node != window else { break }
            for key in [kAXSelectedChildrenAttribute, kAXSelectedRowsAttribute] {
                let selection = node.elements(key)
                guard let selected = selection.first else { continue }
                guard selection.count == 1 else { return false }
                if let url = selected.fileURL(kAXURLAttribute) { return url.standardizedFileURL.path == path }
                for cell in selected.elements(kAXChildrenAttribute).prefix(6) {
                    if let url = cell.fileURL(kAXURLAttribute) { return url.standardizedFileURL.path == path }
                    if cell.role == kAXCellRole {
                        for item in cell.elements(kAXChildrenAttribute).prefix(4) {
                            if let url = item.fileURL(kAXURLAttribute) { return url.standardizedFileURL.path == path }
                        }
                    }
                }
                return false
            }
            view = node.element(kAXParentAttribute)
        }
        return false
    }
}

private extension AXUIElement {
    func attribute(_ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, key as CFString, &result) == .success else { return nil }
        return result
    }

    var role: String { text(kAXRoleAttribute) }
    func text(_ key: String) -> String { attribute(key) as? String ?? "" }
    func elements(_ key: String) -> [AXUIElement] { attribute(key) as? [AXUIElement] ?? [] }

    func element(_ key: String) -> AXUIElement? {
        guard let value = attribute(key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    func fileURL(_ key: String) -> URL? {
        let value = attribute(key)
        if let url = value as? URL, url.isFileURL { return url }
        guard let path = value as? String else { return nil }
        if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
        guard let url = URL(string: path), url.isFileURL else { return nil }
        return url
    }
}
