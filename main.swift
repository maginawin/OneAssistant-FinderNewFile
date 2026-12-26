import AppKit
import FinderSync
import Security

// 状态以系统记录为准。只管理这个应用内的访达扩展，不保存另一份本地开关。
enum MenuExtension {
    private static let identifier = "local.maginawin.FinderNewFile.Menu"

    private static func plugInKit(_ arguments: [String]) -> String? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        task.arguments = arguments + ["-p", "com.apple.FinderSync", "-i", identifier]
        let pipe = Pipe()
        task.standardOutput = pipe
        do { try task.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func status() -> Bool? {
        guard let result = plugInKit(["-m"]),
              let row = result.split(separator: "\n").first(where: { $0.contains(identifier + "(") })
        else { return nil }
        switch row.first {
        case "+": return true
        case "-": return false
        default: return FIFinderSyncController.isExtensionEnabled
        }
    }

    static func setEnabled(_ enabled: Bool) {
        _ = plugInKit(["-e", enabled ? "use" : "ignore"])
    }
}

@MainActor
final class NewFileApp: NSObject, NSApplicationDelegate {
    private var pending: [URL] = []
    private var launched = false
    private var presenting = false
    private var requestingRefresh = false
    private weak var statusWindow: NSWindow?

    private var receivedOpenEvent = false
    private var idleExit: DispatchWorkItem?
    private var renameTask: Task<Void, Never>?

    // URL 协议也能从外部调用。仅接受系统标记为本应用内置扩展发出的请求。
    private func sentByFinderMenu() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              let token = event.attributeDescriptor(forKeyword: AEKeyword(keySenderAuditTokenAttr))?.data,
              let plugins = Bundle.main.builtInPlugInsURL else { return false }
        var sender: SecCode?
        var source: SecStaticCode?
        var path: CFURL?
        let attributes = [kSecGuestAttributeAudit: token] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &sender) == errSecSuccess, let sender,
              SecCodeCopyStaticCode(sender, [], &source) == errSecSuccess, let source,
              SecCodeCopyPath(source, [], &path) == errSecSuccess, let path else { return false }
        let expected = plugins.appendingPathComponent("NewFileMenu.appex", isDirectory: true)
        return (path as URL).resolvingSymlinksInPath().path == expected.resolvingSymlinksInPath().path
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        receivedOpenEvent = true
        guard urls.count == 1, sentByFinderMenu(), let folder = FolderRequest.decode(urls[0]) else { return }
        pending.append(folder)
        if let statusWindow, NSApp.modalWindow === statusWindow {
            NSApp.stopModal(withCode: .abort)
        }
        if launched && !presenting { presentRequests() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        launched = true
        if CommandLine.arguments.contains("--setup-refresh") {
            requestRefreshAccess()
            return
        }
        DispatchQueue.main.async { self.presentRequests() }
    }

    private func presentRequests() {
        guard !presenting, !requestingRefresh else { return }
        idleExit?.cancel()
        presenting = true
        if !receivedOpenEvent {
            NSApp.activate()
            showStatus()
            if requestingRefresh {
                presenting = false
                return
            }
        }
        while !pending.isEmpty {
            let folder = pending.removeFirst()
            renameTask?.cancel()
            do {
                let start = ProcessInfo.processInfo.systemUptime
                let file = try EmptyFile.create(in: folder)
                FinderReveal.select(file)
                renameTask = Task { await FinderRename.begin(file, since: start) }
            } catch {
                NSApp.activate()
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "无法新建文件"
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: "好")
                alert.runModal()
            }
        }
        presenting = false
        // 连续点击时先接收后续请求，避免应用退出和下一次启动发生冲突。
        let exit = DispatchWorkItem { NSApp.terminate(nil) }
        idleExit = exit
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: exit)
    }

    private func requestRefreshAccess() {
        requestingRefresh = true
        // 系统授权框可能等待用户操作，不阻塞主线程。
        DispatchQueue.global().async {
            let result = FinderReveal.permission(ask: true)
            DispatchQueue.main.async {
                self.requestingRefresh = false
                // 授权期间来自扩展的点击仍然有效。
                if !self.pending.isEmpty {
                    self.presentRequests()
                    return
                }
                if result != noErr,
                   let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                    NSWorkspace.shared.open(url)
                }
                print(result == noErr ? "allowed" : "permission-needed")
                NSApp.terminate(nil)
            }
        }
    }

    private let stateLabel = NSTextField(labelWithString: "")

    @objc private func toggleMenu(_ control: NSSwitch) {
        let requested = control.state == .on
        MenuExtension.setEnabled(requested)
        updateSwitch(control, expected: requested)
    }

    private func updateSwitch(_ control: NSSwitch, expected: Bool? = nil) {
        guard let enabled = MenuExtension.status() else {
            control.isEnabled = false
            stateLabel.stringValue = "无法读取状态，请打开系统设置"
            return
        }
        control.isEnabled = true
        control.state = enabled ? .on : .off
        stateLabel.stringValue = expected != nil && expected != enabled
            ? "更改未生效，请打开系统设置"
            : (enabled ? "访达扩展已启用" : "访达扩展已停用")
    }

    private func showStatus() {
        let alert = NSAlert()
        alert.icon = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil)
        alert.messageText = "新建文件"
        let allowed = FinderRename.allowed()
        let renameHelp = allowed
            ? "新建后可直接输入完整文件名，包括你需要的扩展名。"
            : "要在新建后直接输入名称，请点“设置访达权限…”，在“系统与App保护覆盖”中添加 FinderNewFile，选取“访达”。未授权时，按回车键可重命名。"
        alert.informativeText = "点按访达工具栏的“新建文件”，或在文件夹空白处右键选择“新建文件”，即可创建名为“未命名”的无扩展名文件。\n\n\(renameHelp)\n\n如果没有看到按钮，请在访达中选取“显示”>“自定义工具栏”，将“新建文件”拖到工具栏。"
        let control = NSSwitch()
        control.setAccessibilityLabel("启用新建文件工具栏按钮和右键菜单")
        control.target = self
        control.action = #selector(toggleMenu(_:))
        updateSwitch(control)
        let row = NSStackView(frame: NSRect(x: 0, y: 0, width: 300, height: 30))
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .gravityAreas
        row.addView(stateLabel, in: .leading)
        row.addView(control, in: .trailing)
        alert.accessoryView = row
        alert.addButton(withTitle: "完成")
        alert.addButton(withTitle: "管理访达扩展…")
        if !allowed { alert.addButton(withTitle: "设置访达权限…") }
        let needsAutomation = FinderReveal.permission() != noErr
        if needsAutomation { alert.addButton(withTitle: "启用访达自动化…") }
        statusWindow = alert.window
        defer { statusWindow = nil }
        let response = alert.runModal()
        if response == .alertThirdButtonReturn && !allowed {
            FinderRename.openPermissions()
        } else if needsAutomation && response.rawValue >= NSApplication.ModalResponse.alertThirdButtonReturn.rawValue {
            requestRefreshAccess()
        }
        if response == .alertSecondButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"),
           !NSWorkspace.shared.open(url) {
            FIFinderSyncController.showExtensionManagementInterface()
        }
    }
}

if CommandLine.arguments.contains("--refresh-status") {
    print(FinderReveal.permission() == noErr ? "allowed" : "permission-needed")
    exit(0)
}
if CommandLine.arguments.contains("--status") {
    print(MenuExtension.status().map { $0 ? "enabled" : "disabled" } ?? "unknown")
    exit(0)
}
if CommandLine.arguments.contains("--rename-status") {
    print(FinderRename.allowed() ? "allowed" : "permission-needed")
    exit(0)
}
if CommandLine.arguments.contains("--setup-rename") {
    _ = NSApplication.shared
    FinderRename.openPermissions()
    exit(0)
}
let application = NSApplication.shared
let delegate = NewFileApp()
application.delegate = delegate
application.run()
