//
//  RateField.swift
//
//  Input field made for typing network speed, with an
//  extra text that helps by showing human readable value
//
//  Created by Khulegu Batnasan on 2026.06.30.
//

import SwiftUI

struct RateField: View {
    let label: String
    @Binding var valueKiB: Int
    var systemImage: String?
    var unit: String = "KiB/s"
    var fieldWidth: CGFloat = 120
    var maxKiB: Int = Int(Int32.max / 1024) // libtorrent


    private var clamped: Binding<Int> {
        Binding(
            get: { min(max(valueKiB, 0), maxKiB) },
            set: { valueKiB = min(max($0, 0), maxKiB) }
        )
    }
  
    var body: some View {
        LabeledContent {
            VStack(alignment: .trailing, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    TextField("", value: clamped, format: .number)
                        .multilineTextAlignment(.trailing)
                        .frame(width: fieldWidth)
                    Text(unit)
                        .foregroundStyle(.secondary)
                    Stepper(value: clamped, in: 0...maxKiB) {
                        EmptyView()
                    }
                    .labelsHidden()
                }
                Text(Format.readableRate(kib: clamped.wrappedValue))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        } label: {
          Label {
              Text(label)
          } icon: {
              if let systemImage {
                  Image(systemName: systemImage)
              }
          }
        }
    }
}
