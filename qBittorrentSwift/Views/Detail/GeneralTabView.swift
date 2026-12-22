import SwiftUI

struct GeneralTabView: View {
    let torrent: Torrent

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 48) {
                infoGroup("Transfer", rows: transferRows)
                infoGroup("Information", rows: informationRows)
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var transferRows: [(String, String)] {
        [
            ("Time Active", timeActive),
            ("ETA", Format.eta(torrent.eta)),
            ("Connections", connections),
            ("Seeds", torrent.seedsLabel),
            ("Peers", torrent.peersLabel),
            ("Downloaded", Format.size(torrent.downloaded)),
            ("Uploaded", Format.size(torrent.uploaded)),
            ("Download Speed", Format.speed(torrent.downloadSpeed)),
            ("Upload Speed", Format.speed(torrent.uploadSpeed)),
            ("Download Limit", limit(torrent.downloadLimit)),
            ("Upload Limit", limit(torrent.uploadLimit)),
            ("Share Ratio", Format.ratio(torrent.ratio)),
            ("Wasted", Format.size(torrent.wasted))
        ]
    }

    private var informationRows: [(String, String)] {
        [
            ("Total Size", Format.size(torrent.size)),
            ("Pieces", pieces),
            ("Created By", torrent.createdBy.isEmpty ? "—" : torrent.createdBy),
            ("Created On", torrent.creationDate.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "—"),
            ("Added On", torrent.addedOn.formatted(date: .abbreviated, time: .shortened)),
            ("Completed On", torrent.completedOn?.formatted(date: .abbreviated, time: .shortened) ?? "—"),
            ("Save Path", torrent.savePath),
            ("Category", torrent.category.isEmpty ? "Uncategorized" : torrent.category),
            ("Tags", torrent.tags.isEmpty ? "—" : torrent.tags.joined(separator: ", ")),
            ("Hash v1", torrent.infoHashV1.isEmpty ? "—" : torrent.infoHashV1),
            ("Hash v2", torrent.infoHashV2.isEmpty ? "—" : torrent.infoHashV2),
            ("Comment", torrent.comment.isEmpty ? "—" : torrent.comment)
        ]
    }

    private var connections: String {
        let max = torrent.connectionsLimit > 0 ? "\(torrent.connectionsLimit)" : "∞"
        return "\(torrent.connectionsCurrent) (\(max) max)"
    }

    private var pieces: String {
        guard torrent.pieceCount > 0 else { return "—" }
        return "\(torrent.pieceCount) x \(Format.size(torrent.pieceLength)) (have \(torrent.piecesHave))"
    }

    private func limit(_ bytesPerSecond: Int64) -> String {
        bytesPerSecond > 0 ? Format.speed(bytesPerSecond) : "∞"
    }

    private var timeActive: String {
        Format.eta(max(0, Int(Date.now.timeIntervalSince(torrent.addedOn))))
    }

    private func infoGroup(_ title: String, rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
                ForEach(rows, id: \.0) { row in
                    GridRow {
                        Text(row.0)
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.trailing)
                        Text(row.1)
                            .textSelection(.enabled)
                    }
                }
            }
            .font(.callout)
        }
    }
}

#Preview {
    GeneralTabView(torrent: MockData.make().torrents[0])
        .frame(width: 620, height: 420)
}
