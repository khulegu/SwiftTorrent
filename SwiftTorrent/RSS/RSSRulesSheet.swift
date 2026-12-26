import SwiftUI
import UniformTypeIdentifiers

/// qBittorrent's "RSS Downloader": the rules on the left, the chosen one on the right, and under it
/// what it finds right now.
struct RSSRulesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let store: RSSStore

    @State private var rules: [RSSRule] = []
    @State private var selection: Int?
    @State private var problem: String?
    @AppStorage("rssAutoDownload") private var downloadsAutomatically = false

    var body: some View {
        DialogFrame("Download rules", width: 720) {
            HStack(alignment: .top, spacing: 18) {
                ruleList.frame(width: 170)
                if let selection, rules.indices.contains(selection) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            RuleEditor(rule: $rules[selection], store: store, categories: model.categoryNames)
                            matches(rules[selection])
                        }
                        // Room for the edges of the fields, which the scroll view would cut.
                        .padding(2)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    ContentUnavailableView {
                        Label("No Rule Selected", systemImage: "wand.and.stars")
                    } description: {
                        Text("A rule downloads new articles whose titles match it.")
                    } actions: {
                        if rules.isEmpty { Button("Add a Rule") { add(RSSRule(name: "New Rule")) } }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: 440)
        } extra: {
            Toggle("Download by itself", isOn: $downloadsAutomatically)
            Button("Import…", action: importRules)
            Button("Export…", action: exportRules).disabled(rules.isEmpty)
            if let problem { Text(problem).foregroundStyle(QB.error).font(.callout) }
        } buttons: {
            CancelButton { dismiss() }
            Button("Save", action: save).keyboardShortcut(.defaultAction)
        }
        .onAppear { rules = store.rules; selection = rules.isEmpty ? nil : 0 }
    }

    private var ruleList: some View {
        VStack(alignment: .leading, spacing: 6) {
            List(selection: $selection) {
                ForEach(rules.indices, id: \.self) { index in
                    Toggle(rules[index].name, isOn: $rules[index].isEnabled).toggleStyle(.checkbox).lineLimit(1).tag(index)
                }
            }
            .dialogList()
            HStack(spacing: 6) {
                Button("Add Rule", systemImage: "plus") { add(RSSRule(name: "New Rule")) }.help("Add a rule")
                Button("Remove Rule", systemImage: "minus") { remove() }.disabled(selection == nil).help("Remove the rule")
                Button("Duplicate Rule", systemImage: "plus.square.on.square") { if let selection { add(rules[selection]) } }.disabled(selection == nil).help("Duplicate the rule")
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless)
        }
    }

    private struct Match: Identifiable {
        let id: String
        let title: String
        let feed: String
    }

    private func matches(_ rule: RSSRule) -> some View {
        let found = store.matches(rule).map { Match(id: "\($0.feed)|\($0.article.id)", title: $0.article.title, feed: $0.feed) }
        return VStack(alignment: .leading, spacing: 5) {
            Text(found.isEmpty ? (rule.feeds.isEmpty ? "Choose a feed for this rule" : "Finds nothing right now") : "Finds \(counted(found.count, "article")) right now")
                .font(.callout.weight(.semibold)).foregroundStyle(.secondary)
            if !found.isEmpty { RowsBox(items: found, limit: 4, height: 150) { TwoLines(name: $0.title, detail: $0.feed) } }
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
    @State private var showsMore = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Form {
                TextField("Name", text: $rule.name)
                TextField("Must contain", text: $rule.mustContain, prompt: Text(rule.usesRegex ? "show.*1080p" : "show 1080p | show 720p"))
                if !rule.usesRegex { Text("| separates alternatives, * and ? stand for any letters").font(.caption).foregroundStyle(.secondary) }
                TextField("Must not contain", text: $rule.mustNotContain, prompt: Text("For example cam"))
                LabeledContent("Feeds") {
                    VStack(alignment: .leading, spacing: 4) {
                        if store.feeds.isEmpty { Text("No feeds yet").foregroundStyle(.secondary) }
                        ForEach(store.feeds) { feed in
                            Toggle(feed.name, isOn: Binding(
                                get: { rule.feeds.contains(feed.url) },
                                set: { on in if on { rule.feeds.append(feed.url) } else { rule.feeds.removeAll { $0 == feed.url } } }))
                        }
                    }
                }
                Picker("Category", selection: $rule.category) {
                    Text("None").tag("")
                    ForEach(categories.contains(rule.category) || rule.category.isEmpty ? categories : categories + [rule.category], id: \.self) { CategoryLabel(name: $0).tag($0) }
                }
                .fixedSize()
                Toggle("Take each episode only once", isOn: $rule.isSmart).help("Looks for S01E02, 1x02 or a date in the title.")
            }
            .formStyle(.columns)
            DisclosureGroup("More options", isExpanded: $showsMore) {
                Form {
                    TextField("Episodes", text: $rule.episodeFilter, prompt: Text("1x2;8-15;30-;"))
                    TextField("Tags", text: Binding(
                        get: { rule.tags.joined(separator: ", ") },
                        set: { rule.tags = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }),
                              prompt: Text("Separate with commas"))
                    FolderRow(title: "Save to", path: $rule.savePath, placeholder: "As in Settings")
                    Picker("Start", selection: $rule.addStopped) {
                        Text("As in Settings").tag(Bool?.none)
                        Text("Always").tag(Bool?.some(false))
                        Text("Never").tag(Bool?.some(true))
                    }
                    .fixedSize()
                    Picker("Folder layout", selection: $rule.layout) {
                        Text("As in Settings").tag(TorrentContentLayout?.none)
                        ForEach(TorrentContentLayout.allCases) { Text($0.label).tag(TorrentContentLayout?.some($0)) }
                    }
                    .fixedSize()
                    LabeledContent("Priority") { number("Priority", $rule.priority, 0...999) }
                    LabeledContent("Pause after a match") { HStack { number("Days", $rule.ignoreDays, 0...365); Text("days").foregroundStyle(.secondary) } }
                    Toggle("Use regular expressions", isOn: $rule.usesRegex)
                }
                .formStyle(.columns)
                .padding(.top, 8)
            }
            if let last = rule.lastMatch { Text("Last match: \(Format.date(last))").font(.callout).foregroundStyle(.secondary) }
        }
    }

    private func number(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        TextField(title, value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = min(max($0, range.lowerBound), range.upperBound) }), format: .number)
            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 60)
    }
}

#if DEBUG
#Preview("Rules") { let model = AppModel(); RSSRulesSheet(store: model.rss).environment(model) }
#Preview("Rule") {
    @Previewable @State var rule = {
        var rule = RSSRule(name: "Rick and Morty")
        rule.mustContain = "rick morty 1080p"
        rule.isSmart = true
        return rule
    }()
    RuleEditor(rule: $rule, store: AppModel().rss, categories: ["Movies", "Shows"]).textFieldStyle(.roundedBorder).padding().frame(width: 500)
}
#endif
