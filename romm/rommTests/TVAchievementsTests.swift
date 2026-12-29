import Foundation
import Testing
@testable import romm

struct TVAchievementsTests {
    private let details = RomDetails(
        id: 1, name: "Game", platformId: 1, hasRetroAchievements: true, retroAchievementsGameId: 50,
        retroAchievements: [
            Self.achievement(id: "2", badge: "b2", order: 2),
            Self.achievement(id: "9", badge: "b9", order: nil),
            Self.achievement(id: "1", badge: "b1", order: 1),
        ],
        platformDisplayName: "SNES"
    )

    @Test func ordersAsTheServerSaysAndMarksWhatIsEarned() {
        let earned = EarnedRetroAchievement(id: "b2", earnedAt: "2024-05-20 17:20:19", earnedHardcoreAt: nil)
        let achievements = TVAchievements(details: details, user: user(gameId: 50, awarded: 1, earned: [earned]))

        #expect(achievements.entries.map(\.id) == ["1", "2", "9"])
        #expect(achievements.entries.map { $0.earned != nil } == [false, true, false])
        #expect(achievements.entries[0].badgeURL?.absoluteString == "https://ra.example.com/b1_lock.png")
        #expect(achievements.entries[1].badgeURL?.absoluteString == "https://ra.example.com/b2.png")
        #expect(achievements.awardedCount == 1)
        #expect(achievements.maximumCount == 3)
    }

    @Test func progressOfAnotherGameDoesNotCount() {
        let achievements = TVAchievements(details: details, user: user(gameId: 51, awarded: 7, earned: []))
        #expect(achievements.awardedCount == nil)
        #expect(achievements.isAccountLinked)
    }

    @Test func listsTheAchievementsWithoutAUser() {
        let achievements = TVAchievements(details: details, user: nil)
        #expect(achievements.entries.count == 3)
        #expect(achievements.awardedCount == nil)
        #expect(!achievements.isAccountLinked)
    }

    private func user(gameId: Int, awarded: Int, earned: [EarnedRetroAchievement]) -> User {
        User(
            id: 1, username: "ilyas", role: .user, retroAchievementsUsername: "ra",
            retroAchievementsProgression: [RetroAchievementsProgression(
                gameId: gameId, awardedCount: awarded, awardedHardcoreCount: nil, maximumCount: nil,
                earnedAchievements: earned
            )]
        )
    }

    private static func achievement(id: String, badge: String, order: Int?) -> RetroAchievement {
        RetroAchievement(
            id: id, badgeId: badge, title: "Title \(id)", description: nil, points: 5,
            badgeURL: "https://ra.example.com/\(badge).png",
            lockedBadgeURL: "https://ra.example.com/\(badge)_lock.png", displayOrder: order
        )
    }
}
