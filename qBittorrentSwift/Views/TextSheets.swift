import SwiftUI

/// Adds several links at once, one per line.
struct LinksSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    /// Not a constant in `body`, see `LineSheet`.
    private var links: [URL] { AppModel.links(in: text) }

    var body: some View {
        let unknown = text.split(whereSeparator: \.isNewline).count { !$0.allSatisfy(\.isWhitespace) } - links.count
        DialogFrame("Add torrent links", note: "One per line: magnet links, addresses of torrent files, or info hashes.", width: 460) {
            LinesEditor(text: $text).frame(height: 130).accessibilityLabel("Links")
        } extra: {
            if unknown > 0 { Text("\(counted(unknown, "line")) \(unknown == 1 ? "isn\u{2019}t a link" : "aren\u{2019}t links")").foregroundStyle(.secondary) }
        } buttons: {
            CancelButton { dismiss() }
            Button(links.isEmpty ? "Add" : "Add \(counted(links.count, "Torrent"))") { dismiss(); model.open(links) }.keyboardShortcut(.defaultAction).disabled(links.isEmpty)
        }
        .onAppear {
            // What was just copied is most likely what should be added.
            let clipboard = NSPasteboard.general.string(forType: .string) ?? ""
            if !AppModel.links(in: clipboard).isEmpty { text = clipboard }
        }
    }
}

/// All trackers of a torrent as text, with an empty line between tiers.
struct TrackersSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: Torrent.ID
    @State private var text = ""

    var body: some View {
        let tiers = AppModel.tiers(in: text)
        DialogFrame("Edit trackers", width: 480) {
            TorrentsBox(torrents: model.torrent(id).map { [$0] } ?? [])
            LinesEditor(text: $text).frame(height: 170).accessibilityLabel("Trackers")
            Text("An empty line starts the next tier. It is used when the one above doesn\u{2019}t answer.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } extra: {
            Text("\(counted(tiers.reduce(0) { $0 + $1.count }, "tracker")) in \(counted(tiers.count, "tier"))").foregroundStyle(.secondary)
        } buttons: {
            CancelButton { dismiss() }
            Button("Save") { model.setTrackers(id, text: text); dismiss() }.keyboardShortcut(.defaultAction)
        }
        .onAppear { model.engine.loadDetails(id) { text = model.trackersText(id) } }
    }
}

/// A plain text box for lists: no wrapping surprises, no smart quotes.
struct LinesEditor: View {
    @Binding var text: String
    /// Shown while the box is empty.
    var example = ""

    var body: some View {
        TextEditor(text: $text)
            .font(.callout.monospaced())
            .autocorrectionDisabled()
            .scrollContentBackground(.hidden)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(example).font(.callout.monospaced()).foregroundStyle(.tertiary).lineLimit(1).padding(.leading, 5).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .padding(6)
            .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
    }
}

/// Renames many files of a torrent with search and replace.
struct RenameFilesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: Torrent.ID

    enum Part: String, CaseIterable, Identifiable {
        case name = "Name", fileExtension = "Extension", both = "Name and extension"
        var id: String { rawValue }
    }

    @State private var files: [EngineFile] = []
    @State private var excluded = Set<Int>()
    @State private var search = ""
    @State private var replacement = ""
    @State private var usesRegex = false
    @State private var matchesCase = false
    @State private var replacesAll = true
    @State private var part = Part.name

    private struct Row: Identifiable {
        var file: EngineFile
        /// The new name in pieces, to mark the new ones.
        var pieces: [Piece]
        var id: Int { file.index }
        var name: String { (file.path as NSString).lastPathComponent }
        var newName: String { pieces.map(\.text).joined() }
        var isChanged: Bool { name != newName }
    }

    private struct Piece {
        var text: String
        var isNew = false
    }

    private var rows: [Row] { files.map { Row(file: $0, pieces: newName(for: $0)) } }
    /// The action asks for these again, see `LineSheet`.
    private var changes: [Row] { rows.filter { $0.isChanged && !excluded.contains($0.id) } }

    var body: some View {
        let rows = rows, changes = changes
        let problem = problem(changes)
        DialogFrame("Rename files", width: 560) {
            Form {
                TextField("Find", text: $search)
                TextField("Replace with", text: $replacement)
                Picker("In", selection: $part) { ForEach(Part.allCases) { Text($0.rawValue).tag($0) } }.fixedSize()
            }
            .formStyle(.columns)
            HStack(spacing: 16) {
                Toggle("Every match", isOn: $replacesAll)
                Toggle("Match case", isOn: $matchesCase)
                Toggle("Regular expression", isOn: $usesRegex)
            }
            if !rows.isEmpty { RowsBox(items: rows, limit: 5, height: 230, row: line) }
        } extra: {
            if let problem { Text(problem).foregroundStyle(QB.error) }
        } buttons: {
            CancelButton { dismiss() }
            Button(changes.isEmpty ? "Rename" : "Rename \(counted(changes.count, "File"))") {
                for row in self.changes { model.engine.renameFile(id, index: row.id, path: path(row)) }
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(changes.isEmpty || problem != nil)
        }
        .onAppear { model.engine.loadDetails(id) { files = model.engine.files(id) } }
    }

    private func line(_ row: Row) -> some View {
        let isOn = row.isChanged && !excluded.contains(row.id)
        return HStack(spacing: 8) {
            Toggle(row.name, isOn: Binding(get: { isOn }, set: { if $0 { excluded.remove(row.id) } else { excluded.insert(row.id) } }))
                .labelsHidden().disabled(!row.isChanged)
            FileIcon(name: row.name)
            VStack(alignment: .leading, spacing: 1) {
                (isOn ? marked(row) : Text(row.name)).lineLimit(1).truncationMode(.middle)
                Text(isOn ? row.name : "stays the same").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .help(row.file.path)
        }
        .opacity(isOn ? 1 : 0.55)
    }

    private func marked(_ row: Row) -> Text {
        var name = AttributedString()
        for piece in row.pieces {
            var text = AttributedString(piece.text)
            if piece.isNew { text.foregroundColor = .accentColor; text.inlinePresentationIntent = .stronglyEmphasized }
            name += text
        }
        return Text(name)
    }

    private func path(_ row: Row) -> String {
        let folder = (row.file.path as NSString).deletingLastPathComponent
        return folder.isEmpty ? row.newName : folder + "/" + row.newName
    }

    private func problem(_ changes: [Row]) -> String? {
        if usesRegex, !search.isEmpty, (try? NSRegularExpression(pattern: search)) == nil { return "The expression isn\u{2019}t complete." }
        if changes.contains(where: { $0.newName.isEmpty || $0.newName.contains("/") || $0.newName.hasPrefix("..") }) { return "A name would be empty or have a / in it." }
        let renamed = Dictionary(uniqueKeysWithValues: changes.map { ($0.id, path($0)) })
        let paths = files.map { (renamed[$0.index] ?? $0.path).lowercased() }
        return Set(paths).count < paths.count ? "Two files would have the same name." : nil
    }

    private func newName(for file: EngineFile) -> [Piece] {
        let name = (file.path as NSString).lastPathComponent
        let base = (name as NSString).deletingPathExtension, ending = (name as NSString).pathExtension
        switch part {
        case .both: return replaced(name)
        case .name: return replaced(base) + (ending.isEmpty ? [] : [Piece(text: "." + ending)])
        case .fileExtension: return ending.isEmpty ? [Piece(text: name)] : [Piece(text: base + ".")] + replaced(ending)
        }
    }

    private func replaced(_ text: String) -> [Piece] {
        guard !search.isEmpty else { return [Piece(text: text)] }
        let pattern = usesRegex ? search : NSRegularExpression.escapedPattern(for: search)
        let template = usesRegex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
        guard let regex = try? NSRegularExpression(pattern: pattern, options: matchesCase ? [] : .caseInsensitive) else { return [Piece(text: text)] }
        let whole = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: whole.length))
        var pieces: [Piece] = [], end = 0
        for match in replacesAll ? matches[...] : matches.prefix(1) {
            pieces.append(Piece(text: whole.substring(with: NSRange(location: end, length: match.range.location - end))))
            pieces.append(Piece(text: regex.replacementString(for: match, in: text, offset: 0, template: template), isNew: true))
            end = match.range.upperBound
        }
        return pieces + [Piece(text: whole.substring(from: end))]
    }
}

#if DEBUG
#Preview("Links") { LinksSheet().environment(AppModel()) }
#Preview("Trackers") { let model = AppModel(); TrackersSheet(id: model.torrents[1].id).environment(model) }
#Preview("Rename files") { let model = AppModel(); RenameFilesSheet(id: model.torrents[0].id).environment(model) }
#endif
