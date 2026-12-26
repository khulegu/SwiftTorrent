import AppKit

/// Since macOS 27, AppKit puts "Ask Siri" on top of every context menu, and has no setting
/// against it. So the item is taken out when it is added. It is known by its class, because the
/// title is translated. If Apple renames the class, the item comes back and nothing else changes.
@MainActor
enum SiriMenuItem {
    private static var observer: NSObjectProtocol?

    static func keepOut() {
        guard observer == nil, let siriItem = NSClassFromString("NSCampoMenuItem") else { return }
        observer = NotificationCenter.default.addObserver(forName: NSMenu.didAddItemNotification, object: nil, queue: nil) { note in
            guard let menu = note.object as? NSMenu, let index = note.userInfo?["NSMenuItemIndex"] as? Int,
                  menu.items.indices.contains(index), menu.items[index].isKind(of: siriItem) else { return }
            menu.removeItem(at: index)
        }
    }
}
