import SwiftUI

/// The execution log, with the addresses the IP filter blocked on a second page.
struct LogView: View {
    @Environment(AppModel.self) private var model
    @State private var showsPeers = false
    @State private var hidden = Set<LogEntry.Level>()
    @State private var selection = Set<LogEntry.ID>()

    private var entries: [LogEntry] {
        showsPeers ? model.logStore.blockedPeers : model.logStore.entries.filter { !hidden.contains($0.level) }
    }

    var body: some View {
        Table(entries.reversed(), selection: $selection) {
            TableColumn("Time") { Text($0.date.formatted(date: .numeric, time: .standard)).foregroundStyle(.secondary).monospacedDigit() }
                .width(min: 130, ideal: 160, max: 200)
            TableColumn(showsPeers ? "Address" : "Message") { entry in
                Label { Text(entry.message).lineLimit(2) } icon: { Image(systemName: entry.level.symbol).foregroundStyle(RowTint(color: entry.level.tint)) }
                    .help(entry.message)
            }
        }
        .contextMenu(forSelectionType: LogEntry.ID.self) { ids in
            Group {
                if !ids.isEmpty { Button("Copy", systemImage: "doc.on.doc") { AppModel.copy(text(ids)) } }
                if !entries.isEmpty { Button("Clear Log", systemImage: "trash", role: .destructive) { model.logStore.clear() } }
            }
            .labelStyle(.titleAndIcon)
        }
        .onCopyCommand { [NSItemProvider(object: text(selection) as NSString)] }
        .overlay { if entries.isEmpty { ContentUnavailableView(showsPeers ? "No Blocked Peers" : "Nothing Logged", systemImage: "text.alignleft") } }
        .toolbar {
            Picker("Show", selection: $showsPeers) {
                Text("General").tag(false)
                Text("Blocked Peers").tag(true)
            }
            .pickerStyle(.segmented)
            Menu("Levels", systemImage: "line.3.horizontal.decrease.circle") {
                ForEach(LogEntry.Level.allCases) { level in
                    Toggle(level.label, isOn: Binding(get: { !hidden.contains(level) }, set: { on in if on { hidden.remove(level) } else { hidden.insert(level) } }))
                }
            }
            .disabled(showsPeers)
            Button("Show Log File", systemImage: "folder") { AppModel.showInFinder(content: model.logStore.file.path, folder: model.logStore.file.deletingLastPathComponent().path) }
        }
        .frame(minWidth: 520, minHeight: 280)
    }

    private func text(_ ids: Set<LogEntry.ID>) -> String {
        entries.filter { ids.contains($0.id) }.map { "\($0.date.formatted(.iso8601)) \($0.message)" }.joined(separator: "\n")
    }
}
