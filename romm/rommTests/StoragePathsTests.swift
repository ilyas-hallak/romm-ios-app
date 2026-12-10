//
//  StoragePathsTests.swift
//  rommTests
//
//  Pins where the stores land by default, so moving the storage root for
//  tvOS cannot quietly move the files of existing iOS installs.
//

import Foundation
import Testing
@testable import romm

struct StoragePathsTests {
    private let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    @Test func storageRootIsDocumentsOnIOS() {
        #expect(DefaultFileSystemService.documentsDirectory() == documents)
        #expect(DefaultFileSystemService().documentsDirectory() == documents)
        #expect(FileSystemRepository().documentsDirectory() == documents.path)
    }

    @Test func savesLiveInDocumentsSaves() {
        #expect(SaveStorePaths.defaultRootDirectory() == documents.appendingPathComponent("Saves", isDirectory: true))
    }

    @Test func romsLiveInDocumentsROMs() {
        #expect(LocalROMRepository().romsBaseURL == documents.appendingPathComponent("ROMs"))
    }
}
