import SwiftUI

/// Adds several links at once, one per line.
struct LinksSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        let links = AppModel.links(in: text)
        VStack(alignment: .leading, spacing: 10) {
            Text("Add Torrent Links").font(.title3.weight(.semibold))
            Text("One per line: magnet links, addresses of torrent files, or info hashes.").foregroundStyle(.secondary)
            LinesEditor(text: $text).frame(height: 180)
            HStack {
                if links.count > 1 { Text("\(links.count) links").foregroundStyle(.secondary) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add") { dismiss(); model.open(links) }.keyboardShortcut(.defaultAction).disabled(links.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560)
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
        VStack(alignment: .leading, spacing: 10) {
            Text("Edit Trackers").font(.title3.weight(.semibold))
            Text("One per line. An empty line starts the next tier, which is used when the one before doesn\u{2019}t answer.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            LinesEditor(text: $text).frame(height: 240)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { model.setTrackers(id, text: text); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear { model.engine.loadDetails(id) { text = model.trackersText(id) } }
    }
}

/// A plain text box for lists: no wrapping surprises, no smart quotes.
struct LinesEditor: View {
    @Binding var text: String

    var body: some View {
        TextEditor(text: $text)
            .font(.body.monospaced())
            .autocorrectionDisabled()
            .scrollContentBackground(.hidden)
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
        case name = "Name", fileExtension = "Extension", both = "Name and Extension"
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
        var newName: String
        var id: Int { file.index }
        var name: String { (file.path as NSString).lastPathComponent }
        var isChanged: Bool { name != newName }
    }

    var body: some View {
        let rows = files.map { Row(file: $0, newName: newName(for: $0)) }
        let changes = rows.filter { $0.isChanged && !excluded.contains($0.id) }
        let problem = problem(changes)
        VStack(alignment: .leading, spacing: 12) {
            Text("Rename Files").font(.title3.weight(.semibold))
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow { Text("Find"); TextField("", text: $search).labelsHidden() }
                GridRow { Text("Replace with"); TextField("", text: $replacement).labelsHidden() }
            }
            HStack(spacing: 16) {
                Toggle("Regular expression", isOn: $usesRegex)
                Toggle("Match case", isOn: $matchesCase)
                Toggle("Every match", isOn: $replacesAll)
                Spacer()
                Picker("In", selection: $part) { ForEach(Part.allCases) { Text($0.rawValue).tag($0) } }.fixedSize()
            }
            Table(rows) {
                TableColumn("") { row in
                    Toggle("", isOn: Binding(get: { !excluded.contains(row.id) }, set: { on in if on { excluded.remove(row.id) } else { excluded.insert(row.id) } }))
                        .labelsHidden()
                }
                .width(20)
                TableColumn("Name") { Text($0.name).lineLimit(1).truncationMode(.middle).help($0.file.path) }
                TableColumn("New Name") { row in
                    Text(row.newName).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(row.isChanged && !excluded.contains(row.id) ? Color.accentColor : .secondary)
                }
            }
            HStack {
                Text(problem ?? (changes.isEmpty ? "Nothing changes yet" : "\(changes.count) files change")).foregroundStyle(problem == nil ? Color.secondary : QB.error)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Rename") {
                    for row in changes { model.engine.renameFile(id, index: row.id, path: path(row)) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(changes.isEmpty || problem != nil)
            }
        }
        .padding(20)
        .frame(width: 760, height: 520)
        .onAppear { model.engine.loadDetails(id) { files = model.engine.files(id) } }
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

    private func newName(for file: EngineFile) -> String {
        let name = (file.path as NSString).lastPathComponent
        let base = (name as NSString).deletingPathExtension, ending = (name as NSString).pathExtension
        switch part {
        case .both: return replaced(name)
        case .name: return replaced(base) + (ending.isEmpty ? "" : "." + ending)
        case .fileExtension: return ending.isEmpty ? name : base + "." + replaced(ending)
        }
    }

    private func replaced(_ text: String) -> String {
        guard !search.isEmpty else { return text }
        let pattern = usesRegex ? search : NSRegularExpression.escapedPattern(for: search)
        let template = usesRegex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
        guard let regex = try? NSRegularExpression(pattern: pattern, options: matchesCase ? [] : .caseInsensitive) else { return text }
        let whole = NSRange(text.startIndex..., in: text)
        if replacesAll { return regex.stringByReplacingMatches(in: text, range: whole, withTemplate: template) }
        guard let first = regex.firstMatch(in: text, range: whole) else { return text }
        return (text as NSString).replacingCharacters(in: first.range, with: regex.replacementString(for: first, in: text, offset: 0, template: template))
    }
}
