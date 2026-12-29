//
//  TVAchievementsTab.swift
//  romm-tv
//
//  The detail screen's Achievements tab: progress on top, every achievement
//  below. Display only, nothing is unlocked from here.
//

import SwiftUI
import Kingfisher

struct TVAchievementsTab: View {
    let achievements: TVAchievements

    private let columns = [
        GridItem(.flexible(), spacing: RommSpacing.contentSpacing, alignment: .top),
        GridItem(.flexible(), spacing: RommSpacing.contentSpacing, alignment: .top),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.contentSpacing) {
            progress
            if achievements.entries.isEmpty {
                Text("Achievement details are not available from this server.")
                    .font(RommTypography.body)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: RommSpacing.contentSpacing) {
                    ForEach(achievements.entries) { entry in
                        TVAchievementCard(entry: entry)
                    }
                }
                .focusSection()
            }
        }
    }

    @ViewBuilder
    private var progress: some View {
        if let awarded = achievements.awardedCount {
            HStack(spacing: RommSpacing.contentSpacing) {
                Label("\(awarded) of \(achievements.maximumCount) earned", systemImage: "trophy.fill")
                    .font(RommTypography.headline)
                    .foregroundStyle(RommColors.amber)
                ProgressView(value: Double(min(awarded, total)), total: Double(total))
                    .tint(RommColors.amber)
                    .frame(maxWidth: 600)
            }
        } else if achievements.isAccountLinked {
            Text("No progress has been reported for this game yet.")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
        } else {
            Text("\(achievements.maximumCount) achievements")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
        }
    }

    private var total: Int { max(achievements.maximumCount, 1) }
}

/// Focusable only so the remote can scroll through the list.
private struct TVAchievementCard: View {
    let entry: TVAchievements.Entry
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: RommSpacing.contentSpacing) {
            badge
            VStack(alignment: .leading, spacing: RommSpacing.tightSpacing) {
                HStack(alignment: .firstTextBaseline, spacing: RommSpacing.rowSpacing) {
                    Text(entry.achievement.title)
                        .font(RommTypography.headline)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if let points = entry.achievement.points {
                        Text("\(points) pts")
                            .font(RommTypography.caption)
                            .foregroundStyle(detailStyle)
                            .fixedSize()
                    }
                }
                if let description = entry.achievement.description, !description.isEmpty {
                    Text(description)
                        .font(RommTypography.caption)
                        .foregroundStyle(detailStyle)
                        .lineLimit(3)
                }
                if let unlockLabel = entry.unlockLabel {
                    Label(unlockLabel, systemImage: "checkmark.seal.fill")
                        .font(RommTypography.caption)
                        .foregroundStyle(isFocused ? .white : RommColors.success)
                }
            }
        }
        .padding(RommSpacing.contentSpacing)
        .frame(maxWidth: .infinity, minHeight: 136, alignment: .topLeading)
        .background(
            isFocused ? RommColors.accent : Color.white.opacity(0.08),
            in: RoundedRectangle(cornerRadius: RommRadii.card)
        )
        .scaleEffect(isFocused ? 1.02 : 1)
        .animation(.easeOut(duration: 0.15), value: isFocused)
        .focusable()
        .focused($isFocused)
        .accessibilityElement(children: .combine)
    }

    /// Grey on the accent fill would be hard to read.
    private var detailStyle: Color { .white.opacity(isFocused ? 0.9 : 0.6) }

    private var badge: some View {
        KFImage(entry.badgeURL)
            .resizable()
            .placeholder {
                Image(systemName: entry.earned == nil ? "seal" : "checkmark.seal.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(entry.earned == nil ? .secondary : RommColors.success)
            }
            .aspectRatio(contentMode: .fit)
            .frame(width: 88, height: 88)
            .clipShape(RoundedRectangle(cornerRadius: RommRadii.thumbnail))
    }
}
