import AppKit

/// Icons that not every macOS from 14 on has, each with an older one to use instead.
enum Symbols {
    static let finder = first("finder", or: "folder")
    static let moveToFolder = first("arrow.forward.folder", or: "folder")
    static let recheck = first("checkmark.arrow.trianglehead.counterclockwise", or: "checkmark.shield")

    private static func first(_ name: String, or older: String) -> String {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil ? older : name
    }
}
