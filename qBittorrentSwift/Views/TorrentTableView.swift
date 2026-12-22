import SwiftUI

struct TorrentTableView: View {
    @Environment(AppModel.self) private var model

    @AppStorage("colorByState") private var colorByState = true
    @AppStorage("alternatingRows") private var alternatingRows = true
    @AppStorage("dblDownloading") private var dblDownloading = 0
    @AppStorage("dblCompleted") private var dblCompleted = 1

    /// Which columns show, their order and width. Kept between launches.
    @AppStorage("torrentListColumns") private var storedColumns = TableColumnCustomization<Torrent>()
    @State private var columnCustomization = TableColumnCustomization<Torrent>()

    var body: some View {
        ScrollViewReader { scroller in
            content
                .onChange(of: model.isDetailPanelOpen) { _, isOpen in
                    if isOpen { uncoverSelection(scroller) }
                }
                .onChange(of: model.revealCount) {
                    if let id = model.selectionSummary.primary { scroller.scrollTo(id) }
                }
        }
    }

    /// The details can open over the row that was clicked. Waits first, so that the second click of
    /// a double click still finds the same row.
    private func uncoverSelection(_ scroller: ScrollViewProxy) {
        Task {
            try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            let selected = model.selectionSummary
            if selected.ids.count == 1, let id = selected.primary { scroller.scrollTo(id) }
        }
    }

    private var content: some View {
        table
            .contextMenu(forSelectionType: Torrent.ID.self) { ids in
                Group {
                    if ids.isEmpty {
                        Button("Open Torrent File…", systemImage: "doc.badge.plus") { model.chooseTorrentFiles() }
                        Button("Add Torrent Link…", systemImage: "link") { model.addLink() }
                    } else {
                        TorrentActions(model: model, summary: model.summary(of: ids))
                    }
                }
                .labelStyle(.titleAndIcon)
            } primaryAction: { ids in
                if let id = model.summary(of: ids).primary { handleDoubleClick(id) }
            }
            .onDeleteCommand { model.requestRemoval(model.selectionSummary.ids) }
            .onAppear { columnCustomization = storedColumns }
            .onChange(of: columnCustomization) { storedColumns = columnCustomization }
    }

    private var table: some View {
        @Bindable var model = model

        return Table(of: Torrent.self,
                     selection: $model.selection,
                     sortOrder: $model.torrentSort,
                     columnCustomization: $columnCustomization) {
            Group {
                TableColumn("Name", value: \Torrent.name) { (t: Torrent) in NameCell(name: t.name, state: t.state) }
                    .width(min: 160, ideal: 200)
                    .customizationID("name")

                TableColumn("#", value: \Torrent.queueSort) { (t: Torrent) in
                    Text(t.queueLabel).foregroundStyle(.secondary).monospacedDigit()
                }
                .width(min: 22, ideal: 22)
                .customizationID("queue")

                TableColumn("Size", value: \Torrent.selectedSize) { (t: Torrent) in Text(Format.size(t.selectedSize)) }
                    .width(min: 66, ideal: 66)
                    .customizationID("size")

                TableColumn("Progress", value: \Torrent.progress) { (t: Torrent) in CustomProgressBar(value: t.progress, fill: t.state.progressTint) }
                    .width(min: 84, ideal: 96)
                    .customizationID("progress")

                TableColumn("Status", value: \Torrent.statusSort) { (t: Torrent) in StatusCell(state: t.state, label: t.statusLabel, isTinted: colorByState) }
                    .width(min: 82, ideal: 82)
                    .customizationID("status")

                TableColumn("Seeds", value: \Torrent.seedsConnected) { (t: Torrent) in Text(t.seedsLabel).monospacedDigit() }
                    .width(min: 56, ideal: 56)
                    .customizationID("seeds")
            }

            Group {
                TableColumn("Peers", value: \Torrent.peersConnected) { (t: Torrent) in Text(t.peersLabel).monospacedDigit() }
                    .width(min: 52, ideal: 52)
                    .customizationID("peers")

                TableColumn("Down Speed", value: \Torrent.downloadSpeed) { (t: Torrent) in SpeedCell(speed: t.downloadSpeed, tint: QB.downloading) }
                    .width(min: 94, ideal: 94)
                    .customizationID("downSpeed")

                TableColumn("Up Speed", value: \Torrent.uploadSpeed) { (t: Torrent) in SpeedCell(speed: t.uploadSpeed, tint: QB.seeding) }
                    .width(min: 76, ideal: 76)
                    .customizationID("upSpeed")

                TableColumn("ETA", value: \Torrent.etaSort) { (t: Torrent) in Text(Format.eta(t.eta)) }
                    .width(min: 50, ideal: 50)
                    .customizationID("eta")

                TableColumn("Ratio", value: \Torrent.ratio) { (t: Torrent) in Text(Format.ratio(t.ratio)).monospacedDigit() }
                    .width(min: 38, ideal: 38)
                    .customizationID("ratio")
            }

            // Hidden by default — toggle from the column header menu. Plain columns (no
            // sort comparator) to keep the table builder cheap enough to type-check.
            Group {
                TableColumn("Category", value: \Torrent.category) { (t: Torrent) in Text(t.category).foregroundStyle(.secondary) }
                    .width(min: 70, ideal: 100)
                    .defaultVisibility(.hidden)
                    .customizationID("category")

                TableColumn("Tags", value: \Torrent.tagsLabel) { (t: Torrent) in Text(t.tagsLabel).foregroundStyle(.secondary) }
                    .width(min: 70, ideal: 120)
                    .defaultVisibility(.hidden)
                    .customizationID("tags")

                TableColumn("Added On", value: \Torrent.addedOn) { (t: Torrent) in Text(Format.date(t.addedOn)).foregroundStyle(.secondary) }
                    .width(min: 110, ideal: 150)
                    .defaultVisibility(.hidden)
                    .customizationID("addedOn")

                TableColumn("Completed On", value: \Torrent.completedSort) { (t: Torrent) in Text(Format.date(t.completedOn)).foregroundStyle(.secondary) }
                    .width(min: 110, ideal: 150)
                    .defaultVisibility(.hidden)
                    .customizationID("completedOn")

                TableColumn("Downloaded", value: \Torrent.downloaded) { (t: Torrent) in Text(Format.size(t.downloaded)).monospacedDigit() }
                    .width(min: 80, ideal: 96)
                    .defaultVisibility(.hidden)
                    .customizationID("downloaded")
            }

            Group {
                TableColumn("Uploaded", value: \Torrent.uploaded) { (t: Torrent) in Text(Format.size(t.uploaded)).monospacedDigit() }
                    .width(min: 80, ideal: 96)
                    .defaultVisibility(.hidden)
                    .customizationID("uploaded")

                TableColumn("Remaining", value: \Torrent.remaining) { (t: Torrent) in Text(Format.size(t.remaining)).monospacedDigit() }
                    .width(min: 70, ideal: 90)
                    .defaultVisibility(.hidden)
                    .customizationID("remaining")

                TableColumn("Availability", value: \Torrent.availability) { (t: Torrent) in Text(Format.availability(t.availability)).monospacedDigit() }
                    .width(min: 70, ideal: 90)
                    .defaultVisibility(.hidden)
                    .customizationID("availability")

                TableColumn("Save Path", value: \Torrent.savePath) { (t: Torrent) in Text(t.savePath).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                    .width(min: 120, ideal: 200)
                    .defaultVisibility(.hidden)
                    .customizationID("savePath")
            }

            Group {
                TableColumn("Total Size", value: \Torrent.size) { (t: Torrent) in Text(Format.size(t.size)).monospacedDigit() }
                    .width(min: 70, ideal: 90)
                    .defaultVisibility(.hidden)
                    .customizationID("totalSize")

                TableColumn("Popularity", value: \Torrent.popularity) { (t: Torrent) in Text(Format.ratio(t.popularity)).monospacedDigit() }
                    .width(min: 60, ideal: 80)
                    .defaultVisibility(.hidden)
                    .customizationID("popularity")

                TableColumn("Tracker", value: \Torrent.currentTracker) { (t: Torrent) in SecondaryText(t.currentTracker) }
                    .width(min: 120, ideal: 200)
                    .defaultVisibility(.hidden)
                    .customizationID("tracker")

                TableColumn("Down Limit", value: \Torrent.downloadLimit) { (t: Torrent) in Text(t.downloadLimit > 0 ? Format.speed(t.downloadLimit) : "∞").monospacedDigit() }
                    .width(min: 70, ideal: 90)
                    .defaultVisibility(.hidden)
                    .customizationID("downLimit")

                TableColumn("Up Limit", value: \Torrent.uploadLimit) { (t: Torrent) in Text(t.uploadLimit > 0 ? Format.speed(t.uploadLimit) : "∞").monospacedDigit() }
                    .width(min: 70, ideal: 90)
                    .defaultVisibility(.hidden)
                    .customizationID("upLimit")

                TableColumn("Session Download", value: \Torrent.sessionDownloaded) { (t: Torrent) in Text(Format.size(t.sessionDownloaded)).monospacedDigit() }
                    .width(min: 90, ideal: 120)
                    .defaultVisibility(.hidden)
                    .customizationID("sessionDownload")

                TableColumn("Session Upload", value: \Torrent.sessionUploaded) { (t: Torrent) in Text(Format.size(t.sessionUploaded)).monospacedDigit() }
                    .width(min: 90, ideal: 110)
                    .defaultVisibility(.hidden)
                    .customizationID("sessionUpload")
            }

            Group {
                TableColumn("Time Active", value: \Torrent.activeTime) { (t: Torrent) in Text(Format.eta(t.activeTime)).monospacedDigit() }
                    .width(min: 70, ideal: 90)
                    .defaultVisibility(.hidden)
                    .customizationID("timeActive")

                TableColumn("Incomplete Path", value: \Torrent.incompletePath) { (t: Torrent) in SecondaryText(t.incompletePath) }
                    .width(min: 120, ideal: 200)
                    .defaultVisibility(.hidden)
                    .customizationID("incompletePath")

                TableColumn("Completed", value: \Torrent.completedBytes) { (t: Torrent) in Text(Format.size(t.completedBytes)).monospacedDigit() }
                    .width(min: 70, ideal: 90)
                    .defaultVisibility(.hidden)
                    .customizationID("completedBytes")

                TableColumn("Ratio Limit", value: \Torrent.ratioLimitSort) { (t: Torrent) in Text(t.ratioLimitLabel).monospacedDigit() }
                    .width(min: 60, ideal: 80)
                    .defaultVisibility(.hidden)
                    .customizationID("ratioLimit")

                TableColumn("Last Seen Complete", value: \Torrent.lastSeenSort) { (t: Torrent) in SecondaryText(Format.date(t.lastSeenComplete)) }
                    .width(min: 110, ideal: 150)
                    .defaultVisibility(.hidden)
                    .customizationID("lastSeenComplete")

                TableColumn("Last Activity", value: \Torrent.lastActivitySort) { (t: Torrent) in SecondaryText(Format.date(t.lastActivity)) }
                    .width(min: 110, ideal: 150)
                    .defaultVisibility(.hidden)
                    .customizationID("lastActivity")
            }

            Group {
                TableColumn("Info Hash v1", value: \Torrent.infoHashV1) { (t: Torrent) in SecondaryText(t.infoHashV1) }
                    .width(min: 120, ideal: 260)
                    .defaultVisibility(.hidden)
                    .customizationID("hashV1")

                TableColumn("Info Hash v2", value: \Torrent.infoHashV2) { (t: Torrent) in SecondaryText(t.infoHashV2) }
                    .width(min: 120, ideal: 260)
                    .defaultVisibility(.hidden)
                    .customizationID("hashV2")

                TableColumn("Reannounce In", value: \Torrent.nextAnnounce) { (t: Torrent) in Text(t.state.isPaused ? "" : Format.eta(t.nextAnnounce)).monospacedDigit() }
                    .width(min: 80, ideal: 100)
                    .defaultVisibility(.hidden)
                    .customizationID("reannounce")

                TableColumn("Private", value: \Torrent.privateLabel) { (t: Torrent) in SecondaryText(t.privateLabel) }
                    .width(min: 50, ideal: 60)
                    .defaultVisibility(.hidden)
                    .customizationID("private")
            }
        } rows: {
            ForEach(model.filteredTorrents) { torrent in
                TableRow(torrent).draggable(TorrentDrag(id: torrent.id))
            }
        }
        .tableStyle(.bordered(alternatesRowBackgrounds: alternatingRows))
        .font(.callout)
        .compactTable(growing: "Name")
    }

    private func handleDoubleClick(_ id: Torrent.ID) {
        guard let torrent = model.torrent(id) else { return }
        let completed = torrent.progress >= 1.0
        switch completed ? dblCompleted : dblDownloading {
        case 1: model.showInFinder(id)
        case 2: break
        default: if torrent.state.isPaused { model.start([id]) } else { model.stop([id]) }
        }
    }
}

private struct SecondaryText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View { Text(text).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(text) }
}

private struct NameCell: View {
    let name: String
    let state: TorrentState

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: state.symbol)
                .foregroundStyle(RowTint(color: state.tint))
                .frame(width: 16)
                .accessibilityLabel(state.displayName)
            Text(name)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .help(name)
    }
}

private struct StatusCell: View {
    let state: TorrentState
    let label: String
    let isTinted: Bool

    var body: some View {
        Text(label)
            .foregroundStyle(RowTint(color: isTinted ? state.tint : .primary))
            .lineLimit(1)
    }
}

/// Speeds of zero step back, so the torrents that are moving stand out.
private struct SpeedCell: View {
    let speed: Int64
    let tint: Color

    var body: some View {
        Text(Format.speed(speed))
            .foregroundStyle(speed > 0 ? AnyShapeStyle(RowTint(color: tint)) : AnyShapeStyle(.tertiary))
            .monospacedDigit()
    }
}

#Preview {
    TorrentTableView()
        .environment(AppModel())
        .frame(width: 820, height: 320)
}
