//
//  TVPlatformsViewModelTests.swift
//  rommTests
//
//  Covers TVPlatformsViewModel.load(): empty platforms are filtered out,
//  platforms with a bundled core sort first, and a failing request clears
//  the list and sets an error message.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct TVPlatformsViewModelTests {

    private func makeViewModel(
        platforms: FakePlatformsRepository = FakePlatformsRepository(),
        availability: FakePlatformsCoreAvailability = FakePlatformsCoreAvailability(),
        localROMRepository: RecordingLocalROMRepository = RecordingLocalROMRepository(),
        platformVisibilityPreference: FakePlatformVisibilityPreference = FakePlatformVisibilityPreference(showOnlyPlayablePlatforms: false)
    ) -> TVPlatformsViewModel {
        TVPlatformsViewModel(
            getPlatformsUseCase: GetPlatformsUseCase(platformsRepository: platforms),
            platformCores: TVPlatformCores(availability: availability),
            localROMRepository: localROMRepository,
            platformVisibilityPreference: platformVisibilityPreference
        )
    }

    @Test func loadFiltersEmptyPlatformsAndSortsCoresFirst() async {
        let platforms = FakePlatformsRepository()
        platforms.platforms = [
            Platform(id: 1, name: "Game Boy", slug: "gb", romCount: 12),
            Platform(id: 2, name: "No ROMs Yet", slug: "empty", romCount: 0),
            Platform(id: 3, name: "No Core", slug: "no-core-slug", romCount: 3)
        ]
        let availability = FakePlatformsCoreAvailability()
        availability.availableCores = [.gambatte]
        let viewModel = makeViewModel(platforms: platforms, availability: availability)

        await viewModel.load()

        #expect(viewModel.rows.map(\.platform.id) == [1, 3])
        #expect(viewModel.rows.first?.isPlayable == true)
        #expect(viewModel.rows.last?.isPlayable == false)
        #expect(viewModel.isLoading == false)
        #expect(viewModel.errorMessage == nil)
    }

    @Test func loadHidesPlatformsWithoutACoreWhenShowOnlyPlayableIsOn() async {
        let platforms = FakePlatformsRepository()
        platforms.platforms = [
            Platform(id: 1, name: "Game Boy", slug: "gb", romCount: 12),
            Platform(id: 3, name: "No Core", slug: "no-core-slug", romCount: 3)
        ]
        let availability = FakePlatformsCoreAvailability()
        availability.availableCores = [.gambatte]
        let viewModel = makeViewModel(
            platforms: platforms,
            availability: availability,
            platformVisibilityPreference: FakePlatformVisibilityPreference(showOnlyPlayablePlatforms: true)
        )

        await viewModel.load()

        #expect(viewModel.rows.map(\.platform.id) == [1])
    }

    @Test func aSlowStreamingAnswerDoesNotHoldUpThePlatforms() async {
        let platforms = FakePlatformsRepository()
        platforms.platforms = [
            Platform(id: 1, name: "Game Boy", slug: "gb", romCount: 12),
            Platform(id: 2, name: "PlayStation 2", slug: "ps2", romCount: 3)
        ]
        let availability = FakePlatformsCoreAvailability()
        availability.availableCores = [.gambatte]
        let streaming = FakeGetStreamingAvailability(streaming: ["ps2"])
        let preferences = FakeStreamingPreferences()
        preferences.isEnabled = true
        let viewModel = TVPlatformsViewModel(
            getPlatformsUseCase: GetPlatformsUseCase(platformsRepository: platforms),
            platformCores: TVPlatformCores(
                availability: availability,
                streamingOffer: TVStreamingOffer(preferences: preferences, getAvailability: streaming)
            ),
            localROMRepository: RecordingLocalROMRepository(),
            platformVisibilityPreference: FakePlatformVisibilityPreference(showOnlyPlayablePlatforms: true)
        )
        var shownWhileWaiting: [Int] = []
        streaming.beforeAnswer = { shownWhileWaiting = viewModel.rows.map(\.platform.id) }

        await viewModel.load()

        #expect(shownWhileWaiting == [1])
        #expect(viewModel.rows.map(\.platform.id) == [1, 2])
    }

    @Test func loadAnnotatesRowsWithTheDownloadedCountForTheirPlatform() async {
        let platforms = FakePlatformsRepository()
        platforms.platforms = [
            Platform(id: 1, name: "Game Boy", slug: "gb", romCount: 12)
        ]
        let localROMRepository = RecordingLocalROMRepository()
        localROMRepository.downloadedROMs = [
            DownloadedROM(id: 1, name: "Rom A", platformName: "Game Boy", platformSlug: "gb", downloadedAt: .now, totalSizeBytes: 0, localDirectory: "", files: [], urlCover: nil),
            DownloadedROM(id: 2, name: "Rom B", platformName: "Game Boy", platformSlug: "gb", downloadedAt: .now, totalSizeBytes: 0, localDirectory: "", files: [], urlCover: nil)
        ]
        let viewModel = makeViewModel(platforms: platforms, localROMRepository: localROMRepository)

        await viewModel.load()

        #expect(viewModel.rows.first?.downloadedCount == 2)
    }

    @Test func loadClearsRowsAndSetsAnErrorWhenTheRequestFails() async {
        let platforms = FakePlatformsRepository()
        platforms.errorToThrow = FakePlatformsError()
        let viewModel = makeViewModel(platforms: platforms)

        await viewModel.load()

        #expect(viewModel.rows.isEmpty)
        #expect(viewModel.isLoading == false)
        #expect(viewModel.errorMessage != nil)
    }
}

// MARK: - Test doubles

private struct FakePlatformsError: Error {}

private final class FakePlatformsRepository: PPlatformsRepository, @unchecked Sendable {
    var platforms: [Platform] = []
    var errorToThrow: Error?

    func getPlatforms() async throws -> [Platform] {
        if let errorToThrow {
            throw errorToThrow
        }
        return platforms
    }

    func addPlatform(name: String, slug: String) async throws -> Platform { fatalError("not used in these tests") }
    func deletePlatform(id: Int) async throws { fatalError("not used in these tests") }
}

private final class FakePlatformsCoreAvailability: PLibretroCoreAvailability, @unchecked Sendable {
    var availableCores: Set<LibretroCore> = []

    func isAvailable(_ core: LibretroCore) -> Bool { availableCores.contains(core) }
}

private final class FakePlatformVisibilityPreference: PTVPlatformVisibilityPreference {
    var showOnlyPlayablePlatforms: Bool

    init(showOnlyPlayablePlatforms: Bool) {
        self.showOnlyPlayablePlatforms = showOnlyPlayablePlatforms
    }
}
