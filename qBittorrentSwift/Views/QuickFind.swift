import SwiftUI
import AppKit

/// Something the search field can go to or do.
struct QuickFindAnswer: Identifiable {
    enum Kind: String, CaseIterable {
        case recent = "Last Used", place = "Go To", torrent = "Torrents", command = "Commands"
    }

    enum Icon { case symbol(String, Color? = nil), sign(StatusSign), state(TorrentState) }

    let id: String
    var kind: Kind
    let title: String
    let icon: Icon
    /// The shortcut of a command, or how many torrents a filter has. Asked only for what is shown.
    var detail: @MainActor () -> String = { "" }
    let run: @MainActor () -> Void
}

/// All answers, and the ones that fit what was typed.
@MainActor
struct QuickFindAnswers {
    let model: AppModel
    let openSettings: () -> Void
    let openCreator: () -> Void

    private static let recentsKey = "quickFindRecents"

    func fitting(_ text: String) -> [QuickFindAnswer] {
        let words = Self.plain(text.trimmingCharacters(in: .whitespaces))
        guard !words.isEmpty else { return recents }
        return best(places, words) + best(torrents(named: words), words) + best(commands, words)
    }

    static func remember(_ answer: QuickFindAnswer) {
        let old = UserDefaults.standard.stringArray(forKey: recentsKey) ?? []
        UserDefaults.standard.set(Array(([answer.id] + old.filter { $0 != answer.id }).prefix(4)), forKey: recentsKey)
    }

    /// "Rick.and.Morty" is found with "rick and". Every character keeps its place.
    nonisolated static func plain(_ text: String) -> String { String(text.map { "._-".contains($0) ? " " : $0 }) }

    /// Which characters of the title were typed.
    static func range(of text: String, in title: String) -> Range<Int>? {
        let title = plain(title), text = plain(text.trimmingCharacters(in: .whitespaces))
        guard let found = title.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) else { return nil }
        let start = title.distance(from: title.startIndex, to: found.lowerBound)
        return start..<start + title.distance(from: found.lowerBound, to: found.upperBound)
    }

    /// The start of the name is best, then the start of a word, then anywhere in it.
    private static func rank(_ title: String, _ words: String) -> Int {
        let title = plain(title)
        guard let found = title.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) else { return 0 }
        if found.lowerBound == title.startIndex { return 3 }
        return title[title.index(before: found.lowerBound)].isLetter || title[title.index(before: found.lowerBound)].isNumber ? 1 : 2
    }

    private func best(_ answers: [QuickFindAnswer], _ words: String) -> [QuickFindAnswer] {
        let ranked = answers.map { (Self.rank($0.title, words), $0) }
        return Array([3, 2, 1].flatMap { rank in ranked.filter { $0.0 == rank }.map(\.1) }.prefix(4))
    }

    private var recents: [QuickFindAnswer] {
        let ids = UserDefaults.standard.stringArray(forKey: Self.recentsKey) ?? []
        guard !ids.isEmpty else { return [] }
        let known = places + commands + model.torrents.filter { ids.contains(torrentID($0)) }.map(answer)
        return ids.compactMap { id in known.first { $0.id == id } }.map { var answer = $0; answer.kind = .recent; return answer }
    }

    // MARK: Torrents

    private func torrentID(_ torrent: Torrent) -> String { "torrent/\(torrent.id)" }

    private func torrents(named words: String) -> [QuickFindAnswer] {
        model.torrents.filter { Self.rank($0.name, words) > 0 }.map(answer)
    }

    private func answer(_ torrent: Torrent) -> QuickFindAnswer {
        QuickFindAnswer(id: torrentID(torrent), kind: .torrent, title: torrent.name, icon: .state(torrent.state)) { model.reveal([torrent.id]) }
    }

    // MARK: Places

    private var places: [QuickFindAnswer] {
        let model = model
        func place(_ row: SidebarSelection, _ icon: QuickFindAnswer.Icon, _ id: String, title: String? = nil) -> QuickFindAnswer {
            QuickFindAnswer(id: id, kind: .place, title: title ?? row.title, icon: icon,
                            detail: { row.group == .page ? "" : model.counts[row].formatted() },
                            run: { model.sidebar.showAll(); model.sidebar.choose(row) })
        }
        var places = StatusFilter.allCases.map { filter in
            place(.status(filter), filter.sign.map { .sign($0) } ?? .symbol(filter.symbol), "status/\(filter.rawValue)", title: filter == .all ? "All Torrents" : nil)
        }
        places += model.categoryNames.map { place(.category($0), .symbol(CategoryIcons.shared[$0].symbol, CategoryIcon.color(of: $0)), "category/\($0)") }
        places.append(place(.uncategorized, .symbol(Symbols.noCategory), "uncategorized"))
        places += model.tagNames.map { place(.tag($0), .symbol("tag"), "tag/\($0)") }
        places += model.counts.trackerHosts.map { place(.tracker($0), .symbol("antenna.radiowaves.left.and.right"), "tracker/\($0)") }
        places.append(place(.trackerError, .symbol("exclamationmark.triangle"), "trackerError"))
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "showSearchTab") as? Bool ?? true { places.append(place(.search, .symbol("magnifyingglass"), "search")) }
        if !model.isRemote, defaults.object(forKey: "rssEnabled") as? Bool ?? true { places.append(place(.rss, .symbol("dot.radiowaves.up.forward"), "rss")) }
        return places
    }

    // MARK: Commands

    private var commands: [QuickFindAnswer] {
        let model = model
        func command(_ title: String, _ symbol: String, _ shortcut: String = "", run: @escaping @MainActor () -> Void) -> QuickFindAnswer {
            QuickFindAnswer(id: "command/\(title)", kind: .command, title: title, icon: .symbol(symbol), detail: { shortcut }, run: run)
        }
        var commands: [QuickFindAnswer] = []

        // For the selected torrents, also when the text hides them now. They are looked up again
        // when the command runs, because then the text is gone.
        let chosen = model.summaryWithoutSearch
        func selected(_ action: @escaping @MainActor (SelectionSummary) -> Void) -> @MainActor () -> Void {
            { if !model.selectionSummary.isEmpty { action(model.selectionSummary) } }
        }
        if chosen.canStart { commands.append(command("Start", "play", "⌘R", run: selected { model.start($0.ids) })) }
        if chosen.canStop { commands.append(command("Stop", "stop", "⌘.", run: selected { model.stop($0.ids) })) }
        if !chosen.isEmpty {
            if !model.isRemote { commands.append(command("Show in Finder", Symbols.finder, "⇧⌘R", run: selected { $0.primary.map(model.showInFinder) })) }
            commands.append(command("Rename…", "pencil", run: selected { $0.primary.map { model.ask(.rename($0)) } }))
            commands.append(command("Move To…", Symbols.moveToFolder, run: selected { chosen in chosen.primary.map { model.chooseLocation(chosen.ids, primary: $0) } }))
            commands.append(command("Remove…", "trash", "⌘⌫", run: selected { model.requestRemoval($0.ids) }))
        }

        commands += [
            command("Start All", "play.circle", "⌥⌘R") { model.startAll() },
            command("Stop All", "stop.circle", "⌥⌘.") { model.stopAll() },
            command("Open Torrent File…", "doc.badge.plus", "⌘O") { model.chooseTorrentFiles() },
            command("Add Torrent Link…", "link", "⇧⌘O") { model.addLink() },
            command("Switch Server…", "rectangle.2.swap", "⌘K") { Servers.shared.isSwitching = true },
            command("Create Torrent…", "doc.badge.gearshape", "⌘N", run: openCreator),
            command(model.alternativeSpeedLimits ? "Turn Off Alternative Speed Limits" : "Turn On Alternative Speed Limits", "tortoise", "⌥⌘L") { model.alternativeSpeedLimits.toggle() },
            command(model.showsDetailPanel ? "Hide Details" : "Show Details", "rectangle.bottomthird.inset.filled", "⌥⌘I") { model.showsDetailPanel.toggle() }
        ]
        commands += ListStyle.allCases.map { style in
            command("Show as \(style.label)", style.symbol) { UserDefaults.standard.set(style.rawValue, forKey: ListStyle.key) }
        }
        commands += TorrentGrouping.allCases.filter { $0 != model.grouping }.map { grouping in
            command(grouping == .none ? "Don’t Use Groups" : "Group by \(grouping.label)", "list.bullet.indent") { model.grouping = grouping }
        }
        if !model.isRemote {
            commands.append(command(model.isSessionPaused ? "Continue Session" : "Pause Session", "pause.circle") { model.isSessionPaused.toggle() })
        }
        commands.append(command("Settings…", "gearshape", "⌘,", run: openSettings))
        return commands
    }
}

/// The answers under the toolbar's search field. The field still filters the list; Return goes to
/// the marked answer. Escape, or a click in the list, closes the answers and keeps the filter.
struct QuickFind: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @State private var field = SearchFieldLink()
    @State private var isInField = false
    @State private var isDismissed = false
    @State private var marked = 0
    /// A pointer that only rests where the answers appear must not mark one.
    @State private var pointer = CGPoint.zero

    private var answers: [QuickFindAnswer] {
        guard isInField, !isDismissed else { return [] }
        return QuickFindAnswers(model: model, openSettings: { openSettings() }, openCreator: { openWindow(id: qBittorrentSwiftApp.creatorWindow) })
            .fitting(model.searchText)
    }

    func body(content: Content) -> some View {
        let answers = answers
        content
            .overlay(alignment: .topTrailing) {
                if !answers.isEmpty { list(answers).padding(.top, 6).padding(.trailing, 10) }
            }
            .background(SearchFieldInput(link: field, focusChanged: focusChanged, take: take))
            .onChange(of: model.searchText) { reset() }
            .onChange(of: answers.isEmpty) { _, isEmpty in model.isFinding = !isEmpty }
            .onDisappear { model.isFinding = false }
    }

    private func list(_ answers: [QuickFindAnswer]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(answers.enumerated()), id: \.element.id) { index, answer in
                if index == 0 || answers[index - 1].kind != answer.kind {
                    Text(answer.kind.rawValue)
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 3)
                        .accessibilityAddTraits(.isHeader)
                }
                Button { run(answer) } label: { QuickFindRow(answer: answer, text: model.searchText, isMarked: index == marked) }
                    .buttonStyle(.plain)
                    .onContinuousHover { phase in
                        guard case .active = phase, NSEvent.mouseLocation != pointer else { return }
                        pointer = NSEvent.mouseLocation
                        marked = index
                    }
            }
        }
        .padding([.horizontal, .bottom], 7)
        .frame(width: 380)
        .modifier(FloatingPanel())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Answers")
    }

    private func reset() {
        marked = 0
        isDismissed = false
        pointer = NSEvent.mouseLocation
    }

    private func focusChanged(_ isInField: Bool) {
        if isInField { reset() }
        self.isInField = isInField
    }

    /// The keys that belong to the answers while the cursor is in the field.
    private func take(_ key: SearchFieldInput.Key) -> Bool {
        let answers = answers
        guard !answers.isEmpty else { return false }
        switch key {
        case .up, .down:
            marked = (marked + (key == .down ? 1 : -1) + answers.count) % answers.count
            AccessibilityNotification.Announcement(answers[marked].title).post()
        case .enter: run(answers[min(marked, answers.count - 1)])
        case .escape: isDismissed = true
        }
        return true
    }

    private func run(_ answer: QuickFindAnswer) {
        QuickFindAnswers.remember(answer)
        isInField = false
        model.isFinding = false
        model.searchText = ""
        model.isSearching = false
        field.goToList()
        model.listFocusCount += 1
        answer.run()
    }
}

private struct QuickFindRow: View {
    let answer: QuickFindAnswer
    let text: String
    let isMarked: Bool

    var body: some View {
        HStack(spacing: 9) {
            icon.frame(width: 18)
            Text(title).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Text(answer.detail()).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(isMarked ? AnyShapeStyle(Color.accentColor.opacity(0.24)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isMarked ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var icon: some View {
        switch answer.icon {
        case .state(let state): StatusIcon(state: state)
        case .sign(let sign): Image(nsImage: sign.image).foregroundStyle(.secondary)
        case .symbol(let name, let tint): Image(symbol: name).imageScale(.medium).foregroundStyle(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary))
        }
    }

    /// What was typed is bold.
    private var title: AttributedString {
        guard let found = QuickFindAnswers.range(of: text, in: answer.title) else { return AttributedString(answer.title) }
        var title = AttributedString(answer.title)
        let start = title.index(title.startIndex, offsetByCharacters: found.lowerBound)
        title[start..<title.index(start, offsetByCharacters: found.count)].inlinePresentationIntent = .stronglyEmphasized
        return title
    }
}

/// Liquid Glass where there is any, for what floats above the list, like the toolbar.
struct FloatingPanel: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 16))
        } else {
            content.background(.regularMaterial, in: .rect(cornerRadius: 12)).shadow(radius: 14, y: 6)
        }
    }
}
