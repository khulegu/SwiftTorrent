import SwiftUI

/// What works, but isn't finished. All of it is off until someone turns it on, and then leaves no trace elsewhere.
struct ExperimentalSettingsView: View {
    var body: some View {
        SettingsForm {
            Section {
                Text("You can try these already, but they aren\u{2019}t finished. They can change or go away in a new version.")
                    .foregroundStyle(.secondary)
            }
            PosterSettingsSection()
        }
    }
}

#Preview { ExperimentalSettingsView().environment(AppModel()).frame(width: 540, height: 340) }
