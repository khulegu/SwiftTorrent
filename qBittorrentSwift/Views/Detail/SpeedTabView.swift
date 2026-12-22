import SwiftUI
import Charts

struct SpeedTabView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(model.speedHistory) { sample in
                    AreaMark(
                        x: .value("Time", -sample.secondsAgo),
                        y: .value("Speed", sample.download)
                    )
                    .foregroundStyle(QB.downloading.opacity(0.15))
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("Time", -sample.secondsAgo),
                        y: .value("Speed", sample.download),
                        series: .value("Series", "Download")
                    )
                    .foregroundStyle(QB.downloading)
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("Time", -sample.secondsAgo),
                        y: .value("Speed", sample.upload),
                        series: .value("Series", "Upload")
                    )
                    .foregroundStyle(QB.seeding)
                    .interpolationMethod(.catmullRom)
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: 10)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let seconds = value.as(Int.self) {
                            Text("\(-seconds)s")
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let bytes = value.as(Double.self) {
                            Text(Format.speed(Int64(bytes)))
                        }
                    }
                }
            }

            HStack(spacing: 16) {
                legend(color: QB.downloading, label: "Download")
                legend(color: QB.seeding, label: "Upload")
            }
            .font(.caption)
        }
        .padding(14)
    }

    private func legend(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 14, height: 4)
            Text(label).foregroundStyle(.secondary)
        }
    }
}

#Preview {
    SpeedTabView()
        .environment(AppModel())
        .frame(width: 620, height: 320)
}
