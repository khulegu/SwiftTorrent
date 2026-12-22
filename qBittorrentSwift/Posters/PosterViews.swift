import SwiftUI

/// A poster, or the torrent icon in a box of the same size when there is none.
struct PosterImage: View {
    let poster: Poster?
    let width: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: width > 60 ? 6 : 4, style: .continuous)
        Group {
            if let poster, let picture = PosterStore.shared.picture(poster) {
                Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: width, height: width * 1.5)
                    .clipShape(shape)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .accessibilityLabel("Poster of \(poster.title)")
            } else {
                TorrentIcon().frame(width: width * 0.62, height: width * 0.62)
                    .frame(width: width, height: width * 1.5)
                    .background(.quinary, in: shape)
                    .overlay { shape.strokeBorder(.quaternary) }
            }
        }
    }
}

struct TorrentIcon: View {
    var body: some View {
        Image(nsImage: NSImage(named: "TorrentFile") ?? NSWorkspace.shared.icon(for: .torrent)).resizable().accessibilityHidden(true)
    }
}

/// The title above the details: "Pioneer One", "2010 · TV show, season 1 · TVmaze".
struct PosterTitle: View {
    let torrent: Torrent
    let poster: Poster?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(poster?.title ?? torrent.name).font(.title3.weight(.semibold)).lineLimit(2).textSelection(.enabled)
            if let poster {
                HStack(spacing: 4) {
                    Text(facts(poster) + " ·")
                    Link(poster.source.label, destination: poster.page).help("Open the page about it")
                }
                .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func facts(_ poster: Poster) -> String {
        var kind = poster.kind.label
        if poster.kind == .tv, let season = PosterStore.shared.guess(torrent)?.season { kind += ", season \(season)" }
        return [poster.year.map(String.init), kind].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Another poster for a torrent, or none.
struct ChoosePosterSheet: View {
    @Environment(\.dismiss) private var dismiss
    let torrent: Torrent
    @State private var kind: TitleGuess.Kind
    @State private var text: String
    @State private var asked = ""
    @State private var results: [Poster] = []
    @State private var pictures: [Poster.ID: NSImage] = [:]
    @State private var chosen: Poster.ID?
    @State private var problem: String?
    @State private var isBusy = false

    init(torrent: Torrent) {
        self.torrent = torrent
        let guess = PosterStore.shared.guess(torrent)
        _kind = State(initialValue: guess?.kind ?? .film)
        _text = State(initialValue: guess?.title ?? TitleGuess.spaced(torrent.name))
        _chosen = State(initialValue: PosterStore.shared.poster(for: torrent)?.id)
    }

    private var question: String { "\(kind.rawValue)|\(text.trimmingCharacters(in: .whitespaces))" }
    private var isNewQuestion: Bool { question != asked }

    var body: some View {
        DialogFrame("Choose a poster", width: 440) {
            HStack {
                Picker("Kind", selection: $kind) { ForEach(TitleGuess.Kind.allCases) { Text($0.label).tag($0) } }.labelsHidden().fixedSize()
                TextField("Title", text: $text)
                Button("Search") { Task { await search() } }
                    .keyboardShortcut(isNewQuestion ? .defaultAction : nil)
                    .disabled(isBusy || text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            found.frame(height: 196)
        } extra: {
            Button("No Poster") { finish(nil) }.disabled(isBusy)
        } buttons: {
            CancelButton { dismiss() }
            Button("Use This") { finish(results.first { $0.id == chosen }) }
                .keyboardShortcut(isNewQuestion ? nil : .defaultAction)
                .disabled(isBusy || !results.contains { $0.id == chosen })
        }
        // A name that says nothing isn't sent before the person has looked at it.
        .task { if PosterStore.shared.guess(torrent) != nil { await search() } }
        .onChange(of: kind) { Task { await search() } }
    }

    @ViewBuilder
    private var found: some View {
        if let problem {
            Text(problem).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if results.isEmpty {
            Group { if isBusy { ProgressView().controlSize(.small) } else { Text(asked.isEmpty ? "Type a title and search." : "Nothing found").foregroundStyle(.secondary) } }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 4) { ForEach(results) { tile($0) } }
            }
        }
    }

    private func tile(_ poster: Poster) -> some View {
        let isChosen = poster.id == chosen
        let shape = RoundedRectangle(cornerRadius: 9)
        return Button { chosen = poster.id } label: {
            VStack(spacing: 2) {
                Group {
                    if let picture = pictures[poster.id] { Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill) } else { Rectangle().fill(.quinary) }
                }
                .frame(width: 88, height: 132).clipShape(.rect(cornerRadius: 5)).padding(.bottom, 3)
                Text(poster.title).font(.callout).lineLimit(1)
                Text(poster.year.map(String.init) ?? " ").font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 88)
            .padding(6)
            .background(isChosen ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(.clear), in: shape)
            .overlay { if isChosen { shape.strokeBorder(Color.accentColor, lineWidth: 2) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(poster.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .task { if pictures[poster.id] == nil { pictures[poster.id] = await PosterStore.shared.preview(poster) } }
    }

    private func search() async {
        let title = text.trimmingCharacters(in: .whitespaces), question = question
        guard !title.isEmpty else { return }
        asked = question
        problem = nil
        results = []
        isBusy = true
        do {
            let answer = try await PosterStore.shared.search(title, kind: kind)
            guard asked == question else { return }   // another one was asked since
            results = answer
            if !answer.contains(where: { $0.id == chosen }) { chosen = (PosterServices.match(TitleGuess(kind: kind, title: title), in: answer) ?? answer.first)?.id }
        } catch {
            guard asked == question else { return }
            problem = error.localizedDescription
        }
        isBusy = false
    }

    private func finish(_ poster: Poster?) {
        isBusy = true
        Task {
            do {
                try await PosterStore.shared.choose(poster, for: torrent)
                dismiss()
            } catch PosterError.answer(404) {
                problem = "Steam has no tall picture of this game."
            } catch {
                problem = error.localizedDescription
            }
            isBusy = false
        }
    }
}

/// In Settings > Behavior.
struct PosterSettingsSection: View {
    @Bindable private var store = PosterStore.shared
    @State private var size: Int64 = 0

    var body: some View {
        Section {
            Toggle("Show posters and covers", isOn: $store.isOn)
            if store.isOn {
                KeychainField(title: "TMDB key, for films", item: PosterStore.keyItem) { store.keyChanged() }
                if case .wrongKey = store.keyProblem { Text("TMDB doesn\u{2019}t know this key.").foregroundStyle(.red) }
            }
            if size > 0 {
                LabeledContent("Saved pictures") {
                    HStack {
                        Text(Format.size(size))
                        Button("Empty") { store.empty(); size = 0 }.help("Also forgets the posters you chose")
                    }
                }
            }
        } header: { Text("Posters") } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Sends the title and year of films, TV shows and games to TMDB, TVmaze and Steam. Private torrents are never sent.")
                if store.isOn { Link("Get a free key from TMDB", destination: URL(string: "https://www.themoviedb.org/settings/api")!) }
            }
        }
        .onAppear { size = store.savedSize() }
    }
}
