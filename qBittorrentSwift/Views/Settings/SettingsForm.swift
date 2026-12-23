import SwiftUI

/// A page of the settings. It scrolls to the section that the search found.
struct SettingsForm<Content: View>: View {
    @ViewBuilder let content: Content
    private let navigator = SettingsNavigator.shared

    var body: some View {
        ScrollViewReader { scroller in
            Form { content }
                .formStyle(.grouped)
                .modifier(FadesUnderTitle())
                .task(id: navigator.jump) {
                    guard let section = navigator.section else { return }
                    // The page has to be there before it can scroll.
                    try? await Task.sleep(for: .milliseconds(60))
                    withAnimation(.easeOut(duration: 0.2)) { scroller.scrollTo(section, anchor: .top) }
                }
        }
    }
}

/// A section that the search can go to by its title.
struct SettingsSection<Content: View, Footer: View>: View {
    let title: String
    let content: Content
    let footer: Footer

    init(_ title: String, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer = { EmptyView() }) {
        self.title = title
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        Section { content } header: { Text(title).id(title) } footer: { footer }
    }
}

/// Since macOS 26 there is no bar behind the title: the page fades out before it gets there.
private struct FadesUnderTitle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content
                .scrollContentBackground(.hidden)
                .mask {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 36)
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 26)
                        Color.black
                    }
                    .ignoresSafeArea()
                }
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        } else {
            content
        }
    }
}
