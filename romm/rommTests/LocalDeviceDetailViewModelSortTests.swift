//
//  LocalDeviceDetailViewModelSortTests.swift
//  rommTests
//

import Testing
import Foundation
@testable import romm

@MainActor
struct LocalDeviceDetailViewModelSortTests {

    private func makeViewModel() -> (LocalDeviceDetailViewModel, InMemoryDownloadSortPreferenceStore) {
        let preferenceStore = InMemoryDownloadSortPreferenceStore()
        let factory = MockDependencyFactory(localROMRepository: RecordingLocalROMRepository())
        factory.downloadSortPreferenceRepository = preferenceStore
        let viewModel = LocalDeviceDetailViewModel(factory: factory)
        return (viewModel, preferenceStore)
    }

    @Test func updateSortOptionPersistsAndResortsEachGroup() {
        let (viewModel, preferenceStore) = makeViewModel()
        viewModel.romsByPlatform = [
            "Game Boy": [makeDownloadedROM(1, name: "zelda"), makeDownloadedROM(2, name: "alpha")]
        ]

        viewModel.updateSortOption(.alphabetical)

        #expect(preferenceStore.option == .alphabetical)
        #expect(viewModel.romsByPlatform["Game Boy"]?.map(\.name) == ["alpha", "zelda"])
    }

    @Test func markPlayedLocallyWithLastPlayedSortMovesTheROMToTheFrontOfItsGroup() {
        let (viewModel, _) = makeViewModel()
        viewModel.updateSortOption(.lastPlayed)
        viewModel.romsByPlatform = [
            "Game Boy": [
                makeDownloadedROM(1, name: "Played Recently", lastPlayedAt: Date(timeIntervalSince1970: 200)),
                makeDownloadedROM(2, name: "Never Played")
            ],
            "SNES": [
                makeDownloadedROM(3, name: "Other Platform Game")
            ]
        ]

        viewModel.markPlayedLocally(romId: 2, at: Date(timeIntervalSince1970: 300))

        #expect(viewModel.romsByPlatform["Game Boy"]?.map(\.id) == [2, 1])
        #expect(viewModel.romsByPlatform["SNES"]?.map(\.id) == [3])
    }
}
