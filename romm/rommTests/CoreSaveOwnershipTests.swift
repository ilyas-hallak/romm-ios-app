import Foundation
import Testing
@testable import romm

struct CoreSaveOwnershipTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CoreSaveOwnershipTests-\(UUID().uuidString)", isDirectory: true)
    private let first = ServerDataKey(accountId: "server_a_user1", romId: 7)
    private let second = ServerDataKey(accountId: "server_a_user2", romId: 7)
    private let legacy = ServerDataKey(accountId: nil, romId: 7)

    private var saveURL: URL { root.appendingPathComponent("ROMs/Tetris.sav") }
    private var clockURL: URL { root.appendingPathComponent("ROMs/Tetris.rtc") }
    private var workingCopyURL: URL { root.appendingPathComponent("tmp/Tetris.sav") }

    init() throws {
        for folder in ["ROMs", "tmp"] {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(folder), withIntermediateDirectories: true
            )
        }
    }

    private func start(_ key: ServerDataKey) throws {
        try CoreSaveOwnership(saveURL: saveURL, key: key, workDirectory: root.appendingPathComponent("tmp")).takeOver()
    }

    private func play(_ key: ServerDataKey, writing text: String) throws {
        try start(key)
        for url in [saveURL, clockURL, workingCopyURL] { try Data(text.utf8).write(to: url) }
    }

    private func text(at url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    @Test func theSecondPlayerStartsWithoutTheFirstOnesSave() throws {
        try play(first, writing: "first")

        try start(second)
        #expect(text(at: saveURL) == nil)
        #expect(text(at: clockURL) == nil)
        #expect(text(at: workingCopyURL) == nil)
    }

    @Test func everyoneFindsTheirOwnSaveAgain() throws {
        try play(first, writing: "first")
        try play(second, writing: "second")

        try start(first)
        #expect(text(at: saveURL) == "first")
        #expect(text(at: clockURL) == "first")
        try start(first)
        #expect(text(at: saveURL) == "first")
        try start(second)
        #expect(text(at: saveURL) == "second")
    }

    /// Two archives with the same name are unpacked into the same folder.
    @Test func anotherGameWithTheSameFileNameIsKeptApart() throws {
        try play(first, writing: "seven")
        try start(ServerDataKey(accountId: first.accountId, romId: 8))
        #expect(text(at: saveURL) == nil)
    }

    @Test func aSaveWithoutAMarkBelongsToTheOldData() throws {
        try Data("old".utf8).write(to: saveURL)
        try start(legacy)
        #expect(text(at: saveURL) == "old")

        try start(first)
        #expect(text(at: saveURL) == nil)
        try start(legacy)
        #expect(text(at: saveURL) == "old")
    }

    @Test func nothingIsLostWhenItIsUnclearWhoseSaveItIs() throws {
        try Data("unknown".utf8).write(to: saveURL)
        try start(first)
        #expect(text(at: saveURL.appendingPathExtension("unclaimed")) == "unknown")
    }

    @Test func aForeignSaveThatCannotBeMovedStopsTheStart() throws {
        try play(first, writing: "first")
        let folder = saveURL.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }

        #expect(throws: (any Error).self) { try start(second) }
        #expect(text(at: saveURL) == "first")
    }
}
