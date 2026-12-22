import SwiftUI
import Charts

struct SpeedTabView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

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
                AxisMarks(values: .stride(by: Double(model.speedPeriod.rawValue) / 6)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let seconds = value.as(Int.self) {
                            Text(seconds == 0 ? "now" : "-" + Format.eta(-seconds))
                        }
                    }
                }
            }
            .chartXScale(domain: -model.speedPeriod.rawValue...0)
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
                Picker("Period", selection: $model.speedPeriod) { ForEach(SpeedPeriod.allCases) { Text($0.label).tag($0) } }
                    .labelsHidden().fixedSize().controlSize(.small)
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
