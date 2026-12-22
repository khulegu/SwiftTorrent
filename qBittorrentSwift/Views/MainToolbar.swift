import SwiftUI

struct MainToolbar: ToolbarContent {
    @Bindable var model: AppModel
    var onAddFile: () -> Void
    var onAddLink: () -> Void
    var onPreferences: () -> Void

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button(action: onAddFile) { Image(systemName: "document.badge.plus") }
                .help("Add Torrent File")
            Button(action: onAddLink) { Image(systemName: "link") }
                .help("Add Torrent Link")
            Button { model.removeSelected(deleteFiles: false) } label: { Image(systemName: "trash") }
                .help("Delete")
                .disabled(model.selection.isEmpty)
        }

        ToolbarItemGroup(placement: .navigation) {
            Button { model.resumeSelected() } label: { Image(systemName: "play.fill") }
                .help("Resume")
                .disabled(model.selection.isEmpty)
            Button { model.pauseSelected() } label: { Image(systemName: "pause.fill") }
                .help("Pause")
                .disabled(model.selection.isEmpty)
        }

        ToolbarItemGroup(placement: .navigation) {
            Button(action: onPreferences) { Image(systemName: "gearshape") }
                .help("Preferences")
        }

        ToolbarItemGroup(placement: .primaryAction) {
            searchField
            filterByMenu
            altSpeedButton
        }
    }

    private var searchField: some View {
        NativeSearchField(text: $model.searchText, placeholder: "Filter torrents...")
            .frame(width: 200)
    }

    private var filterByMenu: some View {
        HStack(spacing: 5) {
            Picker("Filter by:", selection: $model.filterField) {
                ForEach(FilterField.allCases) { field in
                    Text(field.rawValue).tag(field)
                }
            }
//            .labelsHidden()
//            .fixedSize()
        }
    }

    private var altSpeedButton: some View {
        Button {
            model.alternativeSpeedLimits.toggle()
        } label: {
            Image(systemName: model.alternativeSpeedLimits ? "tortoise.fill" : "tortoise")
                .foregroundStyle(model.alternativeSpeedLimits ? Color.orange : Color.primary)
        }
        .help(model.alternativeSpeedLimits
              ? "Alternative speed limits: on (click to use normal limits)"
              : "Alternative speed limits: off (click to throttle)")
    }
}

#Preview {
    NavigationStack {
        Color.clear
            .toolbar {
                MainToolbar(model: AppModel(), onAddFile: {}, onAddLink: {}, onPreferences: {})
            }
    }
    .frame(width: 700, height: 160)
}
