import SwiftUI
import SwiftUIIntrospect

@main
struct QbittorrentSwiftApp: App {
    // Under Xcode's SwiftUI preview harness (XOJIT), starting a real libtorrent session
    // throws an uncaught C++ exception and aborts the preview. Previews don't need a real
    // engine, so use the in-memory mock there; normal runs use libtorrent.
    @State private var model = AppModel(
        engine: ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
            ? MockTorrentEngine()
            : LibTorrentEngine())

    init() {
        print("[SwiftTorrent] libtorrent linked, version \(LTEngineBridge.libtorrentVersion())")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1180, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
        Settings {
            SettingsView()
                .environment(model)
                // .modify {
                //     // Making the settings resizable. Doesn't work. I guess it only works on sheets.
                //     if #available(macOS 15.0, *) {
                //     $0.presentationSizing(.fitted)
                //     } else {
                //     $0.introspect(.window, on: .macOS(.v14)) { window in
                //         window.styleMask.formUnion(.resizable)
                //     }
                //     }
                // }
        }
        // .defaultSize(width: 700, height: 500)
        // .windowResizability(.contentSize)
    }
}
