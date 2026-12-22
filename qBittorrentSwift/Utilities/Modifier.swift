//
//  Modifier.swift
//  QbittorrentSwift

// Source - https://stackoverflow.com/a/71203870
// Posted by Samps, modified by community. See post 'Timeline' for change history
// Retrieved 2026-06-30, License - CC BY-SA 4.0

import SwiftUI

public extension View {
    func modify<Content>(@ViewBuilder _ transform: (Self) -> Content) -> Content {
        transform(self)
    }
}
