import SwiftUI

/// The top of a desktop: how the item looks in the menu bar, with example speeds.
struct MenuBarPreview: View {
    let speeds: MenuBarSpeeds?   // nil = not in the menu bar

    var body: some View {
        Desktop(edge: .top, height: 100) {
            // Like the real one, it drops menus when there is no room.
            ViewThatFits(in: .horizontal) {
                bar(menus: ["File", "Edit", "View", "Go"])
                bar(menus: ["File", "Edit"])
                bar(menus: [])
            }
            .font(.system(size: 13))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.25), radius: 2)
            .padding(.horizontal, 14)
            .frame(height: 30)
        }
        .accessibilityLabel("Preview of the menu bar")
    }

    private func bar(menus: [String]) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "apple.logo").font(.system(size: 14))
            Text("Finder").bold()
            ForEach(menus, id: \.self) { Text($0) }
            Spacer(minLength: 10)
            if let speeds { Image(nsImage: speeds.image(download: Example.download, upload: Example.upload)) }
            Image(systemName: "battery.75percent")
            Image(systemName: "wifi")
            Text(Date.now, format: .dateTime.weekday().hour().minute()).monospacedDigit()
        }
        .fixedSize(horizontal: false, vertical: true)
        .lineLimit(1)
    }
}

/// The middle of the Dock, larger than life, with the app's icon among others.
struct DockPreview: View {
    let showsSpeeds: Bool
    private static let iconSize: CGFloat = 76

    var body: some View {
        Desktop(edge: .bottom, height: 150) {
            HStack(spacing: 10) {
                neighbours(["com.apple.MobileSMS", "com.apple.mail", "com.apple.Safari"])
                icon(isRunning: true) { DockIcon(label: showsSpeeds ? DockTileView.label(download: Example.download, upload: Example.upload) : "") }
                neighbours(["com.apple.Photos", "com.apple.Music", "com.apple.systempreferences"])
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 4)
            .modifier(DockGlass())
            .fixedSize()
            .padding(.bottom, 10)
        }
        .accessibilityLabel("Preview of the Dock icon")
    }

    private func neighbours(_ apps: [String]) -> some View {
        ForEach(apps, id: \.self) { app in
            // Safari's place in Applications is a link, and the icon of a link has an arrow on it.
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)?.resolvingSymlinksInPath() {
                icon(isRunning: false) { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable() }
            }
        }
    }

    private func icon(isRunning: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 2) {
            content().frame(width: Self.iconSize, height: Self.iconSize)
            Circle().fill(.white.opacity(isRunning ? 0.9 : 0)).frame(width: 4, height: 4)
        }
    }
}

private enum Example {
    static let download: Int64 = 2_516_582, upload: Int64 = 319_488
}

/// One edge of a desktop with a wallpaper.
private struct Desktop<Content: View>: View {
    let edge: VerticalEdge
    let height: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        let alignment: Alignment = edge == .top ? .top : .bottom
        Color.clear
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .overlay(alignment: alignment) { Image(.previewWallpaper).resizable().scaledToFill() }
            .overlay(alignment: alignment) { content }
            .clipShape(.rect(cornerRadius: 10))
            .accessibilityElement(children: .ignore)
            .environment(\.colorScheme, .dark)   // the photo is the same in light and dark
    }
}

private struct DockGlass: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26)
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape).overlay { shape.strokeBorder(.white.opacity(0.2)) }
        }
    }
}

/// Drawn by the same code as the real Dock icon.
private struct DockIcon: NSViewRepresentable {
    let label: String

    func makeNSView(context: Context) -> DockTileView { DockTileView() }
    func updateNSView(_ view: DockTileView, context: Context) { view.label = label }
}

#Preview {
    Form {
        MenuBarPreview(speeds: MenuBarSpeeds(hasUpload: true))
        MenuBarPreview(speeds: MenuBarSpeeds(hasUpload: true, isShort: false, isStacked: false))
        DockPreview(showsSpeeds: true)
        DockPreview(showsSpeeds: false)
    }
    .formStyle(.grouped)
    .frame(width: 540, height: 680)
}
