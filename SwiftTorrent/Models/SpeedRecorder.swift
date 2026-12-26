import Foundation

/// How far back the speed graph looks.
enum SpeedPeriod: Int, CaseIterable, Identifiable {
    case minute = 60, fiveMinutes = 300, halfHour = 1800, threeHours = 10800, sixHours = 21600, twelveHours = 43200, day = 86400

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .minute: "1 Minute"
        case .fiveMinutes: "5 Minutes"
        case .halfHour: "30 Minutes"
        case .threeHours: "3 Hours"
        case .sixHours: "6 Hours"
        case .twelveHours: "12 Hours"
        case .day: "24 Hours"
        }
    }
    /// Seconds one point stands for: every period is drawn with a few hundred points at most.
    var step: Int { max(1, rawValue / 240) }
}

/// Remembers the session's speeds. Each resolution is averaged as the seconds come in, so a day
/// takes no more room than a minute.
struct SpeedRecorder {
    private struct Track {
        var step: Int
        var points: [(download: Int64, upload: Int64)] = []
        var sum: (download: Int64, upload: Int64) = (0, 0)
        var count = 0
    }
    private var tracks = Dictionary(uniqueKeysWithValues: SpeedPeriod.allCases.map { ($0, Track(step: $0.step)) })

    mutating func add(download: Int64, upload: Int64) {
        for period in SpeedPeriod.allCases {
            var track = tracks[period]!
            track.sum.download += download
            track.sum.upload += upload
            track.count += 1
            if track.count == track.step {
                track.points.append((track.sum.download / Int64(track.step), track.sum.upload / Int64(track.step)))
                if track.points.count > period.rawValue / track.step { track.points.removeFirst() }
                track.sum = (0, 0)
                track.count = 0
            }
            tracks[period] = track
        }
    }

    func samples(_ period: SpeedPeriod) -> [SpeedSample] {
        let points = tracks[period]!.points
        return points.enumerated().map { index, point in
            SpeedSample(secondsAgo: (points.count - 1 - index) * period.step, download: point.download, upload: point.upload)
        }
    }
}
