//
//  TVLibretroPlaybackHandler.swift
//  romm
//
//  Resolves a downloaded ROM to its file and core and builds the cloud sync
//  for the session, the same steps `LibretroEmulatorViewModel` takes on the
//  iPhone.
//

import Foundation

@MainActor
final class TVLibretroPlaybackHandler: TVRomPlaybackHandling {
    typealias CloudSyncFactory = @MainActor (
        _ rom: Rom, _ core: LibretroCore, _ batteryFileName: String
    ) -> CloudSaveSyncService?

    private let getDownloadedROM: PGetDownloadedROMUseCase
    private let resolveROMFile: PResolveROMFileUseCase
    private let platformCores: TVPlatformCores
    private let makeCloudSync: CloudSyncFactory

    init(
        getDownloadedROM: PGetDownloadedROMUseCase,
        resolveROMFile: PResolveROMFileUseCase,
        platformCores: TVPlatformCores,
        makeCloudSync: @escaping CloudSyncFactory
    ) {
        self.getDownloadedROM = getDownloadedROM
        self.resolveROMFile = resolveROMFile
        self.platformCores = platformCores
        self.makeCloudSync = makeCloudSync
    }

    func isDownloaded(rom: Rom) -> Bool {
        (try? getDownloadedROM.execute(romId: rom.id)) != nil
    }

    func canPlay(rom: Rom) -> Bool {
        platformCores.core(forPlatformSlug: rom.platformSlug) != nil && isDownloaded(rom: rom)
    }

    func makePlayback(rom: Rom) throws -> TVPlayback {
        guard let core = platformCores.core(forPlatformSlug: rom.platformSlug) else {
            throw TVPlaybackError.noCore
        }
        let resolved = try getDownloadedROM.execute(romId: rom.id)
        let fileURL = try resolveROMFile.execute(
            rom: resolved.rom,
            baseURL: resolved.baseURL,
            allowedExtensions: core.allowedExtensions
        )
        let batteryFileName = fileURL.deletingPathExtension().lastPathComponent + ".srm"
        return TVPlayback(
            romFileURL: fileURL,
            romId: rom.id,
            core: core,
            cloudSync: makeCloudSync(rom, core, batteryFileName),
            sharesStatesWithIPhone: StateCoreScope.iPhoneSharesStates(platformSlug: rom.platformSlug, with: core)
        )
    }
}
