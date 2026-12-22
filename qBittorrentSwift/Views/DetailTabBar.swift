import SwiftUI

struct DetailTabBar: View {
    @Environment(AppModel.self) private var model

    private let leftTabs: [DetailTab] = [.general, .trackers, .peers, .httpSources, .content]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(leftTabs) { tabButton($0) }
            Spacer(minLength: 12)
            tabButton(.speed)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
    }

    private func tabButton(_ tab: DetailTab) -> some View {
        let selected = model.selectedDetailTab == tab
        return Button {
            model.selectedDetailTab = tab
        } label: {
            Text(tab.rawValue)
                .font(.callout)
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(selected ? Color(nsColor: .controlColor) : .clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(Color(nsColor: .separatorColor), lineWidth: selected ? 1 : 0)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    DetailTabBar()
        .environment(AppModel())
}
