//
//  TVSettingsRow.swift
//  romm-tv
//
//  Shared row styling for every TV settings screen: title left, value right
//  in secondary gray, matching the tvOS Settings app.
//

import SwiftUI

struct TVSettingsRowLabel: View {
    // Propagates from the enclosing Button/NavigationLink without a
    // .focusable() of our own, same as TVGameDataRow and TVGameCard.
    @Environment(\.isFocused) private var isFocused

    let title: String
    var value: String? = nil
    var isDestructive: Bool = false

    var body: some View {
        HStack {
            Text(title)
                .font(RommTypography.body)
                // Red reads as destructive on the dark background, but on
                // the white focus pill it loses almost all contrast. The
                // focused state falls back to black, same as every other
                // row's text does there.
                .foregroundStyle(destructiveTextColor)
            Spacer()
            if let value {
                Text(value)
                    .font(RommTypography.body)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var destructiveTextColor: AnyShapeStyle {
        guard isDestructive else { return AnyShapeStyle(.primary) }
        return isFocused ? AnyShapeStyle(.black) : AnyShapeStyle(.red)
    }
}

/// A row that flips a bool on select, shown as a value like a NavigationLink
/// row instead of a system switch, matching the rest of the Settings rows.
struct TVSettingsToggleRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            TVSettingsRowLabel(title: title, value: isOn ? "On" : "Off")
        }
    }
}

/// Read-only row that still takes focus. A pushed page with nothing
/// focusable leaves focus in the tab bar, where Menu quits the app instead
/// of going back.
struct TVSettingsInfoRow<Label: View>: View {
    @ViewBuilder let label: Label

    var body: some View {
        Button {} label: { label }
    }
}
