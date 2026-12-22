import AppKit

/// The standard About window, with the licenses of what the app is built with.
@MainActor
enum AboutPanel {
    /// What the services ask for when their pictures are shown.
    private static let posters = """
        Posters and covers

        Films: this product uses the TMDB API but is not endorsed or certified by TMDB. themoviedb.org
        TV shows: TVmaze, licensed under CC BY-SA 4.0. tvmaze.com
        Games: Steam. store.steampowered.com
        """

    static func show() {
        let text = Bundle.main.url(forResource: "Licenses", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let credits = NSAttributedString(string: posters + "\n\n--\n\n" + text, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.secondaryLabelColor,
        ])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate(ignoringOtherApps: true)
    }
}
