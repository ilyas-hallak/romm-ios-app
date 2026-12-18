//
//  TVGameDataRow.swift
//  romm-tv
//
//  One row of the full "Save States" or "Saves" list: a screenshot, when it
//  was written, and whether this device already has it.
//

import SwiftUI

struct TVGameDataRow: View {
    @Environment(\.isFocused) private var isFocused

    let localData: Data?
    let remoteURLString: String?
    let updatedAt: Date
    let isLocal: Bool
    /// `false` greys the row out: a state another core wrote that this
    /// device's core cannot load.
    var isSelectable: Bool = true
    let isResolving: Bool

    var body: some View {
        HStack(spacing: RommSpacing.rowSpacing) {
            TVGameScreenshotImage(localData: localData, remoteURLString: remoteURLString)
                .frame(width: 140, height: 79)
                .clipShape(RoundedRectangle(cornerRadius: RommRadii.thumbnail))
                .overlay {
                    if isResolving {
                        ZStack {
                            Color.black.opacity(0.4)
                            ProgressView()
                        }
                        .clipShape(RoundedRectangle(cornerRadius: RommRadii.thumbnail))
                    }
                }

            VStack(alignment: .leading, spacing: RommSpacing.tightSpacing) {
                Text(updatedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(RommTypography.body)

                if isLocal {
                    Label("On this Apple TV", systemImage: "checkmark.circle.fill")
                        .font(RommTypography.caption)
                        .foregroundStyle(RommColors.success)
                } else if !isSelectable {
                    Text("Not playable with this device's core")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()
        }
        .opacity(isSelectable ? 1 : 0.4)
        .padding(RommSpacing.rowSpacing)
        .background(
            isFocused ? RommColors.accent.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: RommRadii.card)
        )
    }
}
