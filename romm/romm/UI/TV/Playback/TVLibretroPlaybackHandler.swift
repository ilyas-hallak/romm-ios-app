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
    private let biosSync: PBIOSSyncUseCase
    private let makeCloudSync: CloudSyncFactory
    private let recordLastPlayed: PRecordLocalLastPlayedUseCase
    private let controllerProfilePreference: PControllerProfilePreference?
    private let ps1ResolutionPreference: PPS1ResolutionPreference?
    private let picturePreference: PPicturePreference?
    private let rewindPreference: PRewindPreference?
    private let speedHotkeysPreference: PSpeedHotkeysPreference?
    private let selectButtonPreference: PSelectButtonPreference?
    private let controlsHintPreference: PControlsHintPreference?
    private let analogSticksPreference: PAnalogSticksPreference?
    private let rumblePreference: PRumblePreference?
    private let manualRepository: PManualFileRepository?
    private let localROMRepository: PLocalROMRepository?
    private let discPlaylist: PDiscPlaylistWriter?

    init(
        getDownloadedROM: PGetDownloadedROMUseCase,
        resolveROMFile: PResolveROMFileUseCase,
        platformCores: TVPlatformCores,
        biosSync: PBIOSSyncUseCase,
        makeCloudSync: @escaping CloudSyncFactory,
        recordLastPlayed: PRecordLocalLastPlayedUseCase,
        controllerProfilePreference: PControllerProfilePreference? = nil,
        ps1ResolutionPreference: PPS1ResolutionPreference? = nil,
        picturePreference: PPicturePreference? = nil,
        rewindPreference: PRewindPreference? = nil,
        speedHotkeysPreference: PSpeedHotkeysPreference? = nil,
        selectButtonPreference: PSelectButtonPreference? = nil,
        controlsHintPreference: PControlsHintPreference? = nil,
        analogSticksPreference: PAnalogSticksPreference? = nil,
        rumblePreference: PRumblePreference? = nil,
        manualRepository: PManualFileRepository? = nil,
        localROMRepository: PLocalROMRepository? = nil,
        discPlaylist: PDiscPlaylistWriter? = nil
    ) {
        self.getDownloadedROM = getDownloadedROM
        self.resolveROMFile = resolveROMFile
        self.platformCores = platformCores
        self.biosSync = biosSync
        self.makeCloudSync = makeCloudSync
        self.recordLastPlayed = recordLastPlayed
        self.controllerProfilePreference = controllerProfilePreference
        self.ps1ResolutionPreference = ps1ResolutionPreference
        self.picturePreference = picturePreference
        self.rewindPreference = rewindPreference
        self.speedHotkeysPreference = speedHotkeysPreference
        self.selectButtonPreference = selectButtonPreference
        self.controlsHintPreference = controlsHintPreference
        self.analogSticksPreference = analogSticksPreference
        self.rumblePreference = rumblePreference
        self.manualRepository = manualRepository
        self.localROMRepository = localROMRepository
        self.discPlaylist = discPlaylist
    }

    func isDownloaded(rom: Rom) -> Bool {
        // The metadata record alone isn't enough: tvOS can purge the actual
        // game file from the cache while leaving `.metadata.json` behind, and
        // `GetDownloadedROMUseCase` only checks the metadata.
        guard let resolved = try? getDownloadedROM.execute(romId: rom.id) else { return false }
        return resolved.rom.hasFiles(in: resolved.baseURL)
    }

    func canPlay(rom: Rom) -> Bool {
        hasCore(rom: rom) && isDownloaded(rom: rom)
    }

    func hasCore(rom: Rom) -> Bool {
        platformCores.core(forPlatformSlug: rom.platformSlug) != nil
    }

    func stateScope(for rom: Rom) -> StateCoreScope? {
        guard let platformSlug = rom.platformSlug,
              let core = platformCores.core(forPlatformSlug: platformSlug) else { return nil }
        return .libretro(core)
    }

    func playableExtensions(for rom: Rom) -> Set<String>? {
        platformCores.core(forPlatformSlug: rom.platformSlug)
            .map { $0.allowedExtensions.union(["zip", "7z"]) }
    }

    func makePlayback(rom: Rom, resumeSlot: Int?) async throws -> TVPlayback {
        guard let platformSlug = rom.platformSlug,
              let core = platformCores.core(forPlatformSlug: platformSlug) else {
            throw TVPlaybackError.noCore
        }
        await biosSync.syncMissing(for: core)
        let missingBIOS = await biosSync.missingMandatory(for: core, platformSlug: platformSlug)
        guard missingBIOS.isEmpty else {
            throw TVPlaybackError.biosMissing(core: core)
        }
        let resolved = try getDownloadedROM.execute(romId: rom.id)
        // Resolved even when a playlist is used, this also finds damaged files.
        let gameURL = try resolveROMFile.execute(
            rom: resolved.rom,
            baseURL: resolved.baseURL,
            allowedExtensions: core.allowedExtensions
        )
        let playlistURL = core == .pcsxRearmed
            ? try discPlaylist?.playlist(
                for: resolved.rom, baseURL: resolved.baseURL, allowedExtensions: core.allowedExtensions
            )
            : nil
        let fileURL = playlistURL ?? gameURL
        let batteryFileName = fileURL.deletingPathExtension().lastPathComponent + ".srm"
        // Every start on this Apple TV passes through here, so this is what
        // feeds Continue Playing and the Top Shelf.
        try? recordLastPlayed.execute(romId: rom.id)
        return TVPlayback(
            romFileURL: fileURL,
            romId: rom.id,
            romName: rom.name,
            romCoverURL: rom.listCoverURL.flatMap(URL.init),
            core: core,
            resumeSlot: resumeSlot,
            cloudSync: makeCloudSync(rom, core, batteryFileName),
            sharesStatesWithIPhone: StateCoreScope.iPhoneSharesStates(platformSlug: rom.platformSlug, with: core),
            controllerProfilePreference: controllerProfilePreference,
            ps1ResolutionPreference: ps1ResolutionPreference,
            picturePreference: picturePreference,
            rewindPreference: rewindPreference,
            speedHotkeysPreference: speedHotkeysPreference,
            selectButtonPreference: selectButtonPreference,
            controlsHintPreference: controlsHintPreference,
            analogSticksPreference: analogSticksPreference,
            rumblePreference: rumblePreference,
            manualRepository: manualRepository,
            discSource: discSource(started: resolved.rom, core: core)
        )
    }

    private func discSource(started: DownloadedROM, core: LibretroCore) -> PGameDiscSource? {
        guard core == .pcsxRearmed, let localROMRepository else { return nil }
        return DownloadedGameDiscs(
            started: started,
            localROMRepository: localROMRepository,
            resolveROMFile: resolveROMFile,
            allowedExtensions: core.allowedExtensions
        )
    }
}
