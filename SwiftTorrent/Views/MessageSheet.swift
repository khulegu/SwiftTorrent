import SwiftUI

/// Something that went wrong: what happened, to which torrent, and what can be done.
struct AppMessage: Identifiable {
    let id = UUID()
    let title: String
    var item = ""
    let text: String
    /// Beside OK, for what may help.
    var action: Action?

    struct Action {
        let label: String
        let run: @MainActor () -> Void
    }
}

struct MessageSheet: View {
    let message: AppMessage
    let close: () -> Void

    var body: some View {
        DialogFrame(message.title, width: 360) {
            if !message.item.isEmpty {
                GroupBox {
                    HStack(spacing: 8) {
                        Image(systemName: "doc").foregroundStyle(.secondary).accessibilityHidden(true)
                        Text(message.item).lineLimit(1).truncationMode(.middle).help(message.item)
                        Spacer(minLength: 0)
                    }
                    .font(.callout).padding(.horizontal, 4).padding(.vertical, 5)
                }
            }
            Text(message.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        } buttons: {
            if let action = message.action {
                CancelButton { close() }
                Button(action.label) { close(); action.run() }.keyboardShortcut(.defaultAction)
            } else {
                CloseButton(title: "OK", action: close)
            }
        }
    }
}

/// The last chance to keep the Mac on.
struct WhenDoneSheet: View {
    let model: AppModel
    /// Kept, because the model forgets it when the time is over.
    let action: WhenDone

    var body: some View {
        let left = model.whenDoneCountdown ?? 0
        DialogFrame("All downloads are finished", width: 360) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 5)
                    Circle().trim(from: 0, to: Double(left) / Double(AppModel.whenDoneSeconds))
                        .stroke(.tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: left)
                    Text("\(left)").font(.title3.weight(.semibold)).monospacedDigit()
                }
                .frame(width: 54, height: 54)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(left) seconds left")
                Text("\(sentence) when the clock is empty.").fixedSize(horizontal: false, vertical: true)
            }
        } buttons: {
            Button("\(action.label) Now") { model.finishWhenDone() }
            CloseButton(title: action == .quit ? "Keep It Open" : "Keep It On") { model.cancelWhenDone() }
        }
    }

    private var sentence: String {
        switch action {
        case .shutDown: "The Mac shuts down"
        case .sleep: "The Mac goes to sleep"
        case .quit, .nothing: "SwiftTorrent quits"
        }
    }
}

#if DEBUG
#Preview("Message") { MessageSheet(message: AppMessage(title: "This isn\u{2019}t a torrent file", item: "debian-12.5.0.torrent", text: "It is empty or damaged. Download it again and add it once more.")) {} }
#Preview("Try again") { MessageSheet(message: AppMessage(title: "That didn\u{2019}t work on Home", text: "There is no connection to the server at the moment.", action: .init(label: "Try Again") {})) {} }
#Preview("When done") { WhenDoneSheet(model: AppModel(), action: .shutDown) }
#endif
