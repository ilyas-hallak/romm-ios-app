//
//  LocalDeviceDetailViewModelSortTests.swift
//  rommTests
//

import Testing
import Foundation
@testable import romm

/// Minimal stand-in: these tests work directly on `romsByPlatform` in memory,
/// so the repository itself is never read from or written to.
private final class EmptyLocalROMRepository: PLocalROMRepository, @unchecked Sendable {
    let romsBaseURL = FileManager.default.temporaryDirectory
    func getAllDownloadedROMs() throws -> [DownloadedROM] { [] }
    func getDownloadedROMsByPlatform() throws -> [String: [DownloadedROM]] { [:] }
    func getDownloadedROM(byId id: Int) throws -> DownloadedROM? { nil }
    func saveDownloadedROM(_ rom: DownloadedROM) throws {}
    func deleteDownloadedROM(_ rom: DownloadedROM) throws {}
    func getTotalDownloadedSize() throws -> Int64 { 0 }
    func getDownloadedROMsCount() throws -> Int { 0 }
}

@MainActor
struct LocalDeviceDetailViewModelSortTests {

    private func rom(_ id: Int, name: String, lastPlayedAt: Date? = nil) -> DownloadedROM {
        DownloadedROM(
            id: id,
            name: name,
            platformName: "Game Boy",
            platformSlug: "gb",
            downloadedAt: Date(),
            totalSizeBytes: 0,
            localDirectory: "Game Boy/\(name)",
            files: [],
            urlCover: nil,
            lastPlayedAt: lastPlayedAt
        )
    }

    private func makeViewModel() -> (LocalDeviceDetailViewModel, InMemoryDownloadSortPreferenceStore) {
        let preferenceStore = InMemoryDownloadSortPreferenceStore()
        let factory = MockDependencyFactory(localROMRepository: EmptyLocalROMRepository())
        factory.downloadSortPreferenceRepository = preferenceStore
        let viewModel = LocalDeviceDetailViewModel(factory: factory)
        return (viewModel, preferenceStore)
    }

    @Test func updateSortOptionPersistsAndResortsEachGroup() {
        let (viewModel, preferenceStore) = makeViewModel()
        viewModel.romsByPlatform = [
            "Game Boy": [rom(1, name: "zelda"), rom(2, name: "alpha")]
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
                rom(1, name: "Played Recently", lastPlayedAt: Date(timeIntervalSince1970: 200)),
                rom(2, name: "Never Played")
            ],
            "SNES": [
                rom(3, name: "Other Platform Game")
            ]
        ]

        viewModel.markPlayedLocally(romId: 2, at: Date(timeIntervalSince1970: 300))

        #expect(viewModel.romsByPlatform["Game Boy"]?.map(\.id) == [2, 1])
        #expect(viewModel.romsByPlatform["SNES"]?.map(\.id) == [3])
    }
}
