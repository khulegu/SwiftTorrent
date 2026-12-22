import SwiftUI
import UniformTypeIdentifiers

/// Makes a torrent file out of a file or folder.
struct CreatorView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("creatorFormat") private var format = 1
    @AppStorage("creatorPieceSize") private var pieceSize = 0
    @AppStorage("creatorPrivate") private var isPrivate = false
    @AppStorage("creatorSeed") private var startsSeeding = true
    @AppStorage("creatorTrackers") private var trackers = ""
    @AppStorage("creatorWebSeeds") private var webSeeds = ""
    @AppStorage("creatorComment") private var comment = ""
    @AppStorage("creatorSource") private var source = ""

    @State private var path = ""
    @State private var progress: Double?
    @State private var job: Job?
    @State private var pieces = 0
    @State private var message: String?
    @State private var isDropTarget = false

    /// Lets the hashing thread be told to stop.
    private final class Job: @unchecked Sendable {
        private let lock = NSLock()
        private var stopped = false
        var isStopped: Bool { lock.withLock { stopped } }
        func stop() { lock.withLock { stopped = true } }
    }

    private static let pieceSizes = [0] + (14...28).map { 1 << $0 }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    LabeledContent("Share") {
                        HStack {
                            Text(path.isEmpty ? "Drop a file or folder here" : (path as NSString).abbreviatingWithTildeInPath)
                                .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            Button("Choose…", action: choose)
                        }
                    }
                    Picker("Format", selection: $format) {
                        Text("v1").tag(0)
                        Text("Hybrid (v1 and v2)").tag(1)
                        Text("v2").tag(2)
                    }
                    Picker("Piece size", selection: $pieceSize) {
                        ForEach(Self.pieceSizes, id: \.self) { Text($0 == 0 ? "Automatic" : Format.size(Int64($0))).tag($0) }
                    }
                    if pieces > 0 { LabeledContent("Pieces", value: pieces.formatted()) }
                }
                Section {
                    Toggle(isOn: $isPrivate) {
                        Text("Private torrent")
                        Text("Peers are found through its trackers only.")
                    }
                    Toggle("Start seeding when it is done", isOn: $startsSeeding)
                }
                Section("Trackers") {
                    LinesEditor(text: $trackers).frame(height: 70)
                    Text("One per line, with an empty line between tiers.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Web Seeds") { LinesEditor(text: $webSeeds).frame(height: 44) }
                Section {
                    TextField("Comment", text: $comment)
                    TextField("Source", text: $source)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack(spacing: 12) {
                if let progress {
                    ProgressView(value: progress)
                    Text(Format.percent(progress)).monospacedDigit().foregroundStyle(.secondary)
                    Button("Stop") { job?.stop() }
                } else {
                    Text(message ?? "").foregroundStyle(.secondary).lineLimit(2)
                    Spacer()
                    Button("Create Torrent…", action: create).keyboardShortcut(.defaultAction).disabled(path.isEmpty)
                }
            }
            .padding(16)
        }
        .frame(width: 520, height: 640)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: \.isFileURL) else { return false }
            path = url.path
            return true
        } isTargeted: { isDropTarget = $0 }
        .overlay { if isDropTarget { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: 3).padding(2).allowsHitTesting(false) } }
        .task(id: "\(path) \(pieceSize) \(format)") {
            let (path, size, format) = (path, pieceSize, format)
            pieces = path.isEmpty ? 0 : await Task.detached { LTTorrentCreator.pieceCount(for: path, pieceSize: Int32(size), format: Int32(format)) }.value
        }
        .onDisappear { job?.stop() }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        if panel.runModal() == .OK, let url = panel.url { path = url.path }
    }

    private func create() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (path as NSString).lastPathComponent + ".torrent"
        panel.allowedContentTypes = [.torrent]
        guard panel.runModal() == .OK, let target = panel.url else { return }

        let options = LTCreateOptions()
        options.sourcePath = path
        options.format = Int32(format)
        options.pieceSize = Int32(pieceSize)
        options.isPrivate = isPrivate
        options.trackerTiers = AppModel.tiers(in: trackers)
        options.webSeeds = webSeeds.split(whereSeparator: \.isWhitespace).map(String.init)
        options.comment = comment
        options.source = source
        let folder = (path as NSString).deletingLastPathComponent
        let job = Job()
        self.job = job
        progress = 0
        message = nil
        Task {
            let result: Result<Data, Error> = await Task.detached(priority: .userInitiated) {
                var shown = 0.0
                return Result {
                    try LTTorrentCreator.create(with: options) { value in
                        // Small pieces come by the thousand; the bar needs far fewer updates.
                        if value - shown > 0.005 || value >= 1 {
                            shown = value
                            Task { @MainActor in if progress != nil { progress = value } }
                        }
                        return !job.isStopped
                    }
                }
            }.value
            progress = nil
            do {
                try result.get().write(to: target)
                message = "Saved as \u{201C}\(target.lastPathComponent)\u{201D}."
                if startsSeeding {
                    // The files are where they are and were just read, so there is nothing to check.
                    model.add(target.path, isFile: true, options: AddOptions(savePath: folder, skipHashCheck: true, incompletePath: ""))
                }
            } catch {
                message = (error as NSError).code == NSUserCancelledError ? "Stopped." : "The torrent couldn\u{2019}t be made. \(error.localizedDescription)"
            }
        }
    }
}
