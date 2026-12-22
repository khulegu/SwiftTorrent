import SwiftUI

/// A folder shown as text, with a button to choose another one.
struct FolderField: View {
    let title: String
    @Binding var path: String
    var placeholder = "None"
    var choosesFile = false

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                Text(path.isEmpty ? placeholder : (path as NSString).abbreviatingWithTildeInPath)
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(path)
                if !path.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { path = "" }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.tertiary)
                }
                Button("Choose…", action: choose)
            }
        }
    }

    private func choose() { if let chosen = Self.chooseFolder(from: path, choosesFile: choosesFile) { path = chosen } }

    static func chooseFolder(from path: String, choosesFile: Bool = false) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = !choosesFile
        panel.canChooseFiles = choosesFile
        panel.canCreateDirectories = true
        if !path.isEmpty { panel.directoryURL = URL(fileURLWithPath: path) }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}
