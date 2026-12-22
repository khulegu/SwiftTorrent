import SwiftUI

struct StatusBarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 14) {
            Spacer()

            Text("DHT: \(model.dhtNodes) nodes")
                .foregroundStyle(.secondary)

            Divider().frame(height: 12)

            Image(systemName: "globe")
                .foregroundStyle(QB.downloading)
            Image(systemName: "speedometer")
                .foregroundStyle(QB.seeding)

            Divider().frame(height: 12)

            HStack(spacing: 4) {
                Image(systemName: "arrow.down")
                    .foregroundStyle(QB.downloading)
                Text("\(Format.speed(model.globalDownSpeed)) (\(Format.size(model.globalDownSession)))")
            }

            HStack(spacing: 4) {
                Image(systemName: "arrow.up")
                    .foregroundStyle(QB.seeding)
                Text("\(Format.speed(model.globalUpSpeed)) (\(Format.size(model.globalUpSession)))")
            }

            Spacer()
        }
        .font(.caption)
        .monospacedDigit()
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

#Preview {
    StatusBarView()
        .environment(AppModel())
        .frame(width: 700)
}
