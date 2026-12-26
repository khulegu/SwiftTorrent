import SwiftUI

/// Icons that not every macOS from 14 on has, each with an older one to use instead.
enum Symbols {
    static let finder = first("finder", or: "folder")
    static let moveToFolder = first("arrow.forward.folder", or: "folder")
    static let recheck = first("checkmark.arrow.trianglehead.counterclockwise", or: "checkmark.shield")

    /// Our own, in the asset catalog: a folder with a line through it, like the system's `tag.slash`.
    static let noCategory = "no.category"

    private static func first(_ name: String, or older: String) -> String {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil ? older : name
    }
}

extension Image {
    /// One of the system's symbols, or our own.
    init(symbol: String) { self = symbol == Symbols.noCategory ? Image(symbol) : Image(systemName: symbol) }
}
