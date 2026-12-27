import SwiftUI

struct TorrentTableView: View {
    @Environment(AppModel.self) private var model

    @AppStorage("colorByState") private var colorByState = false
    @AppStorage("alternatingRows") private var alternatingRows = true

    /// Which columns show, their order and width. Kept between launches.
    @AppStorage private var storedColumns: TableColumnCustomization<Torrent>
    @State private var columnCustomization = TableColumnCustomization<Torrent>()
    @State private var isPacked = false
    private let look: TableLook

    init(look: TableLook) {
        self.look = look
        _storedColumns = AppStorage(wrappedValue: TableColumnCustomization(), look == .minimal ? "minimalTableColumns" : "torrentTableColumns")
    }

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

    /// The details can open over the row that was clicked. `BottomPane` waits then, for a second click.
    private func uncoverSelection(_ scroller: ScrollViewProxy) {
        Task {
            try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            while NSEvent.pressedMouseButtons & 1 != 0 { try? await Task.sleep(for: .milliseconds(50)) }
            try? await Task.sleep(for: .milliseconds(150))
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
                        Divider()
                        GroupChoices(model: model)
                    } else {
                        TorrentActions(model: model, summary: model.summary(of: ids))
                    }
                }
                .labelStyle(.titleAndIcon)
            } primaryAction: { ids in
                if let id = model.summary(of: ids).primary { model.doubleClick(id) }
            }
            .onDeleteCommand { model.requestRemoval(model.selectionSummary.ids) }
            .onAppear {
                columnCustomization = storedColumns
                model.adaptSort(to: look)
            }
            // The table stays when the window goes to another computer.
            .onChange(of: ObjectIdentifier(model)) { model.adaptSort(to: look) }
            .onChange(of: columnCustomization) { if isPacked { storedColumns = columnCustomization } }
    }

    private var packing: Binding<Bool> {
        Binding { isPacked } set: { packed in
            isPacked = packed
            if storedColumns != TableColumnCustomization() { columnCustomization = storedColumns }
        }
    }

    @ViewBuilder
    private var table: some View {
        @Bindable var model = model

        // Two tables, because the columns of one can't change while it is on screen.
        switch look {
        case .minimal:
            Table(of: Torrent.self, selection: $model.selection, sortOrder: $model.torrentSort, columnCustomization: $columnCustomization) {
                minimalColumns
                numberColumns
                hiddenColumns
            } rows: { rows }
            .modifier(TorrentListStyle(striped: alternatingRows, list: ObjectIdentifier(model), isPacked: packing) { model.torrentClicked() })
        case .expanded:
            Table(of: Torrent.self, selection: $model.selection, sortOrder: $model.torrentSort, columnCustomization: $columnCustomization) {
                expandedColumns
                numberColumns
                hiddenColumns
            } rows: { rows }
            .modifier(TorrentListStyle(striped: alternatingRows, list: ObjectIdentifier(model), isPacked: packing) { model.torrentClicked() })
        }
    }

    private typealias Sort = KeyPathComparator<Torrent>

    @TableColumnBuilder<Torrent, Sort>
    private var minimalColumns: some TableColumnContent<Torrent, Sort> {
        TableColumn("Name", value: \Torrent.name) { (t: Torrent) in NameCell(name: t.name, state: t.state, hasQuietEnd: true) }
            .width(min: 160, ideal: 200)
            .customizationID("name")

        TableColumn("Size", value: \Torrent.selectedSize) { (t: Torrent) in NumberCell(t.selectedSize > 0 ? Format.size(t.selectedSize) : "", in: t) }
            .width(min: 66, ideal: 66)
            .alignment(.trailing)
            .customizationID("size")

        TableColumn("State", value: \Torrent.stateSort) { (t: Torrent) in StateBar(state: t.state, progress: t.progress, isForced: t.isForced) }
            .width(min: 116, ideal: 116)
            .customizationID("state")

        TableColumn("Speed", value: \Torrent.shownSpeed) { (t: Torrent) in OneSpeedCell(download: t.downloadSpeed, upload: t.uploadSpeed) }
            .width(min: 88, ideal: 88)
            .alignment(.trailing)
            .customizationID("speed")

        // Hidden: the upload of a torrent that still downloads isn't in Speed.
        TableColumn("Up", value: \Torrent.uploadSpeed) { (t: Torrent) in SpeedCell(speed: t.uploadSpeed, tint: QB.seeding) }
            .width(min: 72, ideal: 72)
            .alignment(.trailing)
            .defaultVisibility(.hidden)
            .customizationID("upSpeed")
    }

    @TableColumnBuilder<Torrent, Sort>
    private var expandedColumns: some TableColumnContent<Torrent, Sort> {
        TableColumn("Name", value: \Torrent.name) { (t: Torrent) in NameCell(name: t.name, state: t.state) }
            .width(min: 160, ideal: 200)
            .customizationID("name")

        TableColumn("Size", value: \Torrent.selectedSize) { (t: Torrent) in NumberCell(t.selectedSize > 0 ? Format.size(t.selectedSize) : "", in: t) }
            .width(min: 66, ideal: 66)
            .alignment(.trailing)
            .customizationID("size")

        TableColumn("Progress", value: \Torrent.progress) { (t: Torrent) in CustomProgressBar(value: t.progress, fill: t.state.progressTint) }
            .width(min: 84, ideal: 96)
            .customizationID("progress")

        TableColumn("Status", value: \Torrent.statusSort) { (t: Torrent) in StatusCell(state: t.state, label: t.statusLabel, isTinted: colorByState) }
            .width(min: 82, ideal: 82)
            .customizationID("status")

        TableColumn("Down", value: \Torrent.downloadSpeed) { (t: Torrent) in SpeedCell(speed: t.downloadSpeed, tint: QB.downloading) }
            .width(min: 72, ideal: 72)
            .alignment(.trailing)
            .customizationID("downSpeed")

        TableColumn("Up", value: \Torrent.uploadSpeed) { (t: Torrent) in SpeedCell(speed: t.uploadSpeed, tint: QB.seeding) }
            .width(min: 72, ideal: 72)
            .alignment(.trailing)
            .customizationID("upSpeed")
    }

    @TableColumnBuilder<Torrent, Sort>
    private var numberColumns: some TableColumnContent<Torrent, Sort> {
        TableColumn("ETA", value: \Torrent.etaSort) { (t: Torrent) in NumberCell((t.eta ?? 0) > 0 ? Format.eta(t.eta) : "", in: t) }
            .width(min: 50, ideal: 50)
            .alignment(.trailing)
            .customizationID("eta")

        TableColumn("Seeds", value: \Torrent.seedsConnected) { (t: Torrent) in SwarmCell(connected: t.seedsConnected, total: t.seedsTotal) }
            .width(min: 58, ideal: 58)
            .alignment(.trailing)
            .customizationID("seeds")

        TableColumn("Peers", value: \Torrent.peersConnected) { (t: Torrent) in SwarmCell(connected: t.peersConnected, total: t.peersTotal) }
            .width(min: 52, ideal: 52)
            .alignment(.trailing)
            .customizationID("peers")

        TableColumn("Ratio", value: \Torrent.ratio) { (t: Torrent) in NumberCell(Format.ratio(t.ratio), in: t) }
            .width(min: 40, ideal: 40)
            .alignment(.trailing)
            .customizationID("ratio")

        TableColumn("#", value: \Torrent.queueSort) { (t: Torrent) in
            Text(t.queueLabel).foregroundStyle(.quiet).monospacedDigit()
        }
        .width(min: 22, ideal: 22)
        .defaultVisibility(.hidden)
        .customizationID("queue")
    }

    @TableColumnBuilder<Torrent, Sort>
    private var hiddenColumns: some TableColumnContent<Torrent, Sort> {
        // Hidden by default — toggle from the column header menu. Plain columns (no
        // sort comparator) to keep the table builder cheap enough to type-check.
        Group {
            TableColumn("Category", value: \Torrent.category) { (t: Torrent) in Text(t.category).foregroundStyle(.quiet) }
                .width(min: 70, ideal: 100)
                .defaultVisibility(.hidden)
                .customizationID("category")

            TableColumn("Tags", value: \Torrent.tagsLabel) { (t: Torrent) in Text(t.tagsLabel).foregroundStyle(.quiet) }
                .width(min: 70, ideal: 120)
                .defaultVisibility(.hidden)
                .customizationID("tags")

            TableColumn("Added On", value: \Torrent.addedOn) { (t: Torrent) in Text(Format.date(t.addedOn)).foregroundStyle(.quiet) }
                .width(min: 110, ideal: 150)
                .defaultVisibility(.hidden)
                .customizationID("addedOn")

            TableColumn("Completed On", value: \Torrent.completedSort) { (t: Torrent) in Text(Format.date(t.completedOn)).foregroundStyle(.quiet) }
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

            TableColumn("Save Path", value: \Torrent.savePath) { (t: Torrent) in Text(t.savePath).foregroundStyle(.quiet).lineLimit(1).truncationMode(.middle) }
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
    }

    @TableRowBuilder<Torrent>
    private var rows: some TableRowContent<Torrent> {
        if model.usesGroups {
            ForEach(model.torrentGroups) { group in
                Section {
                    ForEach(model.closedGroups.contains(group.id) ? [] : group.torrents) { row($0) }
                } header: {
                    GroupHeader(model: model, group: group)
                }
            }
        } else {
            ForEach(model.filteredTorrents) { row($0) }
        }
    }

    private func row(_ torrent: Torrent) -> some TableRowContent<Torrent> {
        TableRow(torrent).draggable(TorrentDrag(id: torrent.id))
    }
}

/// The same for both looks.
private struct TorrentListStyle: ViewModifier {
    let striped: Bool
    let list: AnyHashable
    let isPacked: Binding<Bool>
    let clicked: () -> Void

    func body(content: Content) -> some View {
        content
            .tableStyle(.bordered(alternatesRowBackgrounds: striped))
            .font(.callout)
            .compactTable(growing: "Name", rowHeight: 22, list: list, isPacked: isPacked, rowClicked: clicked)
    }
}

/// "Downloading 5, 11.5 MiB/s". A click closes the group or opens it again.
private struct GroupHeader: View {
    /// Given by hand: the title of a section doesn't get the environment of its table.
    let model: AppModel
    let group: TorrentGroup

    var body: some View {
        let isOpen = !model.closedGroups.contains(group.id)
        Button {
            if isOpen { model.closedGroups.insert(group.id) } else { model.closedGroups.remove(group.id) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .frame(width: 16)
                Text(group.name).fontWeight(.semibold).foregroundStyle(.primary)
                Text(facts).foregroundStyle(.secondary).monospacedDigit()
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .font(.callout)
        .accessibilityValue(isOpen ? "Open" : "Closed")
    }

    private var facts: String {
        var facts = ["\(group.torrents.count)"]
        if group.downloadSpeed > 0 { facts.append("↓ " + Format.speed(group.downloadSpeed)) }
        if group.uploadSpeed > 0 { facts.append("↑ " + Format.speed(group.uploadSpeed)) }
        return facts.joined(separator: "  ")
    }
}

/// Numbers stand on the right, so they line up. Those of a stopped torrent are grey.
private struct NumberCell: View {
    let text: String
    let isOff: Bool

    init(_ text: String, in torrent: Torrent) {
        self.text = text
        isOff = torrent.state.isPaused || torrent.state == .completed
    }

    var body: some View {
        Text(text).monospacedDigit().lineLimit(1)
            .foregroundStyle(isOff ? AnyShapeStyle(.quiet) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// "14 (632)": connected, and all there are.
private struct SwarmCell: View {
    let connected: Int
    let total: Int

    var body: some View {
        (Text("\(connected)").foregroundStyle(connected > 0 ? AnyShapeStyle(.primary) : AnyShapeStyle(.quiet)) + Text(" (\(total))").foregroundStyle(.quiet))
            .monospacedDigit().lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct SecondaryText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View { Text(text).foregroundStyle(.quiet).lineLimit(1).truncationMode(.middle).help(text) }
}

private struct NameCell: View {
    let name: String
    let state: TorrentState
    /// The technical part is grey.
    var hasQuietEnd = false

    var body: some View {
        HStack(spacing: 6) {
            StatusIcon(state: state)
            if hasQuietEnd {
                TorrentTitle(name: name, isQuiet: isQuiet)
            } else {
                Text(name)
                    .foregroundStyle(isQuiet ? AnyShapeStyle(.quiet) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .help(name)
    }

    private var isQuiet: Bool { state.isPaused || state == .completed }
}

private struct StatusCell: View {
    let state: TorrentState
    let label: String
    let isTinted: Bool

    var body: some View {
        // The long name would make the column twice as wide for a state that is over soon.
        ViewThatFits(in: .horizontal) {
            Text(label)
            Text(label.replacing("Downloading metadata", with: "Metadata"))
        }
        .foregroundStyle(isTinted || state == .error ? AnyShapeStyle(RowTint(color: state.tint)) : isQuiet ? AnyShapeStyle(.quiet) : AnyShapeStyle(.primary))
        .lineLimit(1)
    }

    /// Nothing is happening, and nothing will by itself.
    private var isQuiet: Bool { state.isPaused || [.completed, .stalledUploading, .queuedUpload].contains(state) }
}

/// Speeds of zero step back, so the torrents that are moving stand out.
private struct SpeedCell: View {
    let speed: Int64
    let tint: Color

    var body: some View {
        // Nothing instead of "0 B/s", so that you see at once where something moves.
        Text(speed > 0 ? Format.speed(speed) : "")
            .foregroundStyle(RowTint(color: tint))
            .monospacedDigit().lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// "↓ 8.6 MiB/s" while something comes in, and "↑ 1.4 MiB/s" after that.
private struct OneSpeedCell: View {
    let download: Int64
    let upload: Int64

    var body: some View {
        Text(download > 0 ? "↓ " + Format.speed(download) : upload > 0 ? "↑ " + Format.speed(upload) : "")
            .foregroundStyle(RowTint(color: download > 0 ? QB.downloading : QB.seeding))
            .monospacedDigit().lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

#Preview {
    TorrentTableView(look: .minimal)
        .environment(AppModel())
        .frame(width: 820, height: 320)
}
