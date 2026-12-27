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

/// The choices behind "More options".
private struct RareOptions: Equatable {
    var name = ""
    var contentLayout: TorrentContentLayout
    var stopCondition: StopCondition
    var usesIncompletePath: Bool
    var incompletePath: String
    var topOfQueue: Bool
    var sequential = false
    var firstLastPiece = false
    var skipHashCheck = false
    var preallocate: Bool

    func changes(from other: RareOptions) -> Int {
        [name != other.name, contentLayout != other.contentLayout, stopCondition != other.stopCondition,
         usesIncompletePath != other.usesIncompletePath || usesIncompletePath && incompletePath != other.incompletePath,
         topOfQueue != other.topOfQueue, sequential != other.sequential, firstLastPiece != other.firstLastPiece,
         skipHashCheck != other.skipHashCheck, preallocate != other.preallocate].count { $0 }
    }
}

/// The Add dialog: one narrow column with what you get, where it goes, and Add. The files are in groups, and the
/// choices that are rarely needed are behind "More options"; both open in place.
struct AddTorrentSheet: View {
    @Environment(AppModel.self) private var model

    /// The server it is for, nil for this Mac. Then the folders are the server's, so they are
    /// typed, and the choices start as the server has them.
    var remote: RemoteEngine?
    var onAdd: (_ source: String, _ isFile: Bool, _ options: AddOptions) -> Void
    var onCancel: () -> Void

    @State private var text: String
    @State private var torrentFilePath: String?
    @State private var inspection: AddInspection?
    @State private var groups: [AddFileGroup] = []
    /// The torrent file made from a magnet link's metadata, once that has arrived.
    @State private var fetchedFile: String?

    @State private var savePath: String
    /// The category decides the folder.
    @State private var usesCategoryFolder: Bool
    /// The folder on a server is being typed.
    @State private var typesFolder = false
    @State private var recentFolders: [String] = []
    @State private var freeSpace: Int64 = 0
    @State private var category: String
    @State private var addingNewCategory = false
    @State private var remembers = false
    @State private var tagsText = ""
    @State private var startTorrent: Bool
    @State private var rare: RareOptions
    /// As they were, to count what was changed.
    @State private var rareAtFirst: RareOptions
    @State private var showsMore = false
    @State private var deselected: Set<AddFile.ID> = []
    @State private var showsInfo = false
    @State private var contentHeight: CGFloat = 0
    @FocusState private var focus: Field?

    private enum Field { case link, tags }

    // In the menus next to real names, so they start with something no name has.
    private let newCategoryTag = "\u{1}new"
    private let categoryFolderTag = "\u{1}category"
    private let otherFolderTag = "\u{1}other"

    init(request: AddRequest,
         remote: RemoteEngine? = nil,
         onAdd: @escaping (_ source: String, _ isFile: Bool, _ options: AddOptions) -> Void,
         onCancel: @escaping () -> Void) {
        self.remote = remote
        self.onAdd = onAdd
        self.onCancel = onCancel
        let defaults = remote?.addDefaults ?? .defaults
        self._text = State(initialValue: request.magnet)
        self._torrentFilePath = State(initialValue: request.filePath)
        let last = TorrentSettings.lastSavePath
        self._savePath = State(initialValue: remote?.defaultSavePath ?? (last.isEmpty ? TorrentSettings.downloadPath : last))
        self._usesCategoryFolder = State(initialValue: defaults.isAutoManaged)
        self._category = State(initialValue: defaults.category)
        self._startTorrent = State(initialValue: !defaults.startStopped)
        let rare = RareOptions(contentLayout: defaults.contentLayout,
                               stopCondition: defaults.stopCondition,
                               usesIncompletePath: remote == nil ? TorrentSettings.incompletePath != nil : defaults.incompletePath != nil,
                               incompletePath: remote == nil ? TorrentSettings.text("incompletePath") : defaults.incompletePath ?? "",
                               topOfQueue: defaults.topOfQueue,
                               preallocate: defaults.preallocate)
        self._rare = State(initialValue: rare)
        self._rareAtFirst = State(initialValue: rare)
    }

    var body: some View {
        DialogFrame(title, note: remote.map { "For \($0.server.displayName)" } ?? "", width: 470) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if isUnknown {
                        HStack {
                            TextField("Link", text: $text, prompt: Text("Magnet link or address of a torrent file")).labelsHidden().focused($focus, equals: .link)
                            Button("Choose File…") { chooseTorrentFile() }
                        }
                    }
                    fileList
                    options
                    moreButton
                    if showsMore { moreOptions }
                }
                // Room for the ring around a field that has the focus.
                .padding(.horizontal, 4)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: contentHeight > heightLimit ? heightLimit : nil)
            .fixedSize(horizontal: false, vertical: contentHeight <= heightLimit)
            .padding(.horizontal, -4)
        } extra: {
            Button("Information", systemImage: "info.circle") { showsInfo = true }
                .labelStyle(.iconOnly).buttonStyle(.borderless).help("Info hashes and comment")
                .popover(isPresented: $showsInfo, arrowEdge: .top) { info }
            Text(summary).foregroundStyle(hasRoom ? Color.secondary : QB.error).monospacedDigit().lineLimit(2)
        } buttons: {
            CancelButton { stopFetching(); onCancel() }
            Button("Add") { add() }.keyboardShortcut(.defaultAction).disabled(source == nil)
        }
        .onAppear {
            refresh()
            findRecentFolders()
            // A saved default category that isn't a known category starts in "new" mode.
            if !category.isEmpty && !model.categoryNames.contains(category) { addingNewCategory = true }
            // The Mac would put the cursor in the tags.
            let field: Field? = isUnknown ? .link : nil
            DispatchQueue.main.async { focus = field }
        }
        .onChange(of: torrentFilePath) { refresh() }
        .onChange(of: text) { refresh() }
        .onChange(of: realFolder, initial: true) { freeSpace = Self.freeSpace(at: realFolder) }
        .task(id: inspection?.infoHash) { await fetchMetadata() }
    }

    /// What is between the title and the buttons may be this high, so that they stay on the screen.
    private var heightLimit: CGFloat { max(300, (NSScreen.main?.visibleFrame.height ?? 800) - 200) }

    // MARK: - Title and count

    /// A link that isn't one yet, so it can still be changed.
    private var isUnknown: Bool { torrentFilePath == nil && inspection == nil }

    private var title: Text {
        let name = inspection?.name ?? ""
        guard !name.isEmpty else { return Text(torrentFilePath.map { ($0 as NSString).lastPathComponent } ?? "Add torrent") }
        let start = NameParts.title(of: name)
        return Text(start) + Text(name.dropFirst(start.count)).fontWeight(.regular).foregroundStyle(.secondary)
    }

    private var allFiles: [AddFile] { (inspection?.files ?? []).filter { !$0.isPadding } }
    private var chosenSize: Int64 { allFiles.reduce(0) { deselected.contains($1.id) ? $0 : $0 + $1.size } }
    private var room: Int64 { remote == nil ? freeSpace : remote?.freeSpace ?? 0 }
    private var hasRoom: Bool { room == 0 || chosenSize <= room }

    private var summary: String {
        var parts: [String] = []
        if inspection?.hasMetadata == true {
            let chosen = allFiles.count { !deselected.contains($0.id) }
            if chosen < allFiles.count { parts.append("\(chosen) of \(counted(allFiles.count, "file"))") }
            parts.append(chosenSize > 0 ? Format.size(chosenSize) : "nothing")
        }
        if room > 0 { parts.append("\(Format.size(room)) free") }
        return parts.joined(separator: ", ")
    }

    private var info: some View {
        Form {
            LabeledContent("Info hash v1", value: value(inspection?.infoHashV1))
            LabeledContent("Info hash v2", value: value(inspection?.infoHashV2))
            if let date = inspection?.creationDate { LabeledContent("Made on", value: date.formatted(date: .long, time: .omitted)) }
            LabeledContent("Comment", value: value(inspection?.comment))
            if fetchedFile != nil { Button("Save Torrent File…", action: saveTorrentFile) }
        }
        .formStyle(.columns).textSelection(.enabled).padding().frame(maxWidth: 460)
    }

    // MARK: - Options

    private var typedTags: [String] { tagsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }

    /// The same width in both forms, so that they stand under each other.
    private func label(_ text: String) -> some View { Text(text).frame(width: 90, alignment: .trailing) }

    private var options: some View {
        Form {
            LabeledContent {
                VStack(alignment: .leading, spacing: 4) {
                    Picker("Save to", selection: folderSelection) {
                        ForEach(folders, id: \.self) { Label(folderName($0), systemImage: "folder").tag($0) }
                        Divider()
                        Text("The category\u{2019}s folder").tag(categoryFolderTag)
                        Divider()
                        Text(remote == nil ? "Choose…" : "Other Folder…").tag(otherFolderTag)
                    }
                    .labelsHidden().fillsWidth()
                    if typesFolder {
                        TextField("Folder", text: $savePath, prompt: Text("Folder on the server")).labelsHidden()
                    } else if !realFolder.isEmpty {
                        Text(shown(realFolder)).font(.callout).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                            .textSelection(.enabled).help(realFolder).accessibilityLabel("Saved in \(realFolder)")
                    }
                }
            } label: { label("Save to") }
            Picker(selection: categorySelection) {
                Text("None").tag("")
                ForEach(model.categoryNames, id: \.self) { CategoryLabel(name: $0).tag($0) }
                Divider()
                Text("New Category…").tag(newCategoryTag)
            } label: { label("Category") }
                .fillsWidth().accessibilityLabel("Category")
            if addingNewCategory { TextField(text: $category, prompt: Text("For example Movies")) { label("New category") } }
            LabeledContent {
                HStack(spacing: 6) {
                    TextField("Tags", text: $tagsText, prompt: Text("Separate with commas")).labelsHidden().focused($focus, equals: .tags)
                    if !model.tagNames.isEmpty {
                        Menu("Choose Tags", systemImage: "tag") {
                            ForEach(model.tagNames, id: \.self) { tag in
                                Toggle(tag, isOn: Binding(get: { typedTags.contains(tag) }, set: { isOn in
                                    tagsText = (isOn ? typedTags + [tag] : typedTags.filter { $0 != tag }).joined(separator: ", ")
                                }))
                            }
                        }
                        .labelStyle(.iconOnly).fixedSize()
                    }
                }
            } label: { label("Tags") }
            if remote == nil { Toggle("Remember folder and category", isOn: $remembers) }
            Toggle("Start right away", isOn: $startTorrent)
        }
        .formStyle(.columns)
    }

    private var moreButton: some View {
        let changes = rare.changes(from: rareAtFirst)
        return Button { showsMore.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.secondary).rotationEffect(.degrees(showsMore ? 90 : 0))
                Text("More options").fontWeight(.medium)
                if changes > 0 { Text("\(changes) changed").foregroundStyle(.secondary) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(showsMore ? "Open" : "Closed")
    }

    private var moreOptions: some View {
        Form {
            TextField(text: $rare.name, prompt: Text("As in the torrent")) { label("Name") }
            Picker(selection: $rare.contentLayout) {
                ForEach(TorrentContentLayout.allCases) { Text($0.label).tag($0) }
            } label: { label("Folder layout") }
                .fillsWidth().accessibilityLabel("Folder layout")
            Picker(selection: $rare.stopCondition) {
                ForEach(StopCondition.allCases) { Text($0 == .none ? "Never" : $0.label).tag($0) }
            } label: { label("Stop when") }
                .fillsWidth().accessibilityLabel("Stop when")
                .disabled(!startTorrent)
            Toggle("Keep incomplete files in another folder", isOn: $rare.usesIncompletePath)
            if rare.usesIncompletePath { FolderRow(title: "Incomplete", path: $rare.incompletePath, isTyped: remote != nil) }
            Toggle("Add to the top of the queue", isOn: $rare.topOfQueue)
            Toggle("Download in order", isOn: $rare.sequential)
            Toggle("First and last pieces first", isOn: $rare.firstLastPiece)
            Toggle("Skip the hash check", isOn: $rare.skipHashCheck)
            if remote == nil { Toggle("Pre-allocate disk space", isOn: $rare.preallocate) }
        }
        .formStyle(.columns)
    }

    // MARK: - File list

    @ViewBuilder
    private var fileList: some View {
        if inspection?.hasMetadata == true {
            AddFilesBox(groups: groups, deselected: $deselected, maxHeight: showsMore ? 190 : 250).id(inspection?.infoHash)
        } else if source != nil {
            VStack(spacing: 5) {
                if canFetchMetadata { ProgressView().controlSize(.small) }
                Text(canFetchMetadata ? "Looking for the file list…" : "The file list isn\u{2019}t known yet").fontWeight(.semibold)
                Text("It comes from a peer. You can add the link without waiting.").font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
            .background(.quinary, in: .rect(cornerRadius: 8))
        }
    }

    // MARK: - The folder

    private var defaultPath: String { remote?.defaultSavePath ?? TorrentSettings.downloadPath }

    /// The default folder, the last ones, and the one that is chosen.
    private var folders: [String] {
        var folders = [defaultPath]
        for folder in recentFolders + (typesFolder ? [] : [savePath]) where !folders.contains(folder) { folders.append(folder) }
        return folders
    }

    /// Where the torrents that were added last are.
    private func findRecentFolders() {
        var found: [String] = []
        for torrent in model.torrents.sorted(by: { $0.addedOn > $1.addedOn }) {
            let folder = Self.withoutSlash(torrent.finalPath)
            if !folder.isEmpty, folder != Self.withoutSlash(defaultPath), !found.contains(folder) { found.append(folder) }
            if found.count == 5 { break }
        }
        recentFolders = found
    }

    private static func withoutSlash(_ path: String) -> String { path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path }

    /// The folder's own name, with the one around it when two have the same.
    private func folderName(_ path: String) -> String {
        guard !path.isEmpty else { return "The server\u{2019}s own folder" }
        func parts(_ path: String) -> [Substring] { path.split { $0 == "/" || remote != nil && $0 == "\\" } }
        let own = parts(path)
        guard let name = own.last else { return path }
        let isDouble = folders.count { parts($0).last == name } > 1
        return isDouble && own.count > 1 ? "\(name) (in \(own[own.count - 2]))" : String(name)
    }

    private func shown(_ path: String) -> String { remote == nil ? (path as NSString).abbreviatingWithTildeInPath : path }

    /// Where it really goes. The engine uses the category's folder also when the default one was left alone.
    private var realFolder: String {
        let category = category.trimmingCharacters(in: .whitespaces)
        if remote == nil {
            return usesCategoryFolder || !category.isEmpty && savePath == defaultPath ? model.engine.folder(forCategory: category) : savePath
        }
        guard usesCategoryFolder else { return savePath }
        guard !category.isEmpty, !defaultPath.isEmpty else { return defaultPath }
        let own = model.categoryPath(category) ?? ""
        let isWhole = own.hasPrefix("/") || own.hasPrefix("\\") || own.dropFirst().hasPrefix(":")
        return isWhole ? own : Self.withoutSlash(defaultPath) + "/" + (own.isEmpty ? category : own)
    }

    private var folderSelection: Binding<String> {
        Binding(
            get: { usesCategoryFolder ? categoryFolderTag : typesFolder ? otherFolderTag : savePath },
            set: { value in
                switch value {
                case otherFolderTag where remote == nil:
                    // After the menu has closed.
                    DispatchQueue.main.async {
                        guard let folder = FolderField.chooseFolder(from: usesCategoryFolder ? defaultPath : savePath) else { return }
                        usesCategoryFolder = false
                        savePath = folder
                    }
                case categoryFolderTag, otherFolderTag:
                    usesCategoryFolder = value == categoryFolderTag
                    typesFolder = !usesCategoryFolder
                default:
                    usesCategoryFolder = false
                    typesFolder = false
                    savePath = value
                }
            }
        )
    }

    /// Of the disk with this folder, or with the nearest one around it that is there already.
    private static func freeSpace(at path: String) -> Int64 {
        var url = URL(fileURLWithPath: path)
        while url.path != "/", !FileManager.default.fileExists(atPath: url.path) { url.deleteLastPathComponent() }
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return Int64(values?.volumeAvailableCapacityForImportantUsage ?? 0)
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

    /// A server can look for the files of a magnet link from version 5.1.4 on.
    private var canFetchMetadata: Bool { remote?.fetchesMetadata ?? true }

    private func value(_ string: String?) -> String {
        let s = string ?? ""
        return s.isEmpty ? "—" : s
    }

    private func refresh() {
        stopFetching()
        fetchedFile = nil
        show(source.flatMap { model.inspect($0.value, isFile: $0.isFile) })
    }

    private func show(_ found: AddInspection?) {
        inspection = found
        let files = (found?.files ?? []).filter { !$0.isPadding }
        groups = AddFileGroup.groups(of: files)
        guard remote == nil else { deselected = []; return }   // the server has its own list of files to leave out
        let excluded = FileNamePatterns(TorrentSettings.excludedFileNames)
        deselected = Set(files.filter { excluded.matches($0.path) }.map(\.id))
    }

    /// Asks the network for a magnet link's file list while the dialog is open.
    private func fetchMetadata() async {
        guard let source, !source.isFile, source.value.lowercased().hasPrefix("magnet:"),
              let inspection, !inspection.hasMetadata, inspection.existingID == nil else { return }
        model.engine.startMetadataFetch(source.value)
        while !Task.isCancelled {
            if let file = model.engine.metadataFile(for: inspection.infoHash), let found = model.inspect(file, isFile: true) {
                fetchedFile = file
                show(found)
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private func stopFetching() { if let hash = inspection?.infoHash, fetchedFile == nil { model.engine.cancelMetadataFetch(hash) } }

    private func saveTorrentFile() {
        guard let fetchedFile else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (inspection?.name ?? "download") + ".torrent"
        panel.allowedContentTypes = [.torrent]
        if panel.runModal() == .OK, let url = panel.url { try? Data(contentsOf: URL(fileURLWithPath: fetchedFile)).write(to: url) }
    }

    private func add() {
        guard let source else { return }
        stopFetching()
        var options = AddOptions(savePath: usesCategoryFolder ? nil : savePath,
                                 startStopped: !startTorrent,
                                 sequential: rare.sequential,
                                 skipHashCheck: rare.skipHashCheck,
                                 preallocate: rare.preallocate)
        options.contentLayout = rare.contentLayout
        options.firstLastPiece = rare.firstLastPiece
        options.topOfQueue = rare.topOfQueue
        options.isAutoManaged = usesCategoryFolder
        options.incompletePath = rare.usesIncompletePath ? rare.incompletePath : ""
        options.stopCondition = startTorrent ? rare.stopCondition : .none
        options.name = rare.name.trimmingCharacters(in: .whitespaces)
        options.category = category.trimmingCharacters(in: .whitespaces)
        options.tags = typedTags
        if let all = inspection?.files, !all.isEmpty {
            options.filePriorities = all.map { deselected.contains($0.id) ? 0 : 4 }
        }
        if remembers { remember(category: options.category) }
        if let fetchedFile { onAdd(fetchedFile, true, options) } else { onAdd(source.value, source.isFile, options) }
    }

    private func remember(category: String) {
        let defaults = UserDefaults.standard
        defaults.set(category, forKey: "defaultCategory")
        defaults.set(usesCategoryFolder, forKey: "autoManaged")
        // The default folder isn't written down, so that it follows Settings.
        if !usesCategoryFolder { defaults.set(savePath == defaultPath ? "" : savePath, forKey: "lastSavePath") }
    }

    private func chooseTorrentFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.torrent]
        if panel.runModal() == .OK, let url = panel.url { torrentFilePath = url.path }
    }
}

private extension View {
    /// A menu as wide as the fields. Before macOS 26 it is as wide as its text.
    @ViewBuilder
    func fillsWidth() -> some View {
        if #available(macOS 26, *) { buttonSizing(.flexible) } else { self }
    }
}

#Preview("Magnet link") {
    AddTorrentSheet(request: AddRequest(magnet: "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567"),
                    onAdd: { _, _, _ in }, onCancel: {})
        .environment(AppModel())
}

#Preview("Torrent file") {
    AddTorrentSheet(request: AddRequest(filePath: "/Sample.torrent"), onAdd: { _, _, _ in }, onCancel: {})
        .environment(AppModel())
}
