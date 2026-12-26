import SwiftUI

/// The shape of every dialog: a short title, what it is about, and the buttons at the bottom right.
/// The main button gets the Return key and says what it does; `CancelButton` gets Escape.
struct DialogFrame<Content: View, Extra: View, Buttons: View>: View {
    private let title: Text
    private let note: String
    private let width: CGFloat
    private let content: Content
    private let extra: Extra
    private let buttons: Buttons

    /// - Parameters:
    ///   - extra: at the bottom left, for a count or a button that is rarely needed.
    init(_ title: String, note: String = "", width: CGFloat = 380, @ViewBuilder content: () -> Content,
         @ViewBuilder extra: () -> Extra, @ViewBuilder buttons: () -> Buttons) {
        self.title = Text(title)
        self.note = note
        self.width = width
        self.content = content()
        self.extra = extra()
        self.buttons = buttons()
    }

    /// With a title of which a part is grey.
    init(_ title: Text, note: String = "", width: CGFloat, @ViewBuilder content: () -> Content,
         @ViewBuilder extra: () -> Extra, @ViewBuilder buttons: () -> Buttons) {
        self.title = title
        self.note = note
        self.width = width
        self.content = content()
        self.extra = extra()
        self.buttons = buttons()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                title.font(.headline).lineLimit(2).accessibilityAddTraits(.isHeader)
                if !note.isEmpty { Text(note).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            content
            HStack {
                extra
                Spacer(minLength: 8)
                buttons
            }
            .padding(.top, 4)
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: width)
    }
}

extension DialogFrame where Extra == EmptyView {
    init(_ title: String, note: String = "", width: CGFloat = 380, @ViewBuilder content: () -> Content, @ViewBuilder buttons: () -> Buttons) {
        self.init(title, note: note, width: width, content: content, extra: { EmptyView() }, buttons: buttons)
    }
}

struct CancelButton: View {
    var title = "Cancel"
    let action: () -> Void
    var body: some View { Button(title, role: .cancel, action: action).keyboardShortcut(.cancelAction) }
}

/// The only button of a dialog, so Return and Escape both press it.
struct CloseButton: View {
    var title = "Done"
    let action: () -> Void
    var body: some View {
        Button(title, action: action).keyboardShortcut(.defaultAction)
            .background { Button("", action: action).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }
}

/// Rows in a box, that scroll when there are many.
struct RowsBox<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let limit: Int
    var height: CGFloat = 180
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        GroupBox {
            if items.count > limit {
                ScrollView { rows }.frame(height: height)
            } else {
                rows
            }
        }
    }

    private var rows: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                if item.id != items.first?.id { Divider() }
                row(item).font(.callout).padding(.vertical, 5)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// A name with something small under it.
struct TwoLines: View {
    let name: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).lineLimit(1).truncationMode(.middle).help(name)
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        }
    }
}

struct TorrentLine: View {
    let name: String
    let state: TorrentState
    let progress: Double
    var extra = ""

    var body: some View {
        HStack(spacing: 8) {
            StatusIcon(state: state).accessibilityHidden(true)
            // Rounded down: 99.9% isn't finished.
            TwoLines(name: name, detail: "\(state.displayName), \(Int(progress * 100))%\(extra)")
        }
        .accessibilityElement(children: .combine)
    }
}

/// The torrents a dialog is about.
struct TorrentsBox: View {
    let torrents: [Torrent]

    var body: some View {
        if !torrents.isEmpty {
            RowsBox(items: torrents, limit: 4, height: 150) { TorrentLine(name: $0.name, state: $0.state, progress: $0.progress) }
        }
    }
}

struct DialogWarning<Action: View>: View {
    let text: String
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(QB.lock).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            action
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(QB.lock.opacity(0.15), in: .rect(cornerRadius: 8))
    }
}

/// A folder in the form of a dialog. On a server it can only be typed.
struct FolderRow: View {
    let title: String
    @Binding var path: String
    var placeholder = "None"
    var isTyped = false
    /// Without a folder is a choice too.
    var canClear = false

    var body: some View {
        if isTyped {
            TextField(title, text: $path, prompt: Text(placeholder))
        } else {
            LabeledContent(title) {
                HStack(spacing: 6) {
                    Image(systemName: "folder").foregroundStyle(.tint).accessibilityHidden(true)
                    Text(path.isEmpty ? placeholder : (path as NSString).abbreviatingWithTildeInPath)
                        .foregroundStyle(path.isEmpty ? .secondary : .primary).lineLimit(1).truncationMode(.middle).help(path)
                    if canClear, !path.isEmpty {
                        Button("Clear", systemImage: "xmark.circle.fill") { path = "" }
                            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 4)
                    Button("Choose…") { if let folder = FolderField.chooseFolder(from: path) { path = folder } }.controlSize(.small)
                }
            }
        }
    }
}

extension View {
    /// The soft box of a dialog behind a list.
    func dialogList() -> some View {
        scrollContentBackground(.hidden).background(.quinary, in: .rect(cornerRadius: 8)).clipShape(.rect(cornerRadius: 8))
    }
}

/// "1 file", "3 files".
func counted(_ count: Int, _ word: String) -> String { count == 1 ? "1 \(word)" : "\(count) \(word)s" }
