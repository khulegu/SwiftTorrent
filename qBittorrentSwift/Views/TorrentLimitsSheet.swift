import SwiftUI

/// Speed and seeding limits for one torrent, or the same ones for several.
struct TorrentLimitsSheet: View {
    /// How a per-torrent seeding limit relates to the global setting.
    private enum Mode: Hashable { case global, unlimited, custom }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let torrents: [Torrent]

    @State private var downloadKiB = 0
    @State private var uploadKiB = 0
    @State private var ratioMode = Mode.global
    @State private var ratio = 2.0
    @State private var seedMode = Mode.global
    @State private var seedMinutes = 1440
    @State private var idleMode = Mode.global
    @State private var idleMinutes = 1440
    @State private var action: ShareLimitAction?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    LabeledContent("Download") { number($downloadKiB, unit: "KiB/s") }
                    LabeledContent("Upload") { number($uploadKiB, unit: "KiB/s") }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Torrent Limits")
                        Text(torrents.count == 1 ? torrents[0].name : "\(torrents.count) torrents")
                            .font(.callout).fontWeight(.regular).foregroundStyle(.secondary).lineLimit(1)
                    }
                } footer: { Text("0 means unlimited.") }

                Section("Stop Seeding") {
                    modePicker("Ratio", $ratioMode)
                    if ratioMode == .custom {
                        LabeledContent("At ratio") { TextField("", value: $ratio, format: .number).labelsHidden().frame(width: 90) }
                    }
                    modePicker("Seeding time", $seedMode)
                    if seedMode == .custom { LabeledContent("After") { number($seedMinutes, unit: "minutes") } }
                    modePicker("Time without a transfer", $idleMode)
                    if idleMode == .custom { LabeledContent("After") { number($idleMinutes, unit: "minutes") } }
                    Picker("Then", selection: $action) {
                        Text("As in Settings").tag(ShareLimitAction?.none)
                        ForEach(ShareLimitAction.allCases) { Text($0.label).tag(ShareLimitAction?.some($0)) }
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply", action: apply).keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: load)
    }

    private func number(_ value: Binding<Int>, unit: String) -> some View {
        HStack(spacing: 6) {
            TextField("", value: value, format: .number).labelsHidden().multilineTextAlignment(.trailing).frame(width: 90)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private func modePicker(_ title: String, _ selection: Binding<Mode>) -> some View {
        Picker(title, selection: selection) {
            Text("As in Settings").tag(Mode.global)
            Text("No limit").tag(Mode.unlimited)
            Text("Custom").tag(Mode.custom)
        }
    }

    private func load() {
        guard let first = torrents.first else { return }
        downloadKiB = Int(first.downloadLimit / 1024)
        uploadKiB = Int(first.uploadLimit / 1024)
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
            model.setDownloadLimit(id, kiB: clamp(downloadKiB))
            model.setUploadLimit(id, kiB: clamp(uploadKiB))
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
