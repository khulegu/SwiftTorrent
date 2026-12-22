import SwiftUI

/// Speed and seeding limits for one torrent, or the same ones for several.
struct TorrentLimitsSheet: View {
    /// How a per-torrent seeding limit relates to the global setting.
    private enum Mode: Hashable { case global, unlimited, custom }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let torrents: [Torrent]

    @State private var limitsDownload = false
    @State private var limitsUpload = false
    @State private var downloadKiB = 500
    @State private var uploadKiB = 200
    @State private var ratioMode = Mode.global
    @State private var ratio = 2.0
    @State private var seedMode = Mode.global
    @State private var seedMinutes = 1440
    @State private var idleMode = Mode.global
    @State private var idleMinutes = 60
    @State private var action: ShareLimitAction?

    var body: some View {
        DialogFrame("Limits", width: 420) {
            TorrentsBox(torrents: torrents)
            box("Speed") {
                speed("Limit downloads to", $limitsDownload, $downloadKiB)
                Divider()
                speed("Limit uploads to", $limitsUpload, $uploadKiB)
            }
            box("Stop seeding") {
                line("At a ratio of", $ratioMode) { TextField("Ratio", value: $ratio, format: .number) }
                Divider()
                line("After seeding for", $seedMode, unit: "min") { TextField("Minutes of seeding", value: $seedMinutes, format: .number) }
                Divider()
                line("When idle for", $idleMode, unit: "min") { TextField("Idle minutes", value: $idleMinutes, format: .number) }
                Divider()
                HStack {
                    Text("Then")
                    Spacer()
                    Picker("Then", selection: $action) {
                        Text("As in Settings").tag(ShareLimitAction?.none)
                        ForEach(ShareLimitAction.allCases) { Text($0.label).tag(ShareLimitAction?.some($0)) }
                    }
                    .labelsHidden().fixedSize()
                }
                .frame(minHeight: 32)
            }
        } buttons: {
            CancelButton { dismiss() }
            Button("Apply", action: apply).keyboardShortcut(.defaultAction)
        }
        .onAppear(perform: load)
    }

    private func box(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.callout.weight(.semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
            GroupBox { VStack(spacing: 0, content: rows).padding(.horizontal, 4) }
        }
    }

    private func speed(_ title: String, _ isOn: Binding<Bool>, _ value: Binding<Int>) -> some View {
        HStack(spacing: 6) {
            Toggle(title, isOn: isOn)
            Spacer()
            Group {
                TextField(title, value: value, format: .number).labelsHidden().multilineTextAlignment(.trailing).frame(width: 70)
                Text("KiB/s").foregroundStyle(.secondary)
            }
            .disabled(!isOn.wrappedValue)
        }
        .frame(minHeight: 32)
    }

    /// The number keeps its place when it isn't needed, so nothing jumps.
    private func line(_ title: String, _ mode: Binding<Mode>, unit: String = "", @ViewBuilder field: () -> some View) -> some View {
        HStack(spacing: 6) {
            Text(title)
            Spacer()
            HStack(spacing: 6) {
                field().labelsHidden().multilineTextAlignment(.trailing).frame(width: 60)
                if !unit.isEmpty { Text(unit).foregroundStyle(.secondary) }
            }
            .opacity(mode.wrappedValue == .custom ? 1 : 0)
            .disabled(mode.wrappedValue != .custom)
            .accessibilityHidden(mode.wrappedValue != .custom)
            Picker(title, selection: mode) {
                Text("As in Settings").tag(Mode.global)
                Text("No limit").tag(Mode.unlimited)
                Text("Custom").tag(Mode.custom)
            }
            .labelsHidden().frame(width: 130)
        }
        .frame(minHeight: 32)
    }

    private func load() {
        guard let first = torrents.first else { return }
        limitsDownload = first.downloadLimit > 0
        limitsUpload = first.uploadLimit > 0
        if limitsDownload { downloadKiB = Int(first.downloadLimit / 1024) }
        if limitsUpload { uploadKiB = Int(first.uploadLimit / 1024) }
        func mode<Value: Comparable & ExpressibleByIntegerLiteral>(_ value: Value?) -> Mode { value.map { $0 < 0 ? .unlimited : .custom } ?? .global }
        ratioMode = mode(first.ratioLimit)
        seedMode = mode(first.seedTimeLimit)
        idleMode = mode(first.inactiveSeedTimeLimit)
        if ratioMode == .custom { ratio = first.ratioLimit! }
        if seedMode == .custom { seedMinutes = first.seedTimeLimit! }
        if idleMode == .custom { idleMinutes = first.inactiveSeedTimeLimit! }
        action = first.limitAction
    }

    private func apply() {
        func value<Value: Comparable & SignedNumeric>(_ mode: Mode, _ custom: Value) -> Value? {
            switch mode { case .global: nil; case .unlimited: -1; case .custom: max(0, custom) }
        }
        // Bound the rates so KiB→bytes (×1024) stays within libtorrent's Int32 limit type.
        let clamp = { (kiB: Int) in min(max(0, kiB), Int(Int32.max) / 1024) }
        for id in torrents.map(\.id) {
            model.setDownloadLimit(id, kiB: limitsDownload ? clamp(downloadKiB) : 0)
            model.setUploadLimit(id, kiB: limitsUpload ? clamp(uploadKiB) : 0)
            model.setRatioLimit(id, ratio: value(ratioMode, ratio))
            model.setSeedTimeLimit(id, minutes: value(seedMode, seedMinutes))
            model.engine.setInactiveSeedTimeLimit(id, minutes: value(idleMode, idleMinutes))
            model.engine.setLimitAction(id, action)
        }
        dismiss()
    }
}

#Preview {
    let model = AppModel()
    TorrentLimitsSheet(torrents: Array(model.torrents.prefix(1))).environment(model)
}
