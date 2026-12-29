//
//  LaunchEmulatorUseCase.swift
//  romm
//
//  Created by Ilyas Hallak on 21.12.24.
//

import Foundation

enum LaunchDecision: Identifiable {
    case web(rom: Rom)
    #if !APP_STORE
    case native(rom: Rom, gameType: DeltaGameType)
    /// A web player game that runs on this device because the server is gone.
    case offline(rom: Rom, gameType: DeltaGameType)
    case libretro(rom: Rom, core: LibretroCore)
    #endif

    var id: String {
        switch self {
        case .web(let rom): return "web-\(rom.id)"
        #if !APP_STORE
        case .native(let rom, _): return "native-\(rom.id)"
        case .offline(let rom, _): return "offline-\(rom.id)"
        case .libretro(let rom, _): return "libretro-\(rom.id)"
        #endif
        }
    }

    var runsOnThisDevice: Bool {
        if case .web = self { return false }
        return true
    }

    /// EmulatorJS runs on the server, out of the app's reach, so a ROM booting
    /// there can neither be resumed nor snapshotted. Offline play leaves them
    /// out, since the web player could not load a state made here.
    var supportsSaveStates: Bool {
        switch self {
        case .web: return false
        #if !APP_STORE
        case .native, .libretro: return true
        case .offline: return false
        #endif
        }
    }
}

enum EmulatorLaunchResult {
    case success(LaunchDecision)
    case failure(EmulatorLaunchError)
}

enum EmulatorLaunchError: LocalizedError {
    case noServerConfigured
    case unsupportedPlatform(String)
    case romNotAvailable
    case serverUnreachable
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .noServerConfigured:
            return "No server configured. Please set up your ROMM server in Settings."
        case .unsupportedPlatform(let platform):
            return "Platform '\(platform)' is not supported for emulation."
        case .romNotAvailable:
            return "ROM file is not available. Please download it first or check your server connection."
        case .serverUnreachable:
            return "Your RomM server can't be reached. This game runs in the web player, "
                + "which needs a connection to the server."
        case .unknown(let message):
            return message
        }
    }
}

protocol PLaunchEmulatorUseCase {
    func execute(rom: Rom) async -> EmulatorLaunchResult
}

final class LaunchEmulatorUseCase: PLaunchEmulatorUseCase {
    private let tokenProvider: PTokenProvider
    private let checkEmulatorSupport: PCheckEmulatorSupportUseCase
    private let enginePreference: PEmulatorEnginePreference
    private let platformSupport: PPlatformEngineSupport
    private let apiClient: PRommAPIClient
    private let localROMRepository: PLocalROMRepository
    private let logger = Logger.emulator

    init(
        tokenProvider: PTokenProvider,
        checkEmulatorSupport: PCheckEmulatorSupportUseCase,
        enginePreference: PEmulatorEnginePreference,
        platformSupport: PPlatformEngineSupport,
        apiClient: PRommAPIClient,
        localROMRepository: PLocalROMRepository
    ) {
        self.tokenProvider = tokenProvider
        self.checkEmulatorSupport = checkEmulatorSupport
        self.enginePreference = enginePreference
        self.platformSupport = platformSupport
        self.apiClient = apiClient
        self.localROMRepository = localROMRepository
    }

    /// Falls back to a native core when the server is gone, but only where the
    /// save works in both. The setting stays as it is.
    func execute(rom: Rom) async -> EmulatorLaunchResult {
        let result = chooseEngine(for: rom)
        if case .success(.web) = result, await !apiClient.isServerReachable() {
            #if !APP_STORE
            if let gameType = offlineGameType(for: rom) {
                logger.info("[LaunchEmulator] server does not answer, playing on this device")
                return .success(.offline(rom: rom, gameType: gameType))
            }
            #endif
            logger.warning("[LaunchEmulator] FAIL: web player needs the server, which does not answer")
            return .failure(.serverUnreachable)
        }
        return result
    }

    #if !APP_STORE
    private func offlineGameType(for rom: Rom) -> DeltaGameType? {
        guard (try? localROMRepository.getDownloadedROM(byId: rom.id)) != nil else { return nil }
        return rom.platformSlug.flatMap(PlatformSlugToGameType.mapForOfflinePlay)
    }
    #endif

    private func chooseEngine(for rom: Rom) -> EmulatorLaunchResult {
        logger.info("[LaunchEmulator] execute called for rom id=\(rom.id) name=\(rom.name) "
            + "platformSlug=\(rom.platformSlug ?? "nil")")
        guard tokenProvider.getServerURL() != nil else {
            logger.warning("[LaunchEmulator] FAIL: no server configured")
            return .failure(.noServerConfigured)
        }
        guard let platformSlug = rom.platformSlug else {
            logger.warning("[LaunchEmulator] FAIL: platformSlug nil")
            return .failure(.unsupportedPlatform("Unknown"))
        }
        guard checkEmulatorSupport.execute(platformSlug: platformSlug) else {
            logger.warning("[LaunchEmulator] FAIL: platform '\(platformSlug)' not supported")
            return .failure(.unsupportedPlatform(platformSlug))
        }

        let supported = platformSupport.supportedEngines(for: platformSlug)
        let pref = enginePreference.current
        logger.info("[LaunchEmulator] platformSlug='\(platformSlug)', preference=\(pref.rawValue), "
            + "supported=\(supported.map { $0.rawValue })")
        let chosen: EmulatorEngine = {
            #if !APP_STORE
            // The web player runs on the server, which does not have this game.
            if rom.id < 0, supported.contains(.native) { return .native }
            #endif
            switch pref {
            case .web:
                if supported.contains(.web) { return .web }
                #if !APP_STORE
                return .native
                #else
                return .auto
                #endif
            #if !APP_STORE
            case .native: return supported.contains(.native) ? .native : .web
            #endif
            case .auto: return platformSupport.preferred(for: platformSlug)
            }
        }()
        logger.info("[LaunchEmulator] chosen engine=\(chosen.rawValue)")

        switch chosen {
        case .web:
            return .success(.web(rom: rom))
        #if !APP_STORE
        case .native:
            if let gameType = PlatformSlugToGameType.map(platformSlug) {
                return .success(.native(rom: rom, gameType: gameType))
            }
            if let core = PlatformSlugToLibretroCore.map(platformSlug) {
                return .success(.libretro(rom: rom, core: core))
            }
            // No native core for this platform. Only fall back to web when the
            // web engine is actually available in this build.
            if AppFeatures.webEmulatorEnabled {
                return .success(.web(rom: rom))
            }
            return .failure(.unsupportedPlatform(platformSlug))
        case .auto:
            return .success(.web(rom: rom))
        #else
        case .auto:
            // No on-device engine ships in this build. Play always hands the
            // ROM to an external app before this point is reached (see
            // ExternalPlayCoordinator); this is just the inert fallback.
            if AppFeatures.webEmulatorEnabled {
                return .success(.web(rom: rom))
            }
            return .failure(.unsupportedPlatform(platformSlug))
        #endif
        }
    }
}
