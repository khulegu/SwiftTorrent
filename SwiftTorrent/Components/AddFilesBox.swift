import SwiftUI

/// The files of a new torrent in groups, each with one checkbox. A group opens in place, and a group with one
/// file is just that file.
struct AddFilesBox: View {
    let groups: [AddFileGroup]
    @Binding var deselected: Set<AddFile.ID>
    let maxHeight: CGFloat
    @State private var opened: Set<AddFileGroup.ID> = []
    @State private var filters: [AddFileGroup.ID: String] = [:]

    private static let rowHeight: CGFloat = 28

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(groups) { group in
                    if group.id != groups.first?.id { Divider() }
                    if group.items.count == 1 {
                        AddFileRow(item: group.items[0], isOn: isOn(group.items[0].id)).frame(height: Self.rowHeight)
                    } else {
                        AddGroupRow(group: group, chosen: group.items.count { !deselected.contains($0.id) },
                                    isOpen: opened.contains(group.id),
                                    choose: { choose(group.items, $0) },
                                    toggle: { opened.formSymmetricDifference([group.id]) })
                            .frame(height: Self.rowHeight)
                        if opened.contains(group.id) { content(of: group) }
                    }
                }
            }
            .padding(.horizontal, 10)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, maxHeight))
        .padding(.vertical, 3)
        .background(.quinary, in: .rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary) }
    }

    @ViewBuilder
    private func content(of group: AddFileGroup) -> some View {
        let language = group.preferredLanguage
        if hasTools(group) {
            HStack {
                if let language {
                    Button("Only \(language)") {
                        choose(group.items, false)
                        choose(group.items.filter { $0.language == language }, true)
                    }
                    .buttonStyle(.link)
                }
                Spacer()
                if group.isLong {
                    TextField("Filter \(group.title)", text: Binding(get: { filters[group.id] ?? "" }, set: { filters[group.id] = $0 }), prompt: Text("Filter"))
                        .labelsHidden().controlSize(.small).frame(width: 150)
                }
            }
            .font(.callout)
            .padding(.leading, 22)
            .frame(height: Self.rowHeight)
        }
        let items = group.items(matching: filters[group.id] ?? "")
        ForEach(items) { item in
            Divider().padding(.leading, 22)
            AddFileRow(item: item, isOn: isOn(item.id)).padding(.leading, 22).frame(height: Self.rowHeight)
        }
        if items.isEmpty {
            Text("No file has this in its name").font(.callout).foregroundStyle(.secondary).padding(.leading, 22).frame(height: Self.rowHeight)
        }
    }

    private func hasTools(_ group: AddFileGroup) -> Bool { group.isLong || group.preferredLanguage != nil }

    /// Counted without the filter, so the window stays still while you type in it.
    private var height: CGFloat {
        groups.reduce(CGFloat(groups.count - 1)) { sum, group in
            guard group.items.count > 1, opened.contains(group.id) else { return sum + Self.rowHeight }
            return sum + Self.rowHeight * (hasTools(group) ? 2 : 1) + CGFloat(group.items.count) * (Self.rowHeight + 1)
        }
    }

    private func isOn(_ id: AddFile.ID) -> Binding<Bool> {
        Binding(get: { !deselected.contains(id) }, set: { if $0 { deselected.remove(id) } else { deselected.insert(id) } })
    }

    private func choose(_ items: [AddFileGroup.Item], _ on: Bool) {
        if on { deselected.subtract(items.map(\.id)) } else { deselected.formUnion(items.map(\.id)) }
    }
}

private struct AddGroupRow: View {
    let group: AddFileGroup
    let chosen: Int
    let isOpen: Bool
    let choose: (Bool) -> Void
    let toggle: () -> Void

    var body: some View {
        let all = group.items.count
        HStack(spacing: 6) {
            // Two sources that differ make the checkbox show a line.
            Toggle(group.title, sources: [Binding(get: { chosen == all }, set: choose), Binding(get: { chosen > 0 }, set: choose)], isOn: \.self)
                .toggleStyle(.checkbox).labelsHidden()
            Button(action: toggle) {
                HStack(spacing: 6) {
                    FileIcon(name: "", kind: group.icon)
                    Text(group.title).fontWeight(.medium)
                    Text(chosen > 0 && chosen < all ? "\(chosen) of \(counted(all, group.word))" : counted(all, group.word)).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(Format.size(group.size)).foregroundStyle(.secondary).monospacedDigit()
                    Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .opacity(chosen == 0 ? 0.5 : 1)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "Open" : "Closed")
        }
        .font(.callout)
    }
}

private struct AddFileRow: View {
    let item: AddFileGroup.Item
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 6) {
                FileIcon(name: item.file.name)
                if let language = item.language { Text(language).layoutPriority(1) }
                Text(item.file.name).foregroundStyle(item.language == nil ? .primary : .secondary).truncationMode(.middle)
                if let folder = item.folder, !folder.isEmpty { Text(folder).foregroundStyle(.secondary).truncationMode(.middle) }
                Spacer(minLength: 8)
                Text(Format.size(item.file.size)).foregroundStyle(.secondary).monospacedDigit().layoutPriority(1)
            }
            .lineLimit(1)
            .opacity(isOn ? 1 : 0.5)
            .contentShape(.rect)
        }
        .toggleStyle(.checkbox)
        .font(.callout)
        .help(item.file.path)
    }
}
