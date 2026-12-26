import SwiftUI

/// A number with its unit, for Settings.
struct NumberField: View {
    let title: String
    @Binding var value: Int
    var range: ClosedRange<Int> = 0...Int(Int32.max)
    var unit = ""

    init(_ title: String, value: Binding<Int>, in range: ClosedRange<Int> = 0...Int(Int32.max), unit: String = "") {
        self.title = title
        _value = value
        self.range = range
        self.unit = unit
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField("", value: Binding(get: { value }, set: { value = min(max($0, range.lowerBound), range.upperBound) }), format: .number.grouping(.never))
                    .labelsHidden().multilineTextAlignment(.trailing).frame(width: 80)
                if !unit.isEmpty { Text(unit).foregroundStyle(.secondary) }
            }
        }
    }
}

/// A password kept in the Keychain. It is saved when typing stops being about it.
struct KeychainField: View {
    @Environment(AppModel.self) private var model
    let title: String
    let item: String
    var onSave: () -> Void = {}
    @State private var text = ""
    @State private var saved = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        SecureField(title, text: $text)
            .focused($isFocused)
            .onAppear { saved = Keychain.password(item) ?? ""; text = saved }
            .onSubmit(save)
            .onChange(of: isFocused) { if !isFocused { save() } }
            .onDisappear(perform: save)
    }

    private func save() {
        guard text != saved else { return }
        Keychain.setPassword(text, for: item)
        saved = text
        onSave()
        model.reloadSettings()
    }
}

/// Sets a password of which only a hash is kept, so it can be replaced but not shown.
struct NewPasswordRow: View {
    let title: String
    @Binding var hash: String
    var canRemove = true
    @State private var isAsking = false
    @State private var first = ""
    @State private var second = ""

    var body: some View {
        LabeledContent(title) {
            HStack {
                Text(hash.isEmpty ? "Not set" : "Set").foregroundStyle(.secondary)
                if canRemove, !hash.isEmpty { Button("Remove") { hash = "" } }
                Button(hash.isEmpty ? "Set…" : "Change…") { first = ""; second = ""; isAsking = true }
            }
        }
        .sheet(isPresented: $isAsking) {
            DialogFrame("Set a password", width: 340) {
                Form {
                    SecureField("New password", text: $first, prompt: Text("6 characters or more"))
                    SecureField("Again", text: $second, prompt: Text(""))
                }
                .formStyle(.columns)
            } extra: {
                if let hint { Text(hint).font(.callout).foregroundStyle(.secondary) }
            } buttons: {
                CancelButton { isAsking = false }
                Button("Save") { hash = PasswordHash.make(first); isAsking = false }.keyboardShortcut(.defaultAction).disabled(first.count < 6 || first != second)
            }
        }
    }

    /// Only once the second one is being typed.
    private var hint: String? {
        if second.isEmpty { return nil }
        return first.count < 6 ? "Too short" : first == second ? nil : "Not the same yet"
    }
}

/// A switch with a list, one thing per line, under it.
struct ListSetting: View {
    let title: String
    var note = ""
    @Binding var isOn: Bool
    @Binding var text: String

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
            if !note.isEmpty { Text(note) }
        }
        if isOn { LinesEditor(text: $text).frame(height: 80) }
    }
}
