import SwiftUI

/// Hides a window's content behind the password. Transfers go on.
struct Lockable: ViewModifier {
    let model: AppModel

    func body(content: Content) -> some View {
        if model.isLocked { LockScreen(model: model) } else { content }
    }
}

private struct LockScreen: View {
    let model: AppModel
    @State private var password = ""
    @State private var isWrong = false
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.fill").font(.system(size: 40)).foregroundStyle(.secondary)
            Text("SwiftTorrent Is Locked").font(.title2.weight(.semibold))
            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder).frame(width: 220)
                .focused($isTyping)
            // Return presses this button, so the field needs no submit action of its own.
            Button("Unlock", action: unlock).keyboardShortcut(.defaultAction).disabled(password.isEmpty)
            Text(isWrong ? "That is not the password." : " ").foregroundStyle(QB.error).font(.callout)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .defaultFocus($isTyping, true)
        .task {
            // The window may not take keys yet at the moment the lock appears.
            try? await Task.sleep(for: .milliseconds(200))
            isTyping = true
        }
    }

    private func unlock() {
        isWrong = !model.unlock(password)
        password = ""
        // Emptying the field disables the button, which would otherwise end the typing.
        DispatchQueue.main.async { isTyping = true }
    }
}
