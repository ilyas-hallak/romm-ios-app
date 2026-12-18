//
//  TVGameDataRow.swift
//  romm-tv
//
//  One row of the Saves tab: a screenshot preview, when it was written, and
//  whether this device already has it.
//

import SwiftUI

struct TVGameDataRow: View {
    @Environment(\.isFocused) private var isFocused

    let remoteURLString: String?
    let updatedAt: Date
    let isLocal: Bool

    var body: some View {
        HStack(spacing: RommSpacing.rowSpacing) {
            TVGameScreenshotImage(localData: nil, remoteURLString: remoteURLString)
                .frame(width: 140, height: 79)
                .clipShape(RoundedRectangle(cornerRadius: RommRadii.thumbnail))

            VStack(alignment: .leading, spacing: RommSpacing.tightSpacing) {
                Text(updatedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(RommTypography.body)

                if isLocal {
                    Label("On this Apple TV", systemImage: "checkmark.circle.fill")
                        .font(RommTypography.caption)
                        .foregroundStyle(RommColors.success)
                }
            }

            Spacer()
        }
        .padding(RommSpacing.rowSpacing)
        .background(
            isFocused ? RommColors.accent.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: RommRadii.card)
        )
    }
}
