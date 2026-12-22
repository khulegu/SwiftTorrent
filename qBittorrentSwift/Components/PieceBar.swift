import SwiftUI

/// qBittorrent's pieces bar: a strip across the whole torrent, darker where more of it is
/// there. Slots being downloaded right now are green.
struct PieceBar: View {
    var values: [Double]
    var active: [Bool] = []
    var tint: Color = .accentColor

    var body: some View {
        Canvas { context, size in
            guard !values.isEmpty else { return }
            let width = size.width / Double(values.count)
            for (index, value) in values.enumerated() {
                let isActive = index < active.count && active[index]
                guard value > 0 || isActive else { continue }
                // Half a point wider, so neighbours leave no seam between them.
                let slot = CGRect(x: Double(index) * width, y: 0, width: width + 0.5, height: size.height)
                context.fill(Path(slot), with: .color(isActive ? QB.downloading : tint.opacity(value)))
            }
        }
        .frame(height: 12)
        .background(.quaternary)
        .clipShape(.rect(cornerRadius: 3))
    }
}

#Preview {
    PieceBar(values: (0..<200).map { $0 < 80 ? 1 : ($0 % 7 == 0 ? 0.5 : 0) }, active: (0..<200).map { $0 == 90 })
        .padding()
        .frame(width: 400)
}
