import Foundation

/// Files the copies in the ROM's save folder, with the date the app gave them:
/// `<rom>/external/<emulator>/<file>`.
final class WaitingExternalSaveRepository: PWaitingExternalSaveStore {
    private let rootDirectory: URL
    private let saveStore: PSaveStore
    private let serverData: PServerDataScope
    private let fileManager = FileManager.default

    init(rootDirectory: URL, saveStore: PSaveStore, serverData: PServerDataScope) {
        self.rootDirectory = rootDirectory
        self.saveStore = saveStore
        self.serverData = serverData
    }

    func all() -> [ExternalSaveCopy] {
        guard (try? serverData.checkSignIn()) != nil, let romIds = try? saveStore.listRomIds() else { return [] }
        return romIds.flatMap { romId in
            ExternalEmulatorID.allCases.flatMap { copies(romId: romId, emulator: $0) }
        }
    }

    func data(of save: ExternalSaveCopy) throws -> Data {
        try serverData.checkSignIn()
        return try Data(contentsOf: url(of: save))
    }

    func add(_ save: ExternalSaveCopy, data: Data) throws {
        try serverData.checkSignIn()
        let target = url(of: save)
        try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Dated before it is in place: with today's date it would look newer
        // than everything on the server.
        let draft = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fileManager.removeItem(at: draft) }
        try data.write(to: draft)
        try fileManager.setAttributes([.modificationDate: save.modifiedAt], ofItemAtPath: draft.path)
        if fileManager.fileExists(atPath: target.path) {
            _ = try fileManager.replaceItemAt(target, withItemAt: draft, options: .usingNewMetadataOnly)
        } else {
            try fileManager.moveItem(at: draft, to: target)
        }
    }

    func remove(_ save: ExternalSaveCopy) throws {
        try serverData.checkSignIn()
        let target = url(of: save)
        guard fileManager.fileExists(atPath: target.path) else { return }
        try fileManager.removeItem(at: target)
    }

    private func copies(romId: Int, emulator: ExternalEmulatorID) -> [ExternalSaveCopy] {
        let files = (try? fileManager.contentsOfDirectory(
            at: folder(romId: romId, emulator: emulator), includingPropertiesForKeys: nil
        )) ?? []
        return files.compactMap { file in
            guard let date = (try? fileManager.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date else { return nil }
            return ExternalSaveCopy(romId: romId, emulator: emulator, fileName: file.lastPathComponent, modifiedAt: date)
        }
    }

    private func url(of save: ExternalSaveCopy) -> URL {
        folder(romId: save.romId, emulator: save.emulator)
            .appendingPathComponent((save.fileName as NSString).lastPathComponent)
    }

    private func folder(romId: Int, emulator: ExternalEmulatorID) -> URL {
        SaveStorePaths.romDir(root: rootDirectory, key: serverData.key(for: romId))
            .appendingPathComponent("external", isDirectory: true)
            .appendingPathComponent(emulator.rawValue, isDirectory: true)
    }
}
