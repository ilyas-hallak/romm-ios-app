//
//  TVAchievements.swift
//  romm
//
//  What the Achievements tab shows: the game's RetroAchievements and how many
//  of them the signed-in user has, as reported by the RomM server.
//

import Foundation

struct TVAchievements: Equatable {
    struct Entry: Identifiable, Equatable {
        let achievement: RetroAchievement
        let earned: EarnedRetroAchievement?

        var id: String { achievement.id }
        var badgeURL: URL? {
            (earned == nil ? achievement.lockedBadgeURL : achievement.badgeURL).flatMap(URL.init)
        }
        /// Falls back to the raw server value for a date in an unknown format.
        var unlockLabel: String? {
            guard let earned else { return nil }
            let date = earned.earnedAtDate?.formatted(date: .abbreviated, time: .omitted) ?? earned.earnedAt
            return earned.earnedHardcoreAt == nil ? "Unlocked \(date)" : "Unlocked in hardcore mode \(date)"
        }
    }

    let entries: [Entry]
    /// `nil` while the server has no progress for this game.
    let awardedCount: Int?
    let maximumCount: Int
    /// Tells "nothing earned yet" from "no account linked" and "not known".
    let isAccountLinked: Bool

    init(details: RomDetails, user: User?) {
        let progress = user?.retroAchievementsProgression(for: details.retroAchievementsGameId)
        entries = details.retroAchievements
            .sorted { ($0.displayOrder ?? .max) < ($1.displayOrder ?? .max) }
            .map { Entry(achievement: $0, earned: progress?.earnedAchievement(for: $0)) }
        awardedCount = progress.map { $0.awardedCount ?? $0.earnedAchievements.count }
        maximumCount = progress?.maximumCount ?? details.retroAchievements.count
        isAccountLinked = user?.linkedRetroAchievementsUsername != nil
    }
}
