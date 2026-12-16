//
//  InMemoryDownloadSortPreferenceStore.swift
//  rommTests
//

import Foundation
@testable import romm

/// Stand-in for the UserDefaults-backed store, so tests don't touch
/// UserDefaults.standard and can inspect or seed the current option directly.
final class InMemoryDownloadSortPreferenceStore: PDownloadSortPreferenceRepository, @unchecked Sendable {
    var option: DownloadSortOption = .downloadDate

    func get() -> DownloadSortOption { option }
    func set(_ option: DownloadSortOption) { self.option = option }
}
