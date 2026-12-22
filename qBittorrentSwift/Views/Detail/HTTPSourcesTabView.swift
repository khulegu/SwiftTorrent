import SwiftUI

struct HTTPSourcesTabView: View {
    var body: some View {
        ContentUnavailableView("No HTTP Sources", systemImage: "link",
                               description: Text("This torrent has no web seeds."))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    HTTPSourcesTabView()
        .frame(width: 480, height: 220)
}
