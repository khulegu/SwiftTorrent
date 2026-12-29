import SwiftUI

/// What the app is built with and where its data comes from, one row for each.
struct LicensesView: View {
    @State private var chosen: Credit.ID? = Credits.builtWith.first?.id

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(selection: $chosen) {
                Section("Built With") { ForEach(Credits.builtWith) { CreditRow(credit: $0) } }
                Section("Pictures and Data") { ForEach(Credits.data) { CreditRow(credit: $0) } }
                Section("This App") { CreditRow(credit: Credits.app).tag(Credits.app.id) }
            }
            .listStyle(.sidebar)
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(min: 200, ideal: 205, max: 280)
        } detail: {
            if let credit = Credits.all.first(where: { $0.id == chosen }) {
                CreditPage(credit: credit).id(credit.id)
            }
        }
        .navigationTitle("Licenses")
        .frame(minWidth: 640, minHeight: 380)
    }
}

private struct CreditRow: View {
    let credit: Credit

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(credit.name)
            Spacer()
            Text(credit.kind).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct CreditPage: View {
    let credit: Credit

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(credit.name).font(.title2.bold())
                        Text([credit.version, credit.kind].filter { !$0.isEmpty }.joined(separator: ", ")).foregroundStyle(.secondary)
                        Spacer(minLength: 16)
                        if let url = credit.url, let site = credit.site {
                            Link(site.replacing("www.", with: ""), destination: url)
                        }
                    }
                    Text(credit.note).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let logo = credit.logo {
                    Image(logo).resizable().scaledToFit().frame(height: 18).accessibilityLabel("\(credit.name) logo")
                }
                if !credit.license.isEmpty {
                    Divider()
                    Text(verbatim: credit.license)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .textSelection(.enabled)
            .padding(EdgeInsets(top: 12, leading: 20, bottom: 20, trailing: 20))
        }
    }
}

#Preview {
    LicensesView().frame(width: 780, height: 480)
}

#Preview("TMDB") {
    CreditPage(credit: Credits.data[0]).frame(width: 560, height: 200)
}
