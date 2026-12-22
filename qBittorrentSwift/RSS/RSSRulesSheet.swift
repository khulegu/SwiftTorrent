import SwiftUI
import UniformTypeIdentifiers

/// qBittorrent's "RSS Downloader": the rules on the left, the chosen one in the middle, and
/// what it matches right now on the right.
struct RSSRulesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let store: RSSStore

    @State private var rules: [RSSRule] = []
    @State private var selection: Int?
    @State private var problem: String?
    @AppStorage("rssAutoDownload") private var downloadsAutomatically = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Download Rules").font(.title3.weight(.semibold))
                Spacer()
                Toggle("Download automatically", isOn: $downloadsAutomatically).toggleStyle(.switch)
            }
            .padding(16)
            Divider()
            HSplitView {
                ruleList.frame(minWidth: 180, idealWidth: 200, maxWidth: 280)
                if let selection, rules.indices.contains(selection) {
                    RuleEditor(rule: $rules[selection], store: store, categories: model.categoryNames)
                        .frame(minWidth: 380)
                    matches(rules[selection]).frame(minWidth: 220, idealWidth: 260)
                } else {
                    ContentUnavailableView("No Rule Selected", systemImage: "wand.and.stars",
                                           description: Text("A rule downloads new articles whose titles match it."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            HStack {
                Button("Import…", action: importRules)
                Button("Export…", action: exportRules).disabled(rules.isEmpty)
                if let problem { Text(problem).foregroundStyle(.secondary).font(.callout) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 960, height: 620)
        .onAppear { rules = store.rules; selection = rules.isEmpty ? nil : 0 }
    }

    private var ruleList: some View {
        List(selection: $selection) {
            ForEach(rules.indices, id: \.self) { index in
                Toggle(rules[index].name, isOn: $rules[index].isEnabled).toggleStyle(.checkbox).tag(index)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 4) {
                Button("Add Rule", systemImage: "plus") { add(RSSRule(name: "New Rule")) }
                Button("Remove Rule", systemImage: "minus") { remove() }.disabled(selection == nil)
                Button("Duplicate Rule", systemImage: "plus.square.on.square") { if let selection { add(rules[selection]) } }.disabled(selection == nil)
                Spacer()
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless).padding(8).background(.bar)
        }
    }

    private func matches(_ rule: RSSRule) -> some View {
        let found = store.matches(rule)
        return VStack(alignment: .leading, spacing: 0) {
            Text(found.isEmpty ? "Matching Articles" : "Matching Articles (\(found.count))").font(.headline).padding(10)
            List(found, id: \.article.id) { match in
                VStack(alignment: .leading) {
                    Text(match.article.title).lineLimit(2)
                    Text(match.feed).font(.caption).foregroundStyle(.secondary)
                }
            }
            .overlay { if found.isEmpty { Text(rule.feeds.isEmpty ? "Choose a feed for this rule." : "None right now").foregroundStyle(.secondary) } }
        }
    }

    private func add(_ rule: RSSRule) {
        var rule = rule
        let base = rule.name
        var number = 2
        while rules.contains(where: { $0.name == rule.name }) { rule.name = "\(base) \(number)"; number += 1 }
        rule.matchedEpisodes = []
        rule.lastMatch = nil
        rules.append(rule)
        selection = rules.count - 1
    }

    private func remove() {
        guard let index = selection else { return }
        selection = nil
        rules.remove(at: index)
        if !rules.isEmpty { selection = min(index, rules.count - 1) }
    }

    private func save() {
        // The name is the key in the file, so two rules can't share one.
        guard Set(rules.map(\.name)).count == rules.count, !rules.contains(where: { $0.name.isEmpty }) else {
            problem = "Every rule needs its own name."
            return
        }
        store.setRules(rules)
        dismiss()
    }

    private func importRules() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            problem = "That file has no rules in it."
            return
        }
        let new = json.compactMap { name, value in (value as? [String: Any]).map { RSSRule(name: name, json: $0) } }
        rules += new.filter { rule in !rules.contains { $0.name == rule.name } }.sorted { $0.name < $1.name }
    }

    private func exportRules() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "rss_rules.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let json = Dictionary(rules.map { ($0.name, $0.json) }) { first, _ in first }
        try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]).write(to: url)
    }
}

private struct RuleEditor: View {
    @Binding var rule: RSSRule
    let store: RSSStore
    let categories: [String]

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $rule.name)
                Toggle("Use regular expressions", isOn: $rule.usesRegex)
                TextField("Must contain", text: $rule.mustContain, prompt: Text(rule.usesRegex ? "show.*1080p" : "show 1080p | show 720p"))
                TextField("Must not contain", text: $rule.mustNotContain)
                TextField("Episodes", text: $rule.episodeFilter, prompt: Text("1x2;8-15;30-;"))
                Toggle(isOn: $rule.isSmart) {
                    Text("Take each episode only once")
                    Text("Looks for S01E02, 1x02 or a date in the title.")
                }
                Stepper("Ignore matches for \(rule.ignoreDays) days", value: $rule.ignoreDays, in: 0...365)
                Stepper("Priority: \(rule.priority)", value: $rule.priority, in: 0...999)
            } footer: {
                if !rule.usesRegex { Text("Words must all be there, | separates alternatives, * and ? stand for any letters.") }
            }
            Section("Feeds") {
                if store.feeds.isEmpty { Text("No feeds yet").foregroundStyle(.secondary) }
                ForEach(store.feeds) { feed in
                    Toggle(feed.name, isOn: Binding(
                        get: { rule.feeds.contains(feed.url) },
                        set: { on in if on { rule.feeds.append(feed.url) } else { rule.feeds.removeAll { $0 == feed.url } } }))
                    .toggleStyle(.checkbox)
                }
            }
            Section("Add With") {
                Picker("Category", selection: $rule.category) {
                    Text("None").tag("")
                    ForEach(categories.contains(rule.category) || rule.category.isEmpty ? categories : categories + [rule.category], id: \.self) { Text($0).tag($0) }
                }
                TextField("Tags", text: Binding(
                    get: { rule.tags.joined(separator: ", ") },
                    set: { rule.tags = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }),
                          prompt: Text("Comma-separated"))
                FolderField(title: "Save to", path: $rule.savePath, placeholder: "As in Settings")
                Picker("Start", selection: $rule.addStopped) {
                    Text("As in Settings").tag(Bool?.none)
                    Text("Always").tag(Bool?.some(false))
                    Text("Never").tag(Bool?.some(true))
                }
                Picker("Content layout", selection: $rule.layout) {
                    Text("As in Settings").tag(TorrentContentLayout?.none)
                    ForEach(TorrentContentLayout.allCases) { Text($0.label).tag(TorrentContentLayout?.some($0)) }
                }
            }
            if let last = rule.lastMatch { Text("Last match: \(Format.date(last))").foregroundStyle(.secondary) }
        }
        .formStyle(.grouped)
    }
}
