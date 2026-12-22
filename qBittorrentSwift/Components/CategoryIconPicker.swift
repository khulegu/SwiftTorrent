import SwiftUI

/// All icons for a category, in the category's colour.
struct CategoryIconPicker: View {
    @Binding var icon: CategoryIcon
    let color: Color

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 4) {
            ForEach(CategoryIcon.allCases) { choice in
                let isChosen = choice == icon
                Button { icon = choice } label: {
                    Image(systemName: choice.symbol)
                        .font(.system(size: choice == .dot ? 9 : 15))
                        .foregroundStyle(isChosen ? AnyShapeStyle(.white) : AnyShapeStyle(color))
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(isChosen ? AnyShapeStyle(color) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(choice.label)
                .accessibilityLabel(choice.label)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .padding(6)
        .background(.quinary, in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Icon")
    }
}

struct CategoryIconSheet: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    @State private var icon: CategoryIcon

    init(name: String) {
        self.name = name
        _icon = State(initialValue: CategoryIcons.shared[name])
    }

    var body: some View {
        DialogFrame("Icon of \u{201C}\(name)\u{201D}") {
            CategoryIconPicker(icon: $icon, color: CategoryIcon.color(of: name))
        } buttons: {
            CancelButton { dismiss() }
            Button("Save") { CategoryIcons.shared.choose(icon, for: name); dismiss() }.keyboardShortcut(.defaultAction)
        }
    }
}

/// A category in a menu.
struct CategoryLabel: View {
    let name: String
    var body: some View { Label(name, systemImage: CategoryIcons.shared[name].symbol) }
}

#Preview { CategoryIconSheet(name: "Movies") }
