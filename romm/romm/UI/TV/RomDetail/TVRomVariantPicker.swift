//
//  TVRomVariantPicker.swift
//  romm-tv
//
//  Menu below the action row to choose which file of a game to play: a disc,
//  a region or a revision.
//

import SwiftUI

struct TVRomVariantPicker: View {
    let viewModel: TVRomDetailViewModel

    var body: some View {
        HStack(spacing: RommSpacing.contentSpacing) {
            Text("Version")
                .font(RommTypography.caption)
                .foregroundStyle(.secondary)

            Menu {
                ForEach(viewModel.variantOptions) { option in
                    entry(for: option)
                }
            } label: {
                HStack(spacing: RommSpacing.tightSpacing) {
                    Text(viewModel.selectedVariantLabel ?? viewModel.selectedRom.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(RommTypography.caption)
                }
                .padding(.horizontal, RommSpacing.tightSpacing)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Version")
            .accessibilityValue(viewModel.selectedVariantLabel ?? "")
        }
    }

    private func entry(for option: TVRomDetailViewModel.VariantOption) -> some View {
        Button {
            viewModel.selectVariant(id: option.id)
        } label: {
            Text(option.variant.label)
            if option.isOnThisAppleTV {
                Text("On this Apple TV")
            } else if option.isMissingFromServer {
                Text("Missing on server")
            }
            if option.isSelected {
                Image(systemName: "checkmark")
            }
        }
        .disabled(!option.isSelectable)
    }
}
