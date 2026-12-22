import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Identifies a pending add so the dialog is presented with `.sheet(item:)` — this gives the
/// sheet its source up front instead of relying on external state captured at present time.
struct AddRequest: Identifiable {
    let id = UUID()
    var filePath: String?   // non-nil → a .torrent file
    var magnet: String = "" // used when filePath is nil
}

/// qBittorrent-style Add dialog, rendered the macOS way: a grouped `Form` of options and a
/// torrent-info section on the left, the torrent's file list on the right. Honors what
/// libtorrent supports — file priorities, save path, category, tags, and the add flags.
struct AddTorrentSheet: View {
    @Environment(AppModel.self) private var model

    var onAdd: (_ source: String, _ isFile: Bool, _ options: AddOptions) -> Void
    var onCancel: () -> Void

    @State private var text: String
    @State private var torrentFilePath: String?
    @State private var inspection: AddInspection?

    @State private var manualMode = true
    @State private var savePath: String
    @State private var rememberPath = false
    @State private var category: String
    @State private var addingNewCategory = false
    @State private var setDefaultCategory = false

    private let newCategoryTag = "\u{1}__new__"
    @State private var tagsText = ""
    @State private var startTorrent: Bool
    @State private var sequential = false
    @State private var skipHashCheck = false
    @State private var preallocate: Bool
    @State private var contentLayout: TorrentContentLayout
    @State private var fileFilter = ""
    @State private var deselected: Set<AddFile.ID> = []

    init(request: AddRequest,
         onAdd: @escaping (_ source: String, _ isFile: Bool, _ options: AddOptions) -> Void,
         onCancel: @escaping () -> Void) {
        self.onAdd = onAdd
        self.onCancel = onCancel
        self._text = State(initialValue: request.magnet)
        self._torrentFilePath = State(initialValue: request.filePath)
        let last = TorrentSettings.lastSavePath
        self._savePath = State(initialValue: last.isEmpty ? TorrentSettings.downloadPath : last)
        self._category = State(initialValue: TorrentSettings.defaultCategory)
        self._startTorrent = State(initialValue: !TorrentSettings.addStopped)
        self._preallocate = State(initialValue: TorrentSettings.preallocate)
        self._contentLayout = State(initialValue: TorrentContentLayout(rawValue: TorrentSettings.defaultContentLayout) ?? .original)
    }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)

            HStack(spacing: 0) {
                Form {
                    saveSection
                    optionsSection
                    infoSection
                }
                .formStyle(.grouped)
                .frame(width: 400)

                Divider()
                fileList.frame(maxWidth: .infinity)
            }

            Divider()
            footer.padding(20)
        }
        .frame(width: 860, height: 600)
        .onAppear {
            refresh()
            // A saved default category that isn't a known category starts in "new" mode.
            if !category.isEmpty && !model.categoryNames.contains(category) { addingNewCategory = true }
        }
        .onChange(of: torrentFilePath) { refresh() }
        .onChange(of: text) { refresh() }
        .onChange(of: manualMode) { if !manualMode { savePath = TorrentSettings.downloadPath } }
    }

    // MARK: - Header

    @ViewBuilder
    private var header: some View {
        if let file = torrentFilePath {
            HStack {
                Label((file as NSString).lastPathComponent, systemImage: "doc.fill")
                    .font(.title3.weight(.semibold)).lineLimit(1)
                Spacer()
                Button("Change…") { chooseTorrentFile() }
            }
        } else if let name = inspection?.name, !name.isEmpty {
            HStack {
                Text(name).font(.title3.weight(.semibold)).lineLimit(1)
                Spacer()
                Button("Choose File…") { chooseTorrentFile() }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Add Torrent").font(.title3.weight(.semibold))
                HStack {
                    TextField("Magnet link or torrent URL", text: $text)
                        .textFieldStyle(.roundedBorder)
                    Button("Choose File…") { chooseTorrentFile() }
                }
            }
        }
    }

    // MARK: - Form sections

    private var saveSection: some View {
        Section("Save Location") {
            Picker("Torrent management", selection: $manualMode) {
                Text("Automatic").tag(false)
                Text("Manual").tag(true)
            }
            HStack(spacing: 8) {
                Text("Save to").foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                TextField("", text: $savePath)
                    .textFieldStyle(.roundedBorder)
                    .disabled(!manualMode)
                Button { chooseFolder() } label: { Image(systemName: "folder") }
                    .disabled(!manualMode)
            }
            Toggle("Remember last used save path", isOn: $rememberPath)
        }
    }

    private var optionsSection: some View {
        Section("Torrent Options") {
            Picker("Category", selection: categorySelection) {
                Text("None").tag("")
                ForEach(model.categoryNames, id: \.self) { Text($0).tag($0) }
                Divider()
                Text("New Category…").tag(newCategoryTag)
            }
            if addingNewCategory {
                HStack(spacing: 8) {
                    Text("Name").foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                    TextField("", text: $category, prompt: Text("New category"))
                        .textFieldStyle(.roundedBorder)
                }
            }
            Toggle("Set as default category", isOn: $setDefaultCategory)
            HStack(spacing: 8) {
                Text("Tags").foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                TextField("", text: $tagsText, prompt: Text("Comma-separated"))
                    .textFieldStyle(.roundedBorder)
            }
            Picker("Content layout", selection: $contentLayout) {
                ForEach(TorrentContentLayout.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Start torrent", isOn: $startTorrent)
            Toggle("Download in sequential order", isOn: $sequential)
            Toggle("Skip hash check", isOn: $skipHashCheck)
            Toggle("Pre-allocate disk space", isOn: $preallocate)
        }
    }

    private var infoSection: some View {
        Section("Information") {
            LabeledContent("Size", value: inspection?.hasMetadata == true
                ? "\(Format.size(inspection?.totalSize ?? 0))  ·  \(Format.size(freeSpace)) free"
                : metadataText)
            LabeledContent("Date", value: inspection?.creationDate.map(Format.date) ?? "—")
            LabeledContent("Info hash v1", value: value(inspection?.infoHashV1))
            LabeledContent("Info hash v2", value: value(inspection?.infoHashV2))
            LabeledContent("Comment", value: value(inspection?.comment))
        }
    }

    // MARK: - File list

    private var fileList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button("Select All") { deselected.removeAll() }
                Button("Select None") { deselected = Set((inspection?.files ?? []).map(\.id)) }
                Spacer()
                TextField("Filter files…", text: $fileFilter)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
            }
            .padding(12)
            .disabled(inspection?.hasMetadata != true)

            Divider()

            if inspection?.hasMetadata == true {
                List(files) { file in
                    Toggle(isOn: binding(for: file)) {
                        HStack(spacing: 6) {
                            Image(systemName: "doc").foregroundStyle(.secondary)
                            Text(file.name).lineLimit(1)
                            Spacer()
                            Text(Format.size(file.size)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .toggleStyle(.checkbox)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            } else {
                VStack(spacing: 6) {
                    if source != nil { ProgressView().controlSize(.small) }
                    Text(metadataText).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Spacer()
            Button("Cancel", role: .cancel) { onCancel() }.keyboardShortcut(.cancelAction)
            Button("Add") { add() }.keyboardShortcut(.defaultAction).disabled(source == nil)
        }
    }

    // MARK: - Logic

    private var source: (value: String, isFile: Bool)? {
        if let file = torrentFilePath { return (file, true) }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : (trimmed, false)
    }

    /// Maps the category popup to `category`, with a sentinel row that switches to free
    /// text entry for a brand-new category.
    private var categorySelection: Binding<String> {
        Binding(
            get: { addingNewCategory ? newCategoryTag : category },
            set: { value in
                if value == newCategoryTag {
                    addingNewCategory = true
                    category = ""
                } else {
                    addingNewCategory = false
                    category = value
                }
            }
        )
    }

    private var metadataText: String { source == nil ? "—" : "Retrieving metadata…" }

    private var files: [AddFile] {
        let all = inspection?.files ?? []
        guard !fileFilter.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(fileFilter) }
    }

    private var freeSpace: Int64 {
        let path = manualMode ? savePath : TorrentSettings.downloadPath
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return Int64(values?.volumeAvailableCapacityForImportantUsage ?? 0)
    }

    private func value(_ string: String?) -> String {
        let s = string ?? ""
        return s.isEmpty ? "—" : s
    }

    private func binding(for file: AddFile) -> Binding<Bool> {
        Binding(get: { !deselected.contains(file.id) },
                set: { on in if on { deselected.remove(file.id) } else { deselected.insert(file.id) } })
    }

    private func refresh() {
        guard let source else { inspection = nil; return }
        inspection = model.inspect(source.value, isFile: source.isFile)
        deselected.removeAll()
    }

    private func add() {
        guard let source else { return }
        var options = AddOptions(savePath: manualMode ? savePath : TorrentSettings.downloadPath,
                                 startStopped: !startTorrent,
                                 sequential: sequential,
                                 skipHashCheck: skipHashCheck,
                                 preallocate: preallocate)
        options.contentLayout = contentLayout
        options.category = category.trimmingCharacters(in: .whitespaces)
        options.tags = tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if let all = inspection?.files, !all.isEmpty {
            options.filePriorities = all.map { deselected.contains($0.id) ? 0 : 4 }
        }
        if rememberPath { UserDefaults.standard.set(savePath, forKey: "lastSavePath") }
        if setDefaultCategory { UserDefaults.standard.set(options.category, forKey: "defaultCategory") }
        onAdd(source.value, source.isFile, options)
    }

    private func chooseTorrentFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if let type = UTType(filenameExtension: "torrent") { panel.allowedContentTypes = [type] }
        if panel.runModal() == .OK, let url = panel.url { torrentFilePath = url.path }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = URL(fileURLWithPath: savePath)
        if panel.runModal() == .OK, let url = panel.url { savePath = url.path }
    }
}

#Preview {
    AddTorrentSheet(request: AddRequest(magnet: "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567"),
                    onAdd: { _, _, _ in }, onCancel: {})
        .environment(AppModel())
}
