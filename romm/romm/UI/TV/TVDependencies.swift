//
//  TVDependencies.swift
//  romm
//
//  Composition root for the Apple TV app. Deliberately small and independent
//  from `DefaultDependencyFactory`: that factory wires in SFTP, controller
//  skins and other iPhone-only features that don't exist here, and pulls in
//  types that don't compile on tvOS (UIScreenBrightness, MFTSFTPClient).
//  tvOS only ever needs pairing, the library, downloads and the player, so it
//  gets its own small set of use cases built directly on the shared
//  repositories.
//

import Foundation

@MainActor
final class TVDependencies {
    static let shared = TVDependencies()

    let apiClient: PRommAPIClient
    let tokenProvider: PTokenProvider
    let setupRepository: PSetupRepository
    let platformsRepository: PPlatformsRepository
    let romsRepository: PRomsRepository
    let collectionsRepository: PCollectionsRepository
    let collectionsCache: PCollectionsCacheRepository
    let deviceAuthService: PDeviceAuthService
    let heartbeatRepository: PHeartbeatRepository
    let saveSetupConfigurationUseCase: PSaveSetupConfigurationUseCase
    let sharedSignInRepository: PSharedSignInRepository
    let downloadQueueManager: DownloadQueueManager
    let experimentalN64Preference: PExperimentalN64Preference = UserDefaultsExperimentalN64PreferenceStore()
    let platformCores: TVPlatformCores
    let biosSync: PBIOSSyncUseCase
    let playbackHandler: TVRomPlaybackHandling
    let gameReadyCoordinator: TVGameReadyCoordinator
    let localROMRepository: PLocalROMRepository
    let manualRepository: PManualFileRepository
    let localDeviceManager = LocalDeviceManager.shared
    let getLastSyncUseCase: PGetLastSyncUseCase
    let controllerProfilePreference: PControllerProfilePreference = UserDefaultsControllerProfilePreferenceStore()
    let ps1ResolutionPreference: PPS1ResolutionPreference = UserDefaultsPS1ResolutionPreferenceStore()
    let picturePreference: PPicturePreference = UserDefaultsPicturePreferenceStore()
    let rewindPreference: PRewindPreference = UserDefaultsRewindPreferenceStore()
    let speedHotkeysPreference: PSpeedHotkeysPreference = UserDefaultsSpeedHotkeysPreferenceStore()
    let selectButtonPreference: PSelectButtonPreference = UserDefaultsSelectButtonPreferenceStore()
    let controlsHintPreference: PControlsHintPreference = UserDefaultsControlsHintPreferenceStore()
    /// Same store class the iPhone uses: the two apps run on separate
    /// devices, so nothing is actually shared between them, but reusing it
    /// keeps the DualShock preference defined once instead of twice. Off by
    /// default here too for now: with DualShock on, a PS1 game's buttons can
    /// stop responding on a real Apple TV. Switch back to `true` once that is
    /// confirmed fixed on a device.
    let analogSticksPreference: PAnalogSticksPreference = UserDefaultsAnalogSticksPreferenceStore(defaultValue: false)
    /// Also on by default here: it only ever buzzes a controller the current
    /// game actually asked for, there is no ambient haptic to opt out of the
    /// way there is on the iPhone.
    let rumblePreference: PRumblePreference = UserDefaultsRumblePreferenceStore(defaultValue: true)
    let platformVisibilityPreference: PTVPlatformVisibilityPreference = UserDefaultsTVPlatformVisibilityPreferenceStore()
    let recentSearchesStore: PTVRecentSearchesStore = UserDefaultsTVRecentSearchesStore()
    let favoriteStatusStore = TVFavoriteStatusStore()
    let streamingPreferences: PStreamingPreferences
    let streamingCoordinators: StreamingCoordinatorProvider
    let streamingOffer: TVStreamingOffer

    init(
        apiClient: PRommAPIClient? = nil,
        tokenProvider: PTokenProvider? = nil,
        setupRepository: PSetupRepository? = nil,
        deviceAuthService: PDeviceAuthService? = nil,
        sharedSignInRepository: PSharedSignInRepository? = nil,
        playbackHandler: TVRomPlaybackHandling? = nil
    ) {
        let apiClient = apiClient ?? RommAPIClient.shared
        let tokenProvider = tokenProvider ?? TokenProvider()
        let setupRepository = setupRepository ?? SetupRepository()
        let deviceAuthService = deviceAuthService ?? DeviceAuthService()
        let sharedSignInRepository = sharedSignInRepository ?? SharedSignInRepository()
        CloudSaveSyncSettings.shared.enableByDefaultIfUnset()

        self.apiClient = apiClient
        self.tokenProvider = tokenProvider
        self.setupRepository = setupRepository
        self.platformsRepository = PlatformsRepository(apiClient: apiClient)
        self.romsRepository = RomsRepository(apiClient: apiClient, tokenProvider: tokenProvider)
        self.collectionsRepository = CollectionsRepository(apiClient: apiClient)
        self.collectionsCache = FileCollectionsCacheRepository(serverURL: { tokenProvider.getServerURL() })
        self.deviceAuthService = deviceAuthService
        let heartbeatRepository = HeartbeatRepository(apiClient: apiClient)
        self.heartbeatRepository = heartbeatRepository
        self.streamingPreferences = UserDefaultsStreamingPreferencesStore(serverURL: { tokenProvider.getServerURL() })
        let streamingRepository = StreamingSessionRepository(tokenProvider: tokenProvider, heartbeatRepository: heartbeatRepository)
        let streamingAccount = {
            setupRepository.getSetupConfiguration().map { "\($0.username)@\($0.serverURL)" }
        }
        self.streamingCoordinators = StreamingCoordinatorProvider(
            account: streamingAccount,
            make: { StreamingSessionCoordinator(repository: streamingRepository) }
        )
        self.streamingOffer = TVStreamingOffer(
            preferences: streamingPreferences,
            getAvailability: GetStreamingAvailabilityUseCase(
                repository: streamingRepository, heartbeatRepository: heartbeatRepository, account: streamingAccount
            )
        )
        self.platformCores = TVPlatformCores(
            availability: ExperimentalCoreAvailability(
                base: BundledLibretroCoreAvailability(),
                n64Preference: experimentalN64Preference
            ),
            streamingOffer: streamingOffer
        )
        self.saveSetupConfigurationUseCase = SaveSetupConfigurationUseCase(setupRepository: setupRepository)
        self.sharedSignInRepository = sharedSignInRepository
        self.downloadQueueManager = DownloadQueueManager(apiClient: apiClient)
        self.localROMRepository = LocalROMRepository()
        self.manualRepository = ManualFileRepository(apiClient: apiClient, serverURL: { tokenProvider.getServerURL() })
        self.getLastSyncUseCase = GetLastSyncUseCase(store: CloudSaveSyncSettings.shared)
        self.biosSync = BIOSSyncUseCase(apiClient: apiClient, fileSystem: DefaultFileSystemService())
        let cloudSync = TVCloudSaveSyncFactory(apiClient: apiClient)
        self.playbackHandler = playbackHandler ?? TVLibretroPlaybackHandler(
            getDownloadedROM: GetDownloadedROMUseCase(localROMRepository: self.localROMRepository),
            resolveROMFile: ResolveROMFileUseCase(resolver: ROMFileResolver(fileSystem: DefaultFileSystemService())),
            platformCores: platformCores,
            biosSync: biosSync,
            makeCloudSync: cloudSync.make,
            recordLastPlayed: RecordLocalLastPlayedUseCase(localROMRepository: self.localROMRepository),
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
            localROMRepository: self.localROMRepository,
            discPlaylist: DiscPlaylistWriter(fileSystem: DefaultFileSystemService())
        )
        self.gameReadyCoordinator = TVGameReadyCoordinator(
            downloadQueueManager: self.downloadQueueManager,
            playbackHandler: self.playbackHandler
        )
    }

    func makeRomDetailViewModel(rom: Rom) -> TVRomDetailViewModel {
        TVRomDetailViewModel(
            rom: rom,
            getRomDetailsUseCase: makeGetRomDetailsUseCase(),
            getRomVariantsUseCase: makeGetRomVariantsUseCase(),
            downloadQueueManager: downloadQueueManager,
            playbackHandler: playbackHandler,
            gameReadyCoordinator: gameReadyCoordinator,
            toggleRomFavoriteUseCase: makeToggleRomFavoriteUseCase(),
            localROMRepository: localROMRepository,
            favoriteStatusStore: favoriteStatusStore,
            gameDataLoader: makeTVGameDataLoader(),
            getLastSyncUseCase: getLastSyncUseCase,
            collectionMembership: makeTVCollectionMembership(romId: rom.id),
            manualRepository: manualRepository,
            authRepository: AuthRepository(apiClient: apiClient),
            streamingOffer: streamingOffer
        )
    }

    func makeGetContinuePlayingUseCase() -> GetContinuePlayingUseCase {
        GetContinuePlayingUseCase(localROMRepository: localROMRepository, saveStore: LocalSaveStoreRepository())
    }

    func makeGetPlatformsUseCase() -> GetPlatformsUseCase {
        GetPlatformsUseCase(platformsRepository: platformsRepository)
    }

    func makeGetRomsWithFiltersUseCase() -> GetRomsWithFiltersUseCase {
        GetRomsWithFiltersUseCase(romsRepository: romsRepository)
    }

    func makeGetCollectionsUseCase() -> GetCollectionsUseCase {
        GetCollectionsUseCase(collectionsRepository: collectionsRepository)
    }

    func makeGetSmartCollectionsUseCase() -> GetSmartCollectionsUseCase {
        GetSmartCollectionsUseCase(collectionsRepository: collectionsRepository)
    }

    func makeCoverURLResolver() -> CoverURLResolver {
        CoverURLResolver(serverURL: tokenProvider.getServerURL())
    }

    func makeTVCollectionMembership(romId: Int) -> TVCollectionMembership {
        TVCollectionMembership(
            romId: romId,
            getCollectionsUseCase: makeGetCollectionsUseCase(),
            updateCollectionUseCase: UpdateCollectionUseCase(collectionsRepository: collectionsRepository)
        )
    }

    func makeGetRomDetailsUseCase() -> GetRomDetailsUseCase {
        GetRomDetailsUseCase(romsRepository: romsRepository)
    }

    func makeGetRomVariantsUseCase() -> GetRomVariantsUseCase {
        GetRomVariantsUseCase(romsRepository: romsRepository, localROMRepository: localROMRepository)
    }

    func makeGetRecommendationsUseCase() -> GetRecommendationsUseCase {
        GetRecommendationsUseCase(romsRepository: romsRepository)
    }

    func makeSearchRomsUseCase() -> SearchRomsUseCase {
        SearchRomsUseCase(romsRepository: romsRepository)
    }

    /// Fresh each call: cheap, and the detail screen never keeps one across
    /// ROMs.
    func makeTVGameDataLoader() -> TVGameDataLoader {
        let saveStore = LocalSaveStoreRepository()
        let statesRepository = StatesRepository(apiClient: apiClient)
        let savesRepository = SavesRepository(apiClient: apiClient)
        return TVGameDataLoader(
            listStatesUseCase: ListServerStatesUseCase(repository: statesRepository),
            listSavesUseCase: ListServerSavesUseCase(repository: savesRepository),
            stateSyncCoordinator: StateSyncCoordinator(
                saveStore: saveStore,
                listStatesUseCase: ListServerStatesUseCase(repository: statesRepository),
                uploadStateUseCase: UploadStateUseCase(repository: statesRepository),
                updateStateUseCase: UpdateStateUseCase(repository: statesRepository),
                downloadStateUseCase: DownloadStateUseCase(repository: statesRepository)
            ),
            saveStore: saveStore,
            coverURLResolver: CoverURLResolver(serverURL: tokenProvider.getServerURL())
        )
    }

    func makeToggleRomFavoriteUseCase() -> ToggleRomFavoriteUseCase {
        ToggleRomFavoriteUseCase(romsRepository: romsRepository)
    }
}
