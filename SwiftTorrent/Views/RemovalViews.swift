import SwiftUI

/// Asks before torrents leave the list. The files stay, unless the box is ticked.
struct RemoveSheet: View {
    @Environment(\.dismiss) private var dismiss
    let question: RemovalQuestion
    let remove: (RemovedFiles) -> Void
    @State private var withFiles: Bool

    init(question: RemovalQuestion, remove: @escaping (RemovedFiles) -> Void) {
        self.question = question
        self.remove = remove
        // Never ticked for you when it can't be undone.
        _withFiles = State(initialValue: question.files == .trash && TorrentSettings.trashFilesAtFirst)
    }

    private var isFinal: Bool { withFiles && question.files == .erase }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(question.isMany ? "Remove \(question.items.count) torrents?" : "Remove this torrent?").font(.headline)
            RemovedNames(items: question.items, hasFiles: question.files != nil)
            if question.files != nil {
                Toggle(isOn: $withFiles) {
                    Text(question.label)
                    Text(question.detail)
                }
                .toggleStyle(.checkbox)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                if isFinal {
                    // Not for the Return key: this one can't be undone.
                    Button("Remove and Delete", role: .destructive, action: finish).tint(.red)
                } else {
                    Button("Remove", action: finish).keyboardShortcut(.defaultAction)
                }
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 380)
    }

    private func finish() {
        dismiss()
        remove(withFiles ? question.files ?? .keep : .keep)
    }
}

private struct RemovedNames: View {
    let items: [RemovalQuestion.Item]
    let hasFiles: Bool

    var body: some View {
        GroupBox {
            if items.count > 6 {
                ScrollView { rows }.frame(height: 150)
            } else {
                rows
            }
        }
    }

    private var rows: some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { item in
                if item.id != items.first?.id { Divider() }
                HStack(spacing: 8) {
                    Image(systemName: "doc").foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(item.name).lineLimit(1).truncationMode(.middle).help(item.name)
                    Spacer(minLength: 8)
                    if item.size == 0 {
                        if !hasFiles || items.count > 1 { Text("no files yet").foregroundStyle(.secondary) }
                    } else if items.count > 1 {
                        Text(Format.size(item.size)).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .font(.callout)
                .padding(.vertical, 4)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// Says what was removed and takes it back, for a few seconds at the bottom of the list.
struct RemovalToast: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let removal = model.removal {
                    ToastBar(removal: removal)
                        .id(removal.id)
                        .padding(12)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: model.removal?.id)
            .onChange(of: model.removal?.id, initial: true) { _, id in
                // The same as the button, for ⌘Z.
                undoManager?.removeAllActions(withTarget: model)
                guard id != nil, let removal = model.removal else { return }
                undoManager?.registerUndo(withTarget: model) { model in
                    MainActor.assumeIsolated { model.undoRemoval() }
                }
                undoManager?.setActionName(removal.name == nil ? "Remove Torrents" : "Remove Torrent")
                AccessibilityNotification.Announcement("Removed \(removal.title).\(removal.note)").post()
            }
    }
}

private struct ToastBar: View {
    @Environment(AppModel.self) private var model
    let removal: Removal

    var body: some View {
        HStack(spacing: 8) {
            TimeLeft(end: removal.end)
            HStack(spacing: 0) {
                Text("Removed ").fixedSize()
                Text(removal.title).lineLimit(1).truncationMode(.middle)
                Text(".\(removal.note)").fixedSize()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Removed \(removal.title).\(removal.note)")
            .accessibilityAddTraits(.isStaticText)
            .help(removal.name ?? "")
            Spacer(minLength: 12)
            if let offer = removal.offer, removal.files == .keep {
                Button(offer == .trash ? "Trash Files Too" : "Delete Files Too") { model.removeFilesToo() }
            }
            Button("Undo") { model.undoRemoval() }.buttonStyle(.borderedProminent)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .padding(.leading, 14)
        .padding([.vertical, .trailing], 8)
        .background(.regularMaterial, in: .capsule)
        .background(ListCover())
        .overlay { Capsule().strokeBorder(.separator) }
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
        .frame(maxWidth: 620)
        // It waits while the pointer is on it.
        .onHover { model.holdRemoval($0) }
    }
}

/// A small disc that empties until the removal is final.
private struct TimeLeft: View {
    let end: Date?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: end == nil)) { context in
            let left = end.map { min(max($0.timeIntervalSince(context.date) / Removal.time, 0), 1) } ?? 1
            ZStack {
                Circle().fill(.quaternary)
                Path { path in
                    path.move(to: CGPoint(x: 7, y: 7))
                    path.addArc(center: CGPoint(x: 7, y: 7), radius: 7, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * left), clockwise: false)
                }
                .fill(Color.accentColor)
            }
        }
        .frame(width: 14, height: 14)
        .accessibilityHidden(true)
    }
}

#Preview("Dialog") {
    let model = AppModel()
    RemoveSheet(question: RemovalQuestion(Array(model.torrents.prefix(3)), server: nil)) { _ in }
}

#Preview("Dialog, server") {
    let model = AppModel()
    RemoveSheet(question: RemovalQuestion(Array(model.torrents.prefix(1)), server: "nas")) { _ in }
}

#Preview("Toast") {
    let model = AppModel()
    Color.clear.frame(width: 700, height: 200)
        .modifier(RemovalToast())
        .environment(model)
        .onAppear { model.beginRemoval(Set(model.torrents.prefix(1).map(\.id)), files: .keep, wasAsked: false) }
}
