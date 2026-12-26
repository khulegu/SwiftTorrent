import SwiftUI

struct GeneralTabView: View {
    let torrent: Torrent

    var body: some View {
        let store = PosterStore.shared
        let poster = store.poster(for: torrent)
        ScrollView {
            HStack(alignment: .top, spacing: 16) {
                if store.isOn { PosterImage(poster: poster, width: 106) }
                VStack(alignment: .leading, spacing: 16) {
                    if store.isOn { PosterTitle(torrent: torrent, poster: poster) }
                    details
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var details: some View {
        PieceSection(map: torrent.pieceMap, progress: torrent.progress, availability: torrent.availability)
        if !torrent.errorText.isEmpty {
            Label(torrent.errorText, systemImage: "exclamationmark.triangle.fill").foregroundStyle(QB.error).textSelection(.enabled)
        }
        HStack(alignment: .top, spacing: 48) {
            infoGroup("Transfer", rows: transferRows)
            infoGroup("Information", rows: informationRows)
            Spacer(minLength: 0)
        }
    }

    private var transferRows: [(String, String)] {
        [
            ("Time Active", timeActive),
            ("ETA", Format.eta(torrent.eta)),
            ("Connections", connections),
            ("Seeds", torrent.seedsLabel),
            ("Peers", torrent.peersLabel),
            ("Downloaded", "\(Format.size(torrent.downloaded)) (\(Format.size(torrent.sessionDownloaded)) this session)"),
            ("Uploaded", "\(Format.size(torrent.uploaded)) (\(Format.size(torrent.sessionUploaded)) this session)"),
            ("Download Speed", Format.speed(torrent.downloadSpeed)),
            ("Upload Speed", Format.speed(torrent.uploadSpeed)),
            ("Download Limit", limit(torrent.downloadLimit)),
            ("Upload Limit", limit(torrent.uploadLimit)),
            ("Share Ratio", Format.ratio(torrent.ratio)),
            ("Popularity", Format.ratio(torrent.popularity)),
            ("Reannounce In", torrent.state.isPaused ? "—" : Format.eta(torrent.nextAnnounce)),
            ("Last Seen Complete", torrent.lastSeenComplete.map { Format.date($0) } ?? "Never"),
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
            ("Private", torrent.privateLabel.isEmpty ? "—" : torrent.privateLabel),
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
        Format.eta(torrent.activeTime) + (torrent.seedingTime > 0 ? " (seeded for \(Format.eta(torrent.seedingTime)))" : "")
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

/// Which parts of the torrent are here, and which parts the connected peers have.
private struct PieceSection: View {
    let map: PieceMap
    let progress: Double
    let availability: Double

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Progress").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                PieceBar(values: map.have, active: map.downloading)
                Text(Format.percent(progress)).gridColumnAlignment(.trailing)
            }
            // A finished torrent doesn't look for pieces, so there is nothing to show.
            if !map.availability.isEmpty {
                GridRow {
                    Text("Availability").foregroundStyle(.secondary)
                    PieceBar(values: map.availability, tint: QB.seeding)
                    Text(Format.availability(availability))
                }
            }
        }
        .font(.callout.monospacedDigit())
    }
}

#Preview {
    GeneralTabView(torrent: MockData.make().torrents[0])
        .frame(width: 620, height: 420)
}
