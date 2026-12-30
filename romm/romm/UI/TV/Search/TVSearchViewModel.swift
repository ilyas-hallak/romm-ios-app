//
//  TVSearchViewModel.swift
//  romm
//
//  Live, debounced search for the Apple TV search tab. A server search that
//  fails (or no network at all) falls back to the ROMs already on this
//  Apple TV, filtered the same way #341 filters the rest of the app.
//

import Foundation
import Observation

/// Lets tests replace the debounce wait with a manually advanceable clock instead of real time.
protocol PTVSearchDebounceClock: Sendable {
    func sleep(for duration: Duration) async throws
}

struct ContinuousTVSearchDebounceClock: PTVSearchDebounceClock {
    func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}

@Observable
@MainActor
final class TVSearchViewModel {
    private(set) var results: [Rom] = []
    private(set) var isLoading = false
    /// The last search answered from the ROMs on this Apple TV, not the server.
    private(set) var isOffline = false
    /// ROM ids already on this Apple TV, so the grid can badge them like the other grids do,
    /// independent of whether the current results came from the server or the offline fallback.
    private(set) var downloadedRomIds: Set<Int> = []

    private let searchRomsUseCase: SearchRomsUseCase
    private let localROMRepository: PLocalROMRepository
    private let platformCores: TVPlatformCores
    private let platformVisibilityPreference: PTVPlatformVisibilityPreference
    private let recentSearchesStore: PTVRecentSearchesStore
    private let clock: PTVSearchDebounceClock

    private var searchTask: Task<Void, Never>?
    private static let debounce: Duration = .milliseconds(300)

    var recentTerms: [String] { recentSearchesStore.recentTerms }

    init(
        searchRomsUseCase: SearchRomsUseCase,
        localROMRepository: PLocalROMRepository,
        platformCores: TVPlatformCores,
        platformVisibilityPreference: PTVPlatformVisibilityPreference,
        recentSearchesStore: PTVRecentSearchesStore,
        clock: PTVSearchDebounceClock = ContinuousTVSearchDebounceClock()
    ) {
        self.searchRomsUseCase = searchRomsUseCase
        self.localROMRepository = localROMRepository
        self.platformCores = platformCores
        self.platformVisibilityPreference = platformVisibilityPreference
        self.recentSearchesStore = recentSearchesStore
        self.clock = clock
    }

    /// Debounced search, call on every keystroke from `.searchable`.
    func scheduleSearch(query: String) {
        searchTask?.cancel()

        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            clearResults()
            return
        }

        searchTask = Task {
            do {
                try await clock.sleep(for: Self.debounce)
            } catch {
                return
            }
            await execute(query: query)
        }
    }

    /// Immediate search, call on dictation/keyboard submit.
    func search(query: String) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchTask = Task { await execute(query: trimmed) }
    }

    func cancelAllTasks() {
        searchTask?.cancel()
        searchTask = nil
        isLoading = false
    }

    func clearResults() {
        searchTask?.cancel()
        searchTask = nil
        results = []
        isOffline = false
        isLoading = false
    }

    func clearRecentSearches() {
        recentSearchesStore.clear()
    }

    private func execute(query: String) async {
        isLoading = true
        defer {
            if !Task.isCancelled { isLoading = false }
        }

        let downloaded = (try? localROMRepository.getAllDownloadedROMs()) ?? []
        downloadedRomIds = Set(downloaded.map(\.id))

        do {
            let roms = try await searchRomsUseCase.execute(query: query)
            guard !Task.isCancelled else { return }
            isOffline = false
            // Search is not grouped by meta id, so a ROM whose file is gone
            // would sit next to the playable one under the same name.
            let playable = roms.filter(\.isPlayable)
            results = applyPlatformVisibility(to: playable)
            recentSearchesStore.record(query)
            isLoading = false
            // A slow answer must not hold up what plays here anyway.
            await platformCores.refreshStreaming()
            guard !Task.isCancelled else { return }
            results = applyPlatformVisibility(to: playable)
        } catch is CancellationError {
            return
        } catch let urlError as URLError where urlError.code == .cancelled {
            return
        } catch {
            guard !Task.isCancelled else { return }
            searchOffline(query: query, downloaded: downloaded)
            recentSearchesStore.record(query)
        }
    }

    private func searchOffline(query: String, downloaded: [DownloadedROM]) {
        isOffline = true
        let matches = downloaded
            .filter { $0.name.localizedCaseInsensitiveContains(query) }
            .map { $0.toRom() }
        results = applyPlatformVisibility(to: matches)
    }

    private func applyPlatformVisibility(to roms: [Rom]) -> [Rom] {
        guard platformVisibilityPreference.showOnlyPlayablePlatforms else { return roms }
        return roms.filter { platformCores.isPlayable($0.platformSlug) }
    }
}
