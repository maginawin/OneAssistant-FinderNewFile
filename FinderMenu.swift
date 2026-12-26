import AppKit
import FinderSync

@objc(NewFileFinderMenu)
final class FinderMenu: FIFinderSync {
    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/", isDirectory: true)]
    }

    override var toolbarItemName: String { "新建文件" }
    override var toolbarItemToolTip: String { "在当前文件夹中创建“未命名”" }
    override var toolbarItemImage: NSImage {
        let icon = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: toolbarItemName)
            ?? NSImage(named: NSImage.addTemplateName)!
        icon.isTemplate = true
        return icon
    }

    override func menu(for kind: FIMenuKind) -> NSMenu? {
        if kind == .toolbarItemMenu {
            // 在回调内取当前窗口的目录，避免切换窗口后使用错误路径。
            let controller = FIFinderSyncController.default()
            guard let target = controller.targetedURL(), target.isFileURL else {
                let menu = NSMenu()
                menu.autoenablesItems = false
                menu.addItem(withTitle: "请先打开一个文件夹", action: nil, keyEquivalent: "").isEnabled = false
                return menu
            }
            let selected = controller.selectedItemURLs() ?? []
            let isSelection = selected.contains { $0.path == target.path }
            requestCreation(in: isSelection ? target.deletingLastPathComponent() : target)
            return nil
        }
        guard kind == .contextualMenuForContainer,
              FIFinderSyncController.default().targetedURL()?.isFileURL == true else { return nil }
        let menu = NSMenu()
        let item = menu.addItem(withTitle: "新建文件", action: #selector(createFile(_:)), keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil)
        return menu
    }

    @objc private func createFile(_ sender: NSMenuItem) {
        guard let folder = FIFinderSyncController.default().targetedURL() else {
            NSSound.beep()
            return
        }
        requestCreation(in: folder)
    }

    private func requestCreation(in folder: URL) {
        guard let request = FolderRequest.encode(folder) else {
            NSSound.beep()
            return
        }
        let app = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.addsToRecentItems = false
        config.allowsRunningApplicationSubstitution = false
        NSWorkspace.shared.open([request], withApplicationAt: app, configuration: config) { _, error in
            if let error {
                DispatchQueue.main.async {
                    let alert = NSAlert(error: error)
                    alert.messageText = "无法打开“新建文件”"
                    alert.runModal()
                }
            }
        }
    }
}
