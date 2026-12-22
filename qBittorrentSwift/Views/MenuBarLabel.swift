import SwiftUI

/// How the speeds look in the menu bar. Chosen in Settings.
struct MenuBarSpeeds: Hashable {
    var hasDownload = true
    var hasUpload = false
    var isShort = true         // "2.4M" instead of "2.4 MiB/s"
    var isStacked = true       // one above the other; only for both
    var hasIcon = true
    var showsZero = false      // also while nothing is moving

    /// The arrow and number of each speed to show; empty = only the icon.
    func parts(download: Int64, upload: Int64) -> [String] {
        var speeds: [(String, Int64)] = []
        if hasDownload { speeds.append(("↓", download)) }
        if hasUpload { speeds.append(("↑", upload)) }
        guard showsZero || speeds.contains(where: { $0.1 > 0 }) else { return [] }
        return speeds.map { isShort ? $0.0 + Format.shortSpeed($0.1) : $0.0 + " " + Format.speed($0.1) }
    }

    /// Drawn as one picture: the menu bar can't show lines above each other in any other way.
    /// macOS gives it its colour.
    func image(download: Int64, upload: Int64) -> NSImage {
        let parts = parts(download: download, upload: upload)
        let isStacked = isStacked && parts.count > 1
        let font = NSFont.monospacedDigitSystemFont(ofSize: isStacked ? 9 : 13, weight: isStacked ? .medium : .regular)
        func text(_ string: String) -> NSAttributedString {
            NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: NSColor.black])
        }
        let lines = parts.map(text)
        // Room for the usual numbers, so that the rest of the menu bar doesn't move all the time.
        let usual = text(isShort ? "↓888M" : "↓ 88.8 MiB/s").size().width
        let widths = lines.map { ceil(max($0.size().width, usual)) }
        let icon = NSImage(resource: .menuBarIcon)
        // Something has to be there to click on.
        let iconWidth = hasIcon || lines.isEmpty ? icon.size.width : 0
        let gap: CGFloat = iconWidth > 0 && !lines.isEmpty ? 4 : 0, between: CGFloat = 6
        let textWidth = isStacked ? widths.max() ?? 0 : widths.reduce(0, +) + between * CGFloat(max(lines.count - 1, 0))

        let image = NSImage(size: NSSize(width: iconWidth + gap + textWidth, height: 22), flipped: false) { bounds in
            if iconWidth > 0 {
                icon.draw(in: NSRect(x: 0, y: (bounds.height - icon.size.height) / 2, width: icon.size.width, height: icon.size.height))
            }
            var x = iconWidth + gap
            for (index, line) in lines.enumerated() {
                let height = line.size().height
                if isStacked {
                    line.draw(at: NSPoint(x: x, y: bounds.midY + (index == 0 ? -0.5 : 0.5 - height)))
                } else {
                    line.draw(at: NSPoint(x: x, y: bounds.midY - height / 2))
                    x += widths[index] + between
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The choices, kept in the settings. Both the menu bar and its preview read them here.
struct MenuBarSpeedsSetting: DynamicProperty {
    @AppStorage("menuBarDownload") var hasDownload = true
    @AppStorage("menuBarUpload") var hasUpload = false
    @AppStorage("menuBarShortSpeeds") var isShort = true
    @AppStorage("menuBarStackedSpeeds") var isStacked = true
    @AppStorage("menuBarShowsIcon") var hasIcon = true
    @AppStorage("menuBarShowsZero") var showsZero = false

    var value: MenuBarSpeeds {
        MenuBarSpeeds(hasDownload: hasDownload, hasUpload: hasUpload, isShort: isShort, isStacked: isStacked, hasIcon: hasIcon, showsZero: showsZero)
    }
}

/// SwiftTorrent in the menu bar.
struct MenuBarExtraLabel: View {
    let model: AppModel
    private var setting = MenuBarSpeedsSetting()

    init(model: AppModel) { self.model = model }

    var body: some View {
        let speeds = setting.value, down = model.globalDownSpeed, up = model.globalUpSpeed
        Image(nsImage: speeds.image(download: down, upload: up))
            .accessibilityLabel((["SwiftTorrent"] + speeds.parts(download: down, upload: up)).joined(separator: ", "))
    }
}

/// The settings for it, below a piece of menu bar that shows the result with example speeds.
struct MenuBarSettingsSection: View {
    @AppStorage("showMenuBarExtra") private var isShown = true
    private var setting = MenuBarSpeedsSetting()
    private var hasSpeeds: Bool { setting.hasDownload || setting.hasUpload }

    var body: some View {
        Section {
            MenuBarPreview(speeds: isShown ? setting.value : nil)
            Toggle("Show in the menu bar", isOn: $isShown)
            Group {
                LabeledContent("Speeds") {
                    HStack(spacing: 16) {
                        Toggle("Download", isOn: setting.$hasDownload)
                        Toggle("Upload", isOn: setting.$hasUpload)
                    }
                    .toggleStyle(.checkbox)
                }
                if hasSpeeds {
                    Picker("Numbers", selection: setting.$isShort) {
                        Text("Short: 2.4M").tag(true)
                        Text("Full: 2.4 MiB/s").tag(false)
                    }
                    if setting.hasDownload && setting.hasUpload {
                        Picker("Arrangement", selection: setting.$isStacked) {
                            Text("One above the other").tag(true)
                            Text("Side by side").tag(false)
                        }
                    }
                    Toggle("Show the qb icon", isOn: setting.$hasIcon)
                    Toggle("Show speeds when nothing is moving", isOn: setting.$showsZero)
                }
            }
            .disabled(!isShown)
        } header: { Text("Menu Bar") } footer: {
            if isShown, hasSpeeds {
                Text("When the menu bar is full, macOS hides items that are too wide. Short numbers, one above the other, need the least room."
                     + (setting.hasIcon || setting.showsZero ? "" : " The icon still appears while there is no speed to show."))
            }
        }
    }
}

#Preview("Settings") {
    Form { MenuBarSettingsSection() }
        .formStyle(.grouped)
        .frame(width: 540, height: 420)
}

#Preview("All") {
    VStack(alignment: .leading, spacing: 8) {
        ForEach([MenuBarSpeeds(hasDownload: false), MenuBarSpeeds(), MenuBarSpeeds(isShort: false), MenuBarSpeeds(hasDownload: false, hasUpload: true, isShort: true, hasIcon: false),
                 MenuBarSpeeds(hasUpload: true, isShort: false, isStacked: false), MenuBarSpeeds(hasUpload: true, isStacked: false), MenuBarSpeeds(hasUpload: true, isShort: false, isStacked: true),
                 MenuBarSpeeds(hasUpload: true, isShort: true, isStacked: true), MenuBarSpeeds(hasUpload: true, isShort: true, isStacked: true, hasIcon: false)], id: \.self) { speeds in
            HStack(spacing: 30) {
                Image(nsImage: speeds.image(download: 2_516_582, upload: 319_488)).border(.red.opacity(0.3))
                Image(nsImage: speeds.image(download: 1_073_000_000, upload: 0)).border(.red.opacity(0.3))
                Image(nsImage: speeds.image(download: 0, upload: 0)).border(.red.opacity(0.3))
            }
        }
    }
    .padding(20)
}
