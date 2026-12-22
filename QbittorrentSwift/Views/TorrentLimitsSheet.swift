import SwiftUI

struct TorrentLimitsSheet: View {
    /// How a per-torrent seeding limit relates to the global setting.
    enum LimitMode: Hashable { case global, unlimited, custom }

    let torrentName: String
    @State private var downloadKiB: Int
    @State private var uploadKiB: Int
    @State private var ratioMode: LimitMode
    @State private var ratioValue: Double
    @State private var seedMode: LimitMode
    @State private var seedMinutes: Int

    var onApply: (_ downloadKiB: Int, _ uploadKiB: Int, _ ratioLimit: Double?, _ seedMinutes: Int?) -> Void
    var onCancel: () -> Void

    init(torrentName: String, downloadKiB: Int, uploadKiB: Int,
         ratioLimit: Double?, seedTimeLimit: Int?,
         onApply: @escaping (Int, Int, Double?, Int?) -> Void,
         onCancel: @escaping () -> Void) {
        self.torrentName = torrentName
        self.onApply = onApply
        self.onCancel = onCancel
        _downloadKiB = State(initialValue: downloadKiB)
        _uploadKiB = State(initialValue: uploadKiB)
        switch ratioLimit {
        case .none: _ratioMode = State(initialValue: .global); _ratioValue = State(initialValue: 2.0)
        case .some(let r) where r < 0: _ratioMode = State(initialValue: .unlimited); _ratioValue = State(initialValue: 2.0)
        case .some(let r): _ratioMode = State(initialValue: .custom); _ratioValue = State(initialValue: r)
        }
        switch seedTimeLimit {
        case .none: _seedMode = State(initialValue: .global); _seedMinutes = State(initialValue: 1440)
        case .some(let m) where m < 0: _seedMode = State(initialValue: .unlimited); _seedMinutes = State(initialValue: 1440)
        case .some(let m): _seedMode = State(initialValue: .custom); _seedMinutes = State(initialValue: m)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Torrent Limits").font(.headline)
            Text(torrentName).font(.callout).foregroundStyle(.secondary).lineLimit(1)

            GroupBox("Speed — KiB/s, 0 means unlimited") {
                Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow { Text("Download:"); TextField("", value: $downloadKiB, format: .number).frame(width: 100) }
                    GridRow { Text("Upload:"); TextField("", value: $uploadKiB, format: .number).frame(width: 100) }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("Share Ratio") {
                VStack(alignment: .leading, spacing: 8) {
                    modePicker($ratioMode)
                    if ratioMode == .custom {
                        HStack { Text("Stop at ratio:"); TextField("", value: $ratioValue, format: .number).frame(width: 100) }
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GroupBox("Seeding Time") {
                VStack(alignment: .leading, spacing: 8) {
                    modePicker($seedMode)
                    if seedMode == .custom {
                        HStack { Text("Stop after (minutes):"); TextField("", value: $seedMinutes, format: .number).frame(width: 100) }
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { onCancel() }.keyboardShortcut(.cancelAction)
                Button("Apply") { apply() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 380)
    }

    private func modePicker(_ selection: Binding<LimitMode>) -> some View {
        Picker("", selection: selection) {
            Text("Use global").tag(LimitMode.global)
            Text("Unlimited").tag(LimitMode.unlimited)
            Text("Custom").tag(LimitMode.custom)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private func apply() {
        let ratio: Double? = switch ratioMode {
        case .global: nil
        case .unlimited: -1
        case .custom: max(0, ratioValue)
        }
        let seed: Int? = switch seedMode {
        case .global: nil
        case .unlimited: -1
        case .custom: max(0, seedMinutes)
        }
        // Bound the rates so KiB→bytes (×1024) stays within libtorrent's Int32 limit type.
        let maxKiB = Int(Int32.max) / 1024
        let clamp = { (kiB: Int) in min(max(0, kiB), maxKiB) }
        onApply(clamp(downloadKiB), clamp(uploadKiB), ratio, seed)
    }
}

#Preview {
    TorrentLimitsSheet(torrentName: "Rick.and.Morty.S09E06.1080p.x265-ELiTE",
                       downloadKiB: 0, uploadKiB: 0, ratioLimit: nil, seedTimeLimit: nil,
                       onApply: { _, _, _, _ in }, onCancel: {})
}
