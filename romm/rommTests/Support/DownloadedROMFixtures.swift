//
//  DownloadedROMFixtures.swift
//  rommTests
//
//  Shared DownloadedROM factory for LocalDeviceDetailViewModel tests.
//

import Foundation
@testable import romm

func makeDownloadedROM(_ id: Int, name: String, lastPlayedAt: Date? = nil) -> DownloadedROM {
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
