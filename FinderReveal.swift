import AppKit

enum FinderReveal {
    // Finder.sdef 中的 update (fndr/fupd) 和 reveal (misc/mvis)。
    private static let update: (AEEventClass, AEEventID) = (0x666e6472, 0x66757064)
    private static let reveal: (AEEventClass, AEEventID) = (0x6d697363, 0x6d766973)
    private static var finder: NSAppleEventDescriptor {
        NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
    }

    static func permission(ask: Bool = false) -> OSStatus {
        let target = finder
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, update.0, update.1, ask)
    }

    static func select(_ file: URL) {
        if permission() == noErr {
            _ = send(update, file.deletingLastPathComponent())
            if send(reveal, file) { return }
        }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }

    private static func send(_ command: (AEEventClass, AEEventID), _ url: URL) -> Bool {
        let event = NSAppleEventDescriptor(eventClass: command.0, eventID: command.1,
                                           targetDescriptor: finder, returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        let item = NSAppleEventDescriptor(fileURL: url)
        event.setParam(item.coerce(toDescriptorType: DescType(typeAlias)) ?? item, forKeyword: AEKeyword(keyDirectObject))
        do {
            let reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 0.2)
            return (reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0) == 0
        } catch {
            return false
        }
    }
}
