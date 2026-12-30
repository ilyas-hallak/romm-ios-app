//
//  TVSettingsRow.swift
//  romm-tv
//
//  Shared building blocks for every TV settings screen, modeled on the tvOS
//  Settings app: a centered column of compact rows, title left, value right,
//  grouped under a small header with an optional footer.
//

import SwiftUI

/// Settings-only metrics, so the shared `RommSpacing` tokens the detail
/// screens rely on stay untouched.
enum TVSettingsLayout {
    static let columnWidth: CGFloat = 1100
    static let rowMinHeight: CGFloat = 70
    static let rowPaddingHorizontal: CGFloat = 28
    static let rowPaddingVertical: CGFloat = 12
    static let rowCornerRadius: CGFloat = 14
    static let rowSpacing: CGFloat = 6
    static let sectionSpacing: CGFloat = 44
    static let sectionTextSpacing: CGFloat = 12
    static let focusScale: CGFloat = 1.02
}

/// Scrolling page with the centered settings column.
struct TVSettingsPage<Content: View>: View {
    var title: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TVSettingsLayout.sectionSpacing) {
                if let title {
                    Text(title)
                        .font(RommTypography.heading)
                        .padding(.horizontal, TVSettingsLayout.rowPaddingHorizontal)
                }
                content
            }
            .frame(maxWidth: TVSettingsLayout.columnWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.vertical, RommSpacing.screenMarginVertical)
        }
        // The focused row grows a little and must not be cut at the edges.
        .scrollClipDisabled()
        .background(RommColors.background)
    }
}

/// A group of rows with an optional header above and footer below.
struct TVSettingsSection<Content: View>: View {
    var header: String? = nil
    var footer: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: TVSettingsLayout.sectionTextSpacing) {
            if let header {
                Text(header)
                    .font(RommTypography.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, TVSettingsLayout.rowPaddingHorizontal)
            }
            VStack(spacing: TVSettingsLayout.rowSpacing) {
                content
            }
            if let footer {
                Text(footer)
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, TVSettingsLayout.rowPaddingHorizontal)
            }
        }
    }
}

enum TVSettingsRowRole {
    case standard
    case destructive
    /// Read-only: still focusable, but with a quieter highlight.
    case info
}

/// Focus look of a settings row: a white pill with dark text, like the
/// system Settings app. Destructive rows turn red instead, so the red stays
/// readable while focused.
struct TVSettingsRowStyle: ButtonStyle {
    var role: TVSettingsRowRole = .standard
    @Environment(\.isFocused) private var isFocused
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(RommTypography.body)
            .foregroundStyle(foreground)
            .padding(.horizontal, TVSettingsLayout.rowPaddingHorizontal)
            .padding(.vertical, TVSettingsLayout.rowPaddingVertical)
            .frame(maxWidth: .infinity, minHeight: TVSettingsLayout.rowMinHeight, alignment: .leading)
            // Only the pill grows on focus, so the text stays in line with
            // the rows above and below.
            .background {
                RoundedRectangle(cornerRadius: TVSettingsLayout.rowCornerRadius)
                    .fill(background)
                    .scaleEffect(isLifted ? TVSettingsLayout.focusScale : 1)
                    .shadow(color: .black.opacity(isLifted ? 0.35 : 0), radius: 12, y: 6)
            }
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }

    private var isLifted: Bool {
        isFocused && role != .info
    }

    private var foreground: Color {
        switch (role, isFocused) {
        case (.destructive, true): .white
        case (.destructive, false): .red
        case (.standard, true): .black
        default: .white
        }
    }

    private var background: Color {
        switch (role, isFocused) {
        case (.destructive, true): .red
        case (.standard, true): .white
        case (.info, true): .white.opacity(0.16)
        default: .white.opacity(0.06)
        }
    }
}

enum TVSettingsAccessory {
    case none
    /// The row pushes another page.
    case chevron
    case checkmark
}

/// Title left, value and accessory right. Colors follow the row style, so
/// the secondary value stays readable on the focused white pill.
struct TVSettingsRowLabel: View {
    let title: String
    var value: String? = nil
    var accessory: TVSettingsAccessory = .none

    var body: some View {
        HStack(spacing: RommSpacing.rowSpacing) {
            Text(title)
            Spacer(minLength: RommSpacing.contentSpacing)
            if let value {
                Text(value)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
            switch accessory {
            case .none:
                EmptyView()
            case .chevron:
                Image(systemName: "chevron.right")
                    .font(RommTypography.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            case .checkmark:
                Image(systemName: "checkmark")
                    .font(RommTypography.caption.weight(.bold))
            }
        }
    }
}

/// Row that pushes a sub page.
struct TVSettingsLinkRow<Destination: View>: View {
    let title: String
    var value: String? = nil
    @ViewBuilder let destination: Destination

    var body: some View {
        NavigationLink {
            destination
                // With focus up in the tab bar, Back quits the app instead of popping the page.
                .toolbar(.hidden, for: .tabBar)
        } label: {
            TVSettingsRowLabel(title: title, value: value, accessory: .chevron)
        }
        .buttonStyle(TVSettingsRowStyle())
    }
}

/// A row that flips a bool on select and shows On/Off as its value, like
/// the system Settings app, instead of a switch.
struct TVSettingsToggleRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            TVSettingsRowLabel(title: title, value: isOn ? "On" : "Off")
        }
        .buttonStyle(TVSettingsRowStyle())
    }
}

struct TVSettingsDestructiveRow: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            TVSettingsRowLabel(title: title)
        }
        .buttonStyle(TVSettingsRowStyle(role: .destructive))
    }
}

/// Read-only row that still takes focus. A pushed page with nothing
/// focusable leaves focus in the tab bar, where Menu quits the app instead
/// of going back.
struct TVSettingsInfoRow<Label: View>: View {
    @ViewBuilder let label: Label

    var body: some View {
        Button {} label: { label }
            .buttonStyle(TVSettingsRowStyle(role: .info))
    }
}

extension TVSettingsInfoRow where Label == TVSettingsRowLabel {
    init(title: String, value: String? = nil) {
        self.label = TVSettingsRowLabel(title: title, value: value)
    }
}

/// Row with the current choice as its value, pushing a page with all
/// options, which goes back once one is picked.
struct TVSettingsPickerRow<Option: Hashable & Identifiable>: View {
    let title: String
    let options: [Option]
    @Binding var selection: Option
    let optionTitle: (Option) -> String

    var body: some View {
        TVSettingsLinkRow(title: title, value: optionTitle(selection)) {
            TVSettingsPickerPage(title: title, options: options, selection: $selection, optionTitle: optionTitle)
        }
    }
}

private struct TVSettingsPickerPage<Option: Hashable & Identifiable>: View {
    let title: String
    let options: [Option]
    @Binding var selection: Option
    let optionTitle: (Option) -> String
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedOption: Option.ID?

    var body: some View {
        TVSettingsPage(title: title) {
            TVSettingsSection {
                ForEach(options) { option in
                    Button {
                        selection = option
                        dismiss()
                    } label: {
                        TVSettingsRowLabel(
                            title: optionTitle(option),
                            accessory: option == selection ? .checkmark : .none
                        )
                    }
                    .buttonStyle(TVSettingsRowStyle())
                    .focused($focusedOption, equals: option.id)
                }
            }
        }
        .onAppear { focusedOption = selection.id }
    }
}
