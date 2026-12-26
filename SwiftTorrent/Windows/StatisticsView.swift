import SwiftUI

/// qBittorrent's Statistics window.
struct StatisticsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let stats = model.stats
        let ratio = stats.allTimeDownload > 0 ? Format.ratio(Double(stats.allTimeUpload) / Double(stats.allTimeDownload)) : "—"
        Form {
            Section("All Time") {
                LabeledContent("Uploaded", value: Format.size(stats.allTimeUpload))
                LabeledContent("Downloaded", value: Format.size(stats.allTimeDownload))
                LabeledContent("Share ratio", value: ratio)
            }
            Section("This Session") {
                LabeledContent("Uploaded", value: Format.size(stats.uploadSession))
                LabeledContent("Downloaded", value: Format.size(stats.downloadSession))
                LabeledContent("Wasted", value: Format.size(counter("net.recv_failed_bytes") + counter("net.recv_redundant_bytes")))
                LabeledContent("Connected peers", value: counter("peer.num_peers_connected").formatted())
            }
            Section("Disk") {
                LabeledContent("Waiting to be written", value: Format.size(counter("disk.queued_write_bytes")))
                LabeledContent("Waiting jobs", value: counter("disk.queued_disk_jobs").formatted())
                if !model.isRemote {
                    LabeledContent("Average time per job", value: averageJobTime)
                LabeledContent("Peers waiting to download from disk", value: counter("peer.num_peers_up_disk").formatted())
                LabeledContent("Peers waiting to write to disk", value: counter("peer.num_peers_down_disk").formatted())
                }
            }
        }
        .formStyle(.grouped)
        .monospacedDigit()
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func counter(_ name: String) -> Int64 { model.stats.counters[name] ?? 0 }

    private var averageJobTime: String {
        let jobs = counter("disk.num_read_ops") + counter("disk.num_write_ops")
        // libtorrent counts the time in microseconds.
        return jobs > 0 ? String(format: "%.1f ms", Double(counter("disk.disk_job_time")) / Double(jobs) / 1000) : "—"
    }
}
