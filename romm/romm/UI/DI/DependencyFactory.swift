//
//  DependencyFactory.swift
//  romm
//
//  Created by Ilyas Hallak on 06.08.25.
//

import Foundation

protocol PDependencyFactory {
    // Repositories
    var authRepository: PAuthRepository { get }
    var romsRepository: PRomsRepository { get }
    var platformsRepository: PPlatformsRepository { get }
    var collectionsRepository: PCollectionsRepository { get }
    var setupRepository: PSetupRepository { get }
    var sftpRepository: PSFTPRepository { get }
    var fileSystemRepository: PFileSystemRepository { get }
    var transferHistoryRepository: PTransferHistoryRepository { get }
    var localROMRepository: PLocalROMRepository { get }
    var statsRepository: PStatsRepository { get }
    var heartbeatRepository: PHeartbeatRepository { get }
    var tasksRepository: PTasksRepository { get }
    var scanRepository: PScanRepository { get }
    var romUploadRepository: PRomUploadRepository { get }
    var incomingRomFileRepository: PIncomingRomFileRepository { get }

    // Services
    var sftpKeychainService: PSFTPKeychainService { get }
    var sftpService: PSFTPService { get }
    var sftpConnectionManager: PSFTPConnectionManager { get }
    var apiClient: PRommAPIClient { get }
    var fileValidationService: PFileValidationService { get }
    var tokenProvider: PTokenProvider { get }
    var saveStore: PSaveStore { get }
    var serverData: PServerDataRepository { get }
    
    // Use Cases
    func makeGetCurrentUserUseCase() -> GetCurrentUserUseCase
    func makeRefreshRetroAchievementsUseCase() -> RefreshRetroAchievementsUseCase
    func makeSetRetroAchievementsUsernameUseCase() -> SetRetroAchievementsUsernameUseCase
    func makeGetRomsUseCase() -> GetRomsUseCase
    func makeGetRomsWithFiltersUseCase() -> GetRomsWithFiltersUseCase
    func makeGetRecommendationsUseCase() -> GetRecommendationsUseCase
    func makeGetRomDetailsUseCase() -> GetRomDetailsUseCase
    func makeToggleRomFavoriteUseCase() -> ToggleRomFavoriteUseCase
    func makeCheckRomFavoriteStatusUseCase() -> CheckRomFavoriteStatusUseCase
    func makeUpdateLastPlayedUseCase() -> PUpdateLastPlayedUseCase
    func makeFetchServerLastPlayedUseCase() -> PFetchServerLastPlayedUseCase
    func makeSearchRomsUseCase() -> SearchRomsUseCase
    func makeLoadManualUseCase() -> LoadManualUseCase
    func makeGetPlatformsUseCase() -> GetPlatformsUseCase
    func makeAddPlatformUseCase() -> AddPlatformUseCase
    func makeGetStatsUseCase() -> GetStatsUseCase
    func makeGetLatestLibraryScanUseCase() -> GetLatestLibraryScanUseCase
    func makeStartLibraryScanUseCase() -> StartLibraryScanUseCase
    func makeGetHeartbeatUseCase() -> GetHeartbeatUseCase
    func makeCheckServerVersionUseCase() -> CheckServerVersionUseCase
    func makeClearServerVersionUseCase() -> ClearServerVersionUseCase
    func makeSaveServerVersionUseCase() -> SaveServerVersionUseCase
    func makeGetCollectionsUseCase() -> GetCollectionsUseCase
    func makeGetVirtualCollectionsUseCase() -> GetVirtualCollectionsUseCase
    func makeCreateCollectionUseCase() -> CreateCollectionUseCase
    func makeUpdateCollectionUseCase() -> UpdateCollectionUseCase
    func makeDeleteCollectionUseCase() -> DeleteCollectionUseCase

    // ROM Upload Use Cases
    func makeGetRomUploadAvailabilityUseCase() -> GetRomUploadAvailabilityUseCase
    func makeStageIncomingRomUseCase() -> StageIncomingRomUseCase
    func makeSuggestPlatformForFileUseCase() -> SuggestPlatformForFileUseCase
    func makeDiscardStagedRomUseCase() -> DiscardStagedRomUseCase

    // Setup Use Cases
    func makeSaveSetupConfigurationUseCase() -> PSaveSetupConfigurationUseCase
    func makeGetSetupConfigurationUseCase() -> PGetSetupConfigurationUseCase
    func makeCheckSetupStatusUseCase() -> PCheckSetupStatusUseCase
    func makeClearSetupConfigurationUseCase() -> PClearSetupConfigurationUseCase
    func makeGetServerConnectionUseCase() -> PGetServerConnectionUseCase
    func makeSaveAlternativeServerURLUseCase() -> PSaveAlternativeServerURLUseCase
    func makeResolveServerEndpointUseCase() -> PResolveServerEndpointUseCase
    
    // SFTP Use Cases
    func makeGetAllConnectionsUseCase() -> GetAllConnectionsUseCase
    func makeListDirectoryUseCase() -> ListDirectoryUseCase
    func makeUploadFileUseCase() -> UploadFileUseCase
    func makeTestConnectionUseCase() -> TestConnectionUseCase
    func makeSaveConnectionUseCase() -> SaveConnectionUseCase
    func makeDeleteConnectionUseCase() -> DeleteConnectionUseCase
    func makeManageDefaultConnectionUseCase() -> ManageDefaultConnectionUseCase
    func makeManageFavoriteDirectoriesUseCase() -> ManageFavoriteDirectoriesUseCase
    func makeCreateSFTPDirectoryUseCase() -> CreateSFTPDirectoryUseCase
    func makeCheckConnectionStatusUseCase() -> CheckConnectionStatusUseCase
    func makeClearConnectionCacheUseCase() -> ClearConnectionCacheUseCase
    func makeGetCredentialsUseCase() -> GetCredentialsUseCase

    // Transfer History Use Cases
    func makeSaveTransferHistoryUseCase() -> SaveTransferHistoryUseCase
    func makeGetTransferHistoryUseCase() -> GetTransferHistoryUseCase
    func makeGetTransferHistoryGroupedByPlatformUseCase() -> GetTransferHistoryGroupedByPlatformUseCase
    func makeClearTransferHistoryUseCase() -> ClearTransferHistoryUseCase
    
    // UI Use Cases
    func makeGetViewModeUseCase() -> PGetViewModeUseCase
    func makeSaveViewModeUseCase() -> PSaveViewModeUseCase
    func makeGetGroupRomsUseCase() -> PGetGroupRomsUseCase
    func makeSaveGroupRomsUseCase() -> PSaveGroupRomsUseCase
    func makeGetDownloadSortOptionUseCase() -> PGetDownloadSortOptionUseCase
    func makeSaveDownloadSortOptionUseCase() -> PSaveDownloadSortOptionUseCase

    // Save/State Sync Use Cases
    func makeListServerSavesUseCase() -> PListServerSavesUseCase
    func makeListServerStatesUseCase() -> PListServerStatesUseCase
    func makeDownloadSaveUseCase() -> PDownloadSaveUseCase
    func makeDownloadStateUseCase() -> PDownloadStateUseCase
    func makeUploadSaveUseCase() -> PUploadSaveUseCase
    func makeUpdateSaveUseCase() -> PUpdateSaveUseCase
    func makeUploadStateUseCase() -> PUploadStateUseCase
    func makeUpdateStateUseCase() -> PUpdateStateUseCase
    func makeConfirmSaveDownloadUseCase() -> PConfirmSaveDownloadUseCase
    func makeCompleteSyncSessionUseCase() -> PCompleteSyncSessionUseCase
    func makeRecordSyncUseCase() -> PRecordSyncUseCase
    func makeGetLastSyncUseCase() -> PGetLastSyncUseCase
    func makeGetLocalDataSummaryUseCase() -> PGetLocalDataSummaryUseCase
    func makeDeleteLocalGameDataUseCase() -> PDeleteLocalGameDataUseCase
    func makeRecordSaveSyncRunUseCase() -> PRecordSaveSyncRunUseCase
    func makeGetLastSaveSyncRunUseCase() -> PGetLastSaveSyncRunUseCase
    func makeFindStateChannelUseCase() -> PFindStateChannelUseCase
    func makePushSnapshotUseCase() -> PPushSnapshotUseCase

    // Local ROM Use Cases
    func makeGetROMShareFilesUseCase() -> PGetROMShareFilesUseCase
    func makeRecordLocalLastPlayedUseCase() -> PRecordLocalLastPlayedUseCase

    // Changelog / Update Check
    var appUpdateRepository: PAppUpdateRepository { get }
    func makeAppUpdateUseCase() -> PAppUpdateUseCase
    /// Shared across the Home banner, the Settings row and the changelog sheet,
    /// so all three read the same state.
    var appUpdateStore: AppUpdateStore { get }

    // Emulator Use Cases
    func makeCheckEmulatorSupportUseCase() -> PCheckEmulatorSupportUseCase
    func makeLaunchEmulatorUseCase() -> PLaunchEmulatorUseCase
    func makeGetDownloadedROMUseCase() -> PGetDownloadedROMUseCase
    #if !APP_STORE
    func makeResolveROMFileUseCase() -> PResolveROMFileUseCase
    func makeFindROMsByFileStemUseCase() -> PFindROMsByFileStemUseCase
    #endif
    func makeResolveExternalGameIdentifierUseCase() -> PResolveExternalGameIdentifierUseCase
    #if !APP_STORE
    func makeEmulatorSaveStatesUseCase() -> PEmulatorSaveStatesUseCase
    #endif
    func makeActivateServerDataUseCase() -> PActivateServerDataUseCase
    func makeMatchLocalGamesUseCase() -> PMatchLocalGamesUseCase
    func makeAssignLocalGameUseCase() -> PAssignLocalGameUseCase
    func makeSyncPreviewUseCase() -> PSyncPreviewUseCase
    func makeScanExternalSavesUseCase() -> PScanExternalSavesUseCase
    var externalSaveFolderStore: PExternalSaveFolderStore { get }
    var externalEmulatorSetupStore: PExternalEmulatorSetupStore { get }
    #if !APP_STORE
    func makeBIOSSyncUseCase() -> PBIOSSyncUseCase
    @MainActor func makeCloudSaveSyncService(romId: Int, emulator: String, batteryFileName: String, platformSlug: String?) -> CloudSaveSyncService
    #endif
    @MainActor func makeSaveSyncRunner() -> PSaveSyncRunner
    @MainActor func makeExternalSaveUploader() -> PExternalSaveUploader
    func makeWaitingExternalSaveStore() -> PWaitingExternalSaveStore
    var externalSaveOwnerStore: PExternalSaveOwnerStore { get }
    #if !APP_STORE
    @MainActor func makeLibretroEmulatorViewModel(rom: Rom, core: LibretroCore) -> LibretroEmulatorViewModel
    @MainActor func makeGetWebPlayerStorageUseCase() -> PGetWebPlayerStorageUseCase
    #endif

    // Emulator Engine
    var enginePreference: PEmulatorEnginePreference { get }
    #if !APP_STORE
    var libretroAspectRatioPreference: PLibretroAspectRatioPreference { get }
    var emulatorScreenPositionPreference: PEmulatorScreenPositionPreference { get }
    var emulatorMenuShortcutPreference: PEmulatorMenuShortcutPreference { get }
    var gamepadFaceButtonPreference: PGamepadFaceButtonPreference { get }
    var analogSticksPreference: PAnalogSticksPreference { get }
    var rumblePreference: PRumblePreference { get }
    var emulatorBezelPreference: PEmulatorBezelPreference { get }
    var externalDisplayPreference: PExternalDisplayPreference { get }
    var externalDisplayDiagnostics: PExternalDisplayDiagnostics { get }
    var screenBrightness: PScreenBrightness { get }
    #endif

    func makePlatformEngineSupport() -> PPlatformEngineSupport
    #if !APP_STORE
    func makeControllerSkinsUseCase() -> PControllerSkinsUseCase
    #endif

    // External emulator apps
    var playTargetPreference: PPlayTargetPreference { get }
    var externalEmulatorHandoffStore: PExternalEmulatorHandoffStore { get }
    var externalAppLauncher: PExternalAppLauncher { get }

    // SFTP ViewModels
    @MainActor func makeSFTPDevicesViewModel() -> SFTPDevicesViewModel
    @MainActor func makeSFTPDirectoryBrowserViewModel(connection: SFTPConnection) -> SFTPDirectoryBrowserViewModel
    @MainActor func makeSFTPUploadViewModel(rom: Rom, autoStartLocalDownload: Bool) -> SFTPUploadViewModel
    @MainActor func makeAddEditSFTPDeviceViewModel(connection: SFTPConnection?) -> AddEditSFTPDeviceViewModel

    // Local ROM ViewModels
    @MainActor func makeSyncSaveViewModel(rom: DownloadedROM) -> SyncSaveViewModel
    @MainActor func makeShareROMViewModel() -> ShareROMViewModel

    // Battery conflict resolution
    @MainActor func makeBatteryConflictResolver() -> PBatteryConflictResolver
    @MainActor func makeBatteryConflictViewModel(romId: Int, saveId: Int, onResolved: @escaping () async -> Void) -> BatteryConflictViewModel
}

class DefaultDependencyFactory: PDependencyFactory {
    func makeSFTPDevicesViewModel() -> SFTPDevicesViewModel {
        SFTPDevicesViewModel()
    }
    
    // Its state is main actor isolated, so the class is Sendable and the
    // singleton can serve as a default argument in nonisolated contexts.
    nonisolated static let shared = DefaultDependencyFactory()
    
    // MARK: - Repositories (Singletons)
    
    lazy var authRepository: PAuthRepository = AuthRepository(apiClient: apiClient)
    lazy var romsRepository: PRomsRepository = RomsRepository(apiClient: apiClient, tokenProvider: tokenProvider)
    lazy var platformsRepository: PPlatformsRepository = PlatformsRepository(apiClient: apiClient)
    lazy var collectionsRepository: PCollectionsRepository = CollectionsRepository(apiClient: apiClient)
    lazy var setupRepository: PSetupRepository = SetupRepository()
    lazy var fileSystemRepository: PFileSystemRepository = FileSystemRepository()
    lazy var transferHistoryRepository: PTransferHistoryRepository = TransferHistoryRepository()
    lazy var localROMRepository: PLocalROMRepository = LocalROMRepository()
    lazy var statsRepository: PStatsRepository = StatsRepository(apiClient: apiClient)
    lazy var heartbeatRepository: PHeartbeatRepository = HeartbeatRepository(apiClient: apiClient)
    lazy var tasksRepository: PTasksRepository = TasksRepository(apiClient: apiClient)
    lazy var scanRepository: PScanRepository = ScanRepository(apiClient: apiClient)
    lazy var romUploadRepository: PRomUploadRepository = RomUploadRepository(
        apiClient: apiClient,
        tokenProvider: tokenProvider,
        heartbeat: heartbeatRepository,
        authRepository: authRepository
    )
    lazy var incomingRomFileRepository: PIncomingRomFileRepository = IncomingRomFileRepository()
    lazy var manualRepository: PManualRepository = ManualRepository(apiClient: apiClient)
    lazy var serverEndpointRepository: PServerEndpointRepository = ServerEndpointRepository()
    
    // MARK: - Services (Singletons)
    
    lazy var fileValidationService: PFileValidationService = FileValidationService()
    
    // MARK: - SFTP Services (Singletons)
    
    lazy var sftpKeychainService: PSFTPKeychainService = SFTPKeychainService()
    lazy var sftpRepository: PSFTPRepository = SFTPRepository(keychainService: sftpKeychainService)
    lazy var sftpService: PSFTPService = SFTPService(
        repository: sftpRepository,
        makeClient: { MFTSFTPClient(endpoint: $0) }
    )
    lazy var sftpConnectionManager: PSFTPConnectionManager = {
        let manager = SFTPConnectionManager.shared
        manager.configure(with: sftpService)
        return manager
    }()
    lazy var apiClient: PRommAPIClient = RommAPIClient.shared
    lazy var tokenProvider: PTokenProvider = TokenProvider()

    private init() {}
    
    // MARK: - Auth Use Cases
    
    func makeGetCurrentUserUseCase() -> GetCurrentUserUseCase {
        GetCurrentUserUseCase(authRepository: authRepository)
    }

    func makeRefreshRetroAchievementsUseCase() -> RefreshRetroAchievementsUseCase {
        RefreshRetroAchievementsUseCase(authRepository: authRepository)
    }

    func makeSetRetroAchievementsUsernameUseCase() -> SetRetroAchievementsUsernameUseCase {
        SetRetroAchievementsUsernameUseCase(authRepository: authRepository)
    }

    // MARK: - ROM Use Cases
    
    func makeGetRomsUseCase() -> GetRomsUseCase {
        GetRomsUseCase(romsRepository: romsRepository)
    }
    
    func makeGetRomsWithFiltersUseCase() -> GetRomsWithFiltersUseCase {
        GetRomsWithFiltersUseCase(romsRepository: romsRepository)
    }

    func makeGetRecommendationsUseCase() -> GetRecommendationsUseCase {
        GetRecommendationsUseCase(romsRepository: romsRepository)
    }

    func makeGetRomDetailsUseCase() -> GetRomDetailsUseCase {
        GetRomDetailsUseCase(romsRepository: romsRepository)
    }
    
    func makeToggleRomFavoriteUseCase() -> ToggleRomFavoriteUseCase {
        ToggleRomFavoriteUseCase(romsRepository: romsRepository)
    }
    
    func makeCheckRomFavoriteStatusUseCase() -> CheckRomFavoriteStatusUseCase {
        CheckRomFavoriteStatusUseCase(romsRepository: romsRepository)
    }

    func makeUpdateLastPlayedUseCase() -> PUpdateLastPlayedUseCase {
        UpdateLastPlayedUseCase(romsRepository: romsRepository)
    }

    func makeFetchServerLastPlayedUseCase() -> PFetchServerLastPlayedUseCase {
        FetchServerLastPlayedUseCase(romsRepository: romsRepository)
    }

    func makeSearchRomsUseCase() -> SearchRomsUseCase {
        SearchRomsUseCase(romsRepository: romsRepository)
    }
    
    func makeLoadManualUseCase() -> LoadManualUseCase {
        LoadManualUseCase(manualRepository: manualRepository)
    }
    
    // MARK: - Platform Use Cases
    
    func makeGetPlatformsUseCase() -> GetPlatformsUseCase {
        GetPlatformsUseCase(platformsRepository: platformsRepository)
    }
    
    func makeAddPlatformUseCase() -> AddPlatformUseCase {
        AddPlatformUseCase(platformsRepository: platformsRepository)
    }

    // MARK: - Stats Use Cases

    func makeGetStatsUseCase() -> GetStatsUseCase {
        GetStatsUseCase(statsRepository: statsRepository)
    }

    func makeGetLatestLibraryScanUseCase() -> GetLatestLibraryScanUseCase {
        GetLatestLibraryScanUseCase(tasksRepository: tasksRepository)
    }

    func makeStartLibraryScanUseCase() -> StartLibraryScanUseCase {
        StartLibraryScanUseCase(scanRepository: scanRepository)
    }

    func makeGetHeartbeatUseCase() -> GetHeartbeatUseCase {
        GetHeartbeatUseCase(heartbeatRepository: heartbeatRepository)
    }

    func makeCheckServerVersionUseCase() -> CheckServerVersionUseCase {
        CheckServerVersionUseCase(heartbeatRepository: heartbeatRepository)
    }

    func makeClearServerVersionUseCase() -> ClearServerVersionUseCase {
        ClearServerVersionUseCase(heartbeatRepository: heartbeatRepository)
    }

    func makeSaveServerVersionUseCase() -> SaveServerVersionUseCase {
        SaveServerVersionUseCase(heartbeatRepository: heartbeatRepository)
    }

    // MARK: - Collection Use Cases
    
    func makeGetCollectionsUseCase() -> GetCollectionsUseCase {
        GetCollectionsUseCase(collectionsRepository: collectionsRepository)
    }
    
    func makeGetVirtualCollectionsUseCase() -> GetVirtualCollectionsUseCase {
        GetVirtualCollectionsUseCase(collectionsRepository: collectionsRepository)
    }
    
    func makeCreateCollectionUseCase() -> CreateCollectionUseCase {
        CreateCollectionUseCase(collectionsRepository: collectionsRepository)
    }
    
    func makeUpdateCollectionUseCase() -> UpdateCollectionUseCase {
        UpdateCollectionUseCase(collectionsRepository: collectionsRepository)
    }
    
    func makeDeleteCollectionUseCase() -> DeleteCollectionUseCase {
        DeleteCollectionUseCase(collectionsRepository: collectionsRepository)
    }

    // MARK: - ROM Upload

    func makeGetRomUploadAvailabilityUseCase() -> GetRomUploadAvailabilityUseCase {
        GetRomUploadAvailabilityUseCase(repository: romUploadRepository)
    }

    func makeStageIncomingRomUseCase() -> StageIncomingRomUseCase {
        StageIncomingRomUseCase(repository: incomingRomFileRepository)
    }

    func makeSuggestPlatformForFileUseCase() -> SuggestPlatformForFileUseCase {
        SuggestPlatformForFileUseCase()
    }

    func makeDiscardStagedRomUseCase() -> DiscardStagedRomUseCase {
        DiscardStagedRomUseCase(repository: incomingRomFileRepository)
    }

    // MARK: - Setup Use Cases
    
    func makeSaveSetupConfigurationUseCase() -> PSaveSetupConfigurationUseCase {
        SaveSetupConfigurationUseCase(
            setupRepository: setupRepository
        )
    }
    
    func makeGetSetupConfigurationUseCase() -> PGetSetupConfigurationUseCase {
        GetSetupConfigurationUseCase(setupRepository: setupRepository)
    }
    
    func makeCheckSetupStatusUseCase() -> PCheckSetupStatusUseCase {
        CheckSetupStatusUseCase(setupRepository: setupRepository)
    }
    
    func makeClearSetupConfigurationUseCase() -> PClearSetupConfigurationUseCase {
        ClearSetupConfigurationUseCase(
            setupRepository: setupRepository,
            configurationService: DefaultConfigurationService.shared
        )
    }

    func makeGetServerConnectionUseCase() -> PGetServerConnectionUseCase {
        GetServerConnectionUseCase(setupRepository: setupRepository, endpointRepository: serverEndpointRepository)
    }

    func makeSaveAlternativeServerURLUseCase() -> PSaveAlternativeServerURLUseCase {
        SaveAlternativeServerURLUseCase(setupRepository: setupRepository)
    }

    func makeResolveServerEndpointUseCase() -> PResolveServerEndpointUseCase {
        ResolveServerEndpointUseCase(setupRepository: setupRepository, endpointRepository: serverEndpointRepository)
    }
    
    // MARK: - SFTP Use Cases
    
    func makeGetAllConnectionsUseCase() -> GetAllConnectionsUseCase {
        GetAllConnectionsUseCase(repository: sftpRepository)
    }
    
    func makeListDirectoryUseCase() -> ListDirectoryUseCase {
        ListDirectoryUseCase(connectionManager: sftpConnectionManager)
    }
    
    func makeUploadFileUseCase() -> UploadFileUseCase {
        UploadFileUseCase(connectionManager: sftpConnectionManager)
    }
    
    func makeTestConnectionUseCase() -> TestConnectionUseCase {
        TestConnectionUseCase(connectionManager: sftpConnectionManager)
    }
    
    func makeSaveConnectionUseCase() -> SaveConnectionUseCase {
        SaveConnectionUseCase(repository: sftpRepository)
    }
    
    func makeDeleteConnectionUseCase() -> DeleteConnectionUseCase {
        DeleteConnectionUseCase(repository: sftpRepository)
    }
    
    func makeManageDefaultConnectionUseCase() -> ManageDefaultConnectionUseCase {
        ManageDefaultConnectionUseCase(repository: sftpRepository)
    }
    
    func makeManageFavoriteDirectoriesUseCase() -> ManageFavoriteDirectoriesUseCase {
        ManageFavoriteDirectoriesUseCase(repository: sftpRepository)
    }
    
    func makeCreateSFTPDirectoryUseCase() -> CreateSFTPDirectoryUseCase {
        CreateSFTPDirectoryUseCase(connectionManager: sftpConnectionManager)
    }
    
    func makeCheckConnectionStatusUseCase() -> CheckConnectionStatusUseCase {
        CheckConnectionStatusUseCase(connectionManager: sftpConnectionManager)
    }
    
    func makeClearConnectionCacheUseCase() -> ClearConnectionCacheUseCase {
        ClearConnectionCacheUseCase(connectionManager: sftpConnectionManager)
    }
    
    func makeGetCredentialsUseCase() -> GetCredentialsUseCase {
        GetCredentialsUseCase(repository: sftpRepository)
    }

    // MARK: - Transfer History Use Cases

    func makeSaveTransferHistoryUseCase() -> SaveTransferHistoryUseCase {
        SaveTransferHistoryUseCase(repository: transferHistoryRepository)
    }

    func makeGetTransferHistoryUseCase() -> GetTransferHistoryUseCase {
        GetTransferHistoryUseCase(repository: transferHistoryRepository)
    }

    func makeGetTransferHistoryGroupedByPlatformUseCase() -> GetTransferHistoryGroupedByPlatformUseCase {
        GetTransferHistoryGroupedByPlatformUseCase(repository: transferHistoryRepository)
    }

    func makeClearTransferHistoryUseCase() -> ClearTransferHistoryUseCase {
        ClearTransferHistoryUseCase(repository: transferHistoryRepository)
    }

    // MARK: - UI Use Cases

    func makeGetViewModeUseCase() -> PGetViewModeUseCase {
        GetViewModeUseCase(repository: viewModePreferenceRepository)
    }

    func makeSaveViewModeUseCase() -> PSaveViewModeUseCase {
        SaveViewModeUseCase(repository: viewModePreferenceRepository)
    }

    func makeGetGroupRomsUseCase() -> PGetGroupRomsUseCase {
        GetGroupRomsUseCase()
    }

    func makeSaveGroupRomsUseCase() -> PSaveGroupRomsUseCase {
        SaveGroupRomsUseCase()
    }

    lazy var downloadSortPreferenceRepository: PDownloadSortPreferenceRepository = UserDefaultsDownloadSortPreferenceStore()

    func makeGetDownloadSortOptionUseCase() -> PGetDownloadSortOptionUseCase {
        GetDownloadSortOptionUseCase(repository: downloadSortPreferenceRepository)
    }

    func makeSaveDownloadSortOptionUseCase() -> PSaveDownloadSortOptionUseCase {
        SaveDownloadSortOptionUseCase(repository: downloadSortPreferenceRepository)
    }

    // MARK: - Changelog / Update Check

    lazy var appUpdateRepository: PAppUpdateRepository = AppUpdateRepository()
    private lazy var appUpdateStateStore: PAppUpdateStateStore = UserDefaultsAppUpdateStateStore()

    func makeAppUpdateUseCase() -> PAppUpdateUseCase {
        AppUpdateUseCase(repository: appUpdateRepository, stateStore: appUpdateStateStore)
    }

    lazy var appUpdateStore: AppUpdateStore = AppUpdateStore(useCase: makeAppUpdateUseCase())

    // MARK: - Emulator Use Cases

    func makeCheckEmulatorSupportUseCase() -> PCheckEmulatorSupportUseCase {
        CheckEmulatorSupportUseCase()
    }

    lazy var enginePreference: PEmulatorEnginePreference = UserDefaultsEmulatorEnginePreferenceStore()
    #if !APP_STORE
    lazy var libretroAspectRatioPreference: PLibretroAspectRatioPreference = UserDefaultsLibretroAspectRatioPreferenceStore()
    lazy var emulatorScreenPositionPreference: PEmulatorScreenPositionPreference = UserDefaultsEmulatorScreenPositionPreferenceStore()
    lazy var emulatorMenuShortcutPreference: PEmulatorMenuShortcutPreference = UserDefaultsEmulatorMenuShortcutPreferenceStore()
    lazy var gamepadFaceButtonPreference: PGamepadFaceButtonPreference = UserDefaultsGamepadFaceButtonPreferenceStore()
    lazy var analogSticksPreference: PAnalogSticksPreference = UserDefaultsAnalogSticksPreferenceStore()
    lazy var rumblePreference: PRumblePreference = UserDefaultsRumblePreferenceStore()
    lazy var emulatorBezelPreference: PEmulatorBezelPreference = UserDefaultsEmulatorBezelPreferenceStore()
    lazy var externalDisplayPreference: PExternalDisplayPreference = UserDefaultsExternalDisplayPreferenceStore()
    lazy var externalDisplayDiagnostics: PExternalDisplayDiagnostics = ExternalDisplayDiagnostics()
    lazy var screenBrightness: PScreenBrightness = UIScreenBrightness()
    #endif

    // MARK: - External Emulator Apps

    lazy var playTargetPreference: PPlayTargetPreference = UserDefaultsPlayTargetPreferenceStore()
    lazy var externalEmulatorHandoffStore: PExternalEmulatorHandoffStore = UserDefaultsExternalEmulatorHandoffStore()
    lazy var externalAppLauncher: PExternalAppLauncher = UIExternalAppLauncher()

    // MARK: - Controller Skins

    // No screen to pick one from and nothing left that reads a .deltaskin file,
    // so the whole subsystem is unreachable once Play only hands ROMs to another app.
    #if !APP_STORE
    private lazy var controllerSkinInspector: PControllerSkinInspector = DeltaControllerSkinInspector()
    private lazy var controllerSkinRepository: PControllerSkinRepository = ControllerSkinRepository(inspector: controllerSkinInspector)
    private lazy var controllerSkinDownloader: PControllerSkinDownloader = ControllerSkinDownloadService()
    private lazy var controllerSkinPreference: PControllerSkinPreference = UserDefaultsControllerSkinPreferenceStore()
    private lazy var controllerSkinLinkParser: PControllerSkinLinkParser = HTMLControllerSkinLinkParser()

    func makeControllerSkinsUseCase() -> PControllerSkinsUseCase {
        ControllerSkinsUseCase(
            repository: controllerSkinRepository,
            preference: controllerSkinPreference,
            downloader: controllerSkinDownloader,
            linkParser: controllerSkinLinkParser
        )
    }
    #endif

    func makePlatformEngineSupport() -> PPlatformEngineSupport {
        PlatformEngineSupport()
    }

    func makeLaunchEmulatorUseCase() -> PLaunchEmulatorUseCase {
        LaunchEmulatorUseCase(
            tokenProvider: tokenProvider,
            checkEmulatorSupport: makeCheckEmulatorSupportUseCase(),
            enginePreference: enginePreference,
            platformSupport: makePlatformEngineSupport()
        )
    }

    let serverData: PServerDataRepository = ServerDataRepository.shared
    lazy var saveStore: PSaveStore = LocalSaveStoreRepository()
    lazy var cloudSaveSyncStore: PCloudSaveSyncStore = CloudSaveSyncSettings.shared
    lazy var saveSyncOutcomeStore: PSaveSyncOutcomeStore = CloudSaveSyncSettings.shared
    lazy var savesRepository: PSavesRepository = SavesRepository(apiClient: apiClient)
    lazy var statesRepository: PStatesRepository = StatesRepository(apiClient: apiClient)
    lazy var snapshotsRepository: PSnapshotsRepository = SnapshotsRepository(apiClient: apiClient)
    lazy var fileSystemService: PFileSystemService = DefaultFileSystemService()
    lazy var viewModePreferenceRepository: PViewModePreferenceRepository = UserDefaultsViewModePreferenceStore()
    lazy var syncDeviceRepository: PSyncDeviceRepository = SyncDeviceRepository(
        apiClient: apiClient,
        heartbeat: heartbeatRepository,
        serverData: serverData
    )

    func makeGetDownloadedROMUseCase() -> PGetDownloadedROMUseCase {
        GetDownloadedROMUseCase(localROMRepository: localROMRepository)
    }

    #if !APP_STORE
    func makeFindROMsByFileStemUseCase() -> PFindROMsByFileStemUseCase {
        FindROMsByFileStemUseCase(localROMRepository: localROMRepository)
    }

    func makeResolveROMFileUseCase() -> PResolveROMFileUseCase {
        ResolveROMFileUseCase(resolver: ROMFileResolver(fileSystem: fileSystemService))
    }
    #endif

    func makeResolveExternalGameIdentifierUseCase() -> PResolveExternalGameIdentifierUseCase {
        ResolveExternalGameIdentifierUseCase(resolver: ROMFileResolver(fileSystem: fileSystemService))
    }

    #if !APP_STORE
    func makeEmulatorSaveStatesUseCase() -> PEmulatorSaveStatesUseCase {
        EmulatorSaveStatesUseCase(saveStore: saveStore)
    }
    #endif

    func makeActivateServerDataUseCase() -> PActivateServerDataUseCase {
        ActivateServerDataUseCase(
            setupRepository: setupRepository, authRepository: authRepository, apiClient: apiClient,
            serverData: serverData, downloads: DownloadQueueManager.shared
        )
    }

    func makeMatchLocalGamesUseCase() -> PMatchLocalGamesUseCase {
        MatchLocalGamesUseCase(
            localROMRepository: localROMRepository, romsRepository: romsRepository, serverData: serverData
        )
    }

    func makeAssignLocalGameUseCase() -> PAssignLocalGameUseCase {
        AssignLocalGameUseCase(
            localROMRepository: localROMRepository, romsRepository: romsRepository, serverData: serverData
        )
    }

    func makeSyncPreviewUseCase() -> PSyncPreviewUseCase {
        SyncPreviewUseCase(
            saveStore: saveStore,
            syncDevice: syncDeviceRepository,
            apiClient: apiClient,
            tokenProvider: tokenProvider,
            serverData: serverData
        )
    }

    lazy var externalSaveFolderStore: PExternalSaveFolderStore = UserDefaultsExternalSaveFolderStore()
    lazy var externalEmulatorSetupStore: PExternalEmulatorSetupStore = UserDefaultsExternalEmulatorSetupStore()

    private lazy var externalSaveFileRepository: PExternalSaveFileRepository =
        ExternalSaveFileRepository(folderStore: externalSaveFolderStore)

    func makeScanExternalSavesUseCase() -> PScanExternalSavesUseCase {
        ScanExternalSavesUseCase(
            saveFiles: externalSaveFileRepository,
            localROMs: localROMRepository,
            handoffStore: externalEmulatorHandoffStore
        )
    }

    #if !APP_STORE
    func makeBIOSSyncUseCase() -> PBIOSSyncUseCase {
        BIOSSyncUseCase(apiClient: apiClient, fileSystem: fileSystemService)
    }

    @MainActor func makeCloudSaveSyncService(romId: Int, emulator: String, batteryFileName: String, platformSlug: String?) -> CloudSaveSyncService {
        let sync = makeSyncAccess()
        return CloudSaveSyncService(
            config: .init(romId: romId, emulator: emulator, batteryFileName: batteryFileName, platformSlug: platformSlug),
            saveStore: sync.saveStore,
            listSavesUseCase: ListServerSavesUseCase(repository: savesRepository),
            uploadSaveUseCase: UploadSaveUseCase(repository: savesRepository),
            updateSaveUseCase: UpdateSaveUseCase(repository: savesRepository),
            downloadSaveUseCase: DownloadSaveUseCase(repository: savesRepository),
            confirmSaveDownloadUseCase: ConfirmSaveDownloadUseCase(repository: savesRepository),
            listStatesUseCase: ListServerStatesUseCase(repository: statesRepository),
            uploadStateUseCase: UploadStateUseCase(repository: statesRepository),
            updateStateUseCase: UpdateStateUseCase(repository: statesRepository),
            downloadStateUseCase: DownloadStateUseCase(repository: statesRepository),
            stateSyncCoordinator: makeStateSyncCoordinator(saveStore: sync.saveStore),
            recordRunUseCase: makeRecordSaveSyncRunUseCase(),
            apiClient: apiClient,
            syncDevice: syncDeviceRepository,
            serverData: sync.serverData,
            matchLocalGamesUseCase: makeMatchLocalGamesUseCase()
        )
    }
    #endif

    @MainActor func makeSaveSyncRunner() -> PSaveSyncRunner {
        let sync = makeSyncAccess()
        return SaveSyncRunner(
            saveStore: sync.saveStore,
            uploadSaveUseCase: makeUploadSaveUseCase(),
            downloadSaveUseCase: makeDownloadSaveUseCase(),
            confirmSaveDownloadUseCase: makeConfirmSaveDownloadUseCase(),
            listServerStatesUseCase: makeListServerStatesUseCase(),
            uploadStateUseCase: makeUploadStateUseCase(),
            updateStateUseCase: makeUpdateStateUseCase(),
            downloadStateUseCase: makeDownloadStateUseCase(),
            stateSyncCoordinator: makeStateSyncCoordinator(saveStore: sync.saveStore),
            completeSyncSessionUseCase: makeCompleteSyncSessionUseCase(),
            externalSaveUploader: makeExternalSaveUploader(for: sync),
            recordRunUseCase: makeRecordSaveSyncRunUseCase(),
            getDownloadedROMUseCase: makeGetDownloadedROMUseCase(),
            serverData: sync.serverData
        )
    }

    @MainActor func makeExternalSaveUploader() -> PExternalSaveUploader {
        makeExternalSaveUploader(for: makeSyncAccess())
    }

    @MainActor private func makeExternalSaveUploader(
        for sync: (serverData: PServerDataScope, saveStore: PSaveStore)
    ) -> PExternalSaveUploader {
        ExternalSaveUploader(
            folders: externalSaveFolderStore,
            owners: externalSaveOwnerStore,
            waitingSaves: makeWaitingExternalSaveStore(for: sync),
            saveStore: sync.saveStore,
            listServerSaves: makeListServerSavesUseCase(),
            uploadSave: makeUploadSaveUseCase(),
            recordRun: makeRecordSaveSyncRunUseCase(),
            syncDevice: syncDeviceRepository,
            serverData: sync.serverData
        )
    }

    lazy var externalSaveOwnerStore: PExternalSaveOwnerStore = UserDefaultsExternalSaveOwnerStore(serverData: serverData)

    func makeWaitingExternalSaveStore() -> PWaitingExternalSaveStore {
        makeWaitingExternalSaveStore(for: makeSyncAccess())
    }

    private func makeWaitingExternalSaveStore(
        for sync: (serverData: PServerDataScope, saveStore: PSaveStore)
    ) -> PWaitingExternalSaveStore {
        WaitingExternalSaveRepository(
            rootDirectory: SaveStorePaths.defaultRootDirectory(), saveStore: sync.saveStore, serverData: sync.serverData
        )
    }

    /// What one sync works with. It stops being usable once the account
    /// changes.
    private func makeSyncAccess() -> (serverData: PServerDataScope, saveStore: PSaveStore) {
        let scope = SyncServerScope(serverData)
        return (scope, LocalSaveStoreRepository(rootDirectory: SaveStorePaths.defaultRootDirectory(), serverData: scope))
    }

    /// Snapshots on RomM 5.5 and newer, the legacy states API below.
    private func makeStateSyncCoordinator(saveStore: PSaveStore) -> PStateSyncCoordinator {
        let legacy = StateSyncCoordinator(
            saveStore: saveStore,
            listStatesUseCase: makeListServerStatesUseCase(),
            uploadStateUseCase: makeUploadStateUseCase(),
            updateStateUseCase: makeUpdateStateUseCase(),
            downloadStateUseCase: makeDownloadStateUseCase()
        )
        let snapshots = SnapshotStateSyncCoordinator(
            saveStore: saveStore,
            syncDevice: syncDeviceRepository,
            findChannelUseCase: makeFindStateChannelUseCase(),
            pushSnapshotUseCase: makePushSnapshotUseCase(),
            downloadStateUseCase: makeDownloadStateUseCase()
        )
        return VersionGatedStateSyncCoordinator(legacy: legacy, snapshots: snapshots, syncDevice: syncDeviceRepository)
    }

    func makeRecordSaveSyncRunUseCase() -> PRecordSaveSyncRunUseCase {
        RecordSaveSyncRunUseCase(store: saveSyncOutcomeStore)
    }

    func makeGetLastSaveSyncRunUseCase() -> PGetLastSaveSyncRunUseCase {
        GetLastSaveSyncRunUseCase(store: saveSyncOutcomeStore)
    }

    func makeFindStateChannelUseCase() -> PFindStateChannelUseCase {
        FindStateChannelUseCase(apiClient: apiClient, snapshotsRepository: snapshotsRepository)
    }

    func makePushSnapshotUseCase() -> PPushSnapshotUseCase {
        PushSnapshotUseCase(repository: snapshotsRepository)
    }

    // MARK: - Save/State Sync Use Cases

    func makeListServerSavesUseCase() -> PListServerSavesUseCase {
        ListServerSavesUseCase(repository: savesRepository)
    }

    func makeListServerStatesUseCase() -> PListServerStatesUseCase {
        ListServerStatesUseCase(repository: statesRepository)
    }

    func makeDownloadSaveUseCase() -> PDownloadSaveUseCase {
        DownloadSaveUseCase(repository: savesRepository)
    }

    func makeDownloadStateUseCase() -> PDownloadStateUseCase {
        DownloadStateUseCase(repository: statesRepository)
    }

    func makeUploadSaveUseCase() -> PUploadSaveUseCase {
        UploadSaveUseCase(repository: savesRepository)
    }

    func makeUpdateSaveUseCase() -> PUpdateSaveUseCase {
        UpdateSaveUseCase(repository: savesRepository)
    }

    func makeUploadStateUseCase() -> PUploadStateUseCase {
        UploadStateUseCase(repository: statesRepository)
    }

    func makeUpdateStateUseCase() -> PUpdateStateUseCase {
        UpdateStateUseCase(repository: statesRepository)
    }

    func makeConfirmSaveDownloadUseCase() -> PConfirmSaveDownloadUseCase {
        ConfirmSaveDownloadUseCase(repository: savesRepository)
    }

    func makeCompleteSyncSessionUseCase() -> PCompleteSyncSessionUseCase {
        CompleteSyncSessionUseCase(repository: syncDeviceRepository)
    }

    func makeRecordSyncUseCase() -> PRecordSyncUseCase {
        RecordSyncUseCase(store: cloudSaveSyncStore)
    }

    func makeGetLastSyncUseCase() -> PGetLastSyncUseCase {
        GetLastSyncUseCase(store: cloudSaveSyncStore)
    }

    // MARK: - Local ROM Use Cases

    func makeGetLocalDataSummaryUseCase() -> PGetLocalDataSummaryUseCase {
        GetLocalDataSummaryUseCase(
            localROMRepository: localROMRepository,
            saveStore: saveStore,
            syncStore: cloudSaveSyncStore
        )
    }

    func makeDeleteLocalGameDataUseCase() -> PDeleteLocalGameDataUseCase {
        DeleteLocalGameDataUseCase(localROMRepository: localROMRepository, saveStore: saveStore)
    }

    func makeGetROMShareFilesUseCase() -> PGetROMShareFilesUseCase {
        GetROMShareFilesUseCase(localROMRepository: localROMRepository)
    }

    func makeRecordLocalLastPlayedUseCase() -> PRecordLocalLastPlayedUseCase {
        RecordLocalLastPlayedUseCase(localROMRepository: localROMRepository)
    }

    // MARK: - Local ROM ViewModels

    @MainActor func makeSyncSaveViewModel(rom: DownloadedROM) -> SyncSaveViewModel {
        SyncSaveViewModel(
            rom: rom,
            previewUseCase: makeSyncPreviewUseCase(),
            syncRunner: makeSaveSyncRunner(),
            stateSyncCoordinator: makeStateSyncCoordinator(saveStore: saveStore),
            listSavesUseCase: makeListServerSavesUseCase(),
            downloadSaveUseCase: makeDownloadSaveUseCase(),
            saveStore: saveStore,
            syncDevice: syncDeviceRepository,
            recordSyncUseCase: makeRecordSyncUseCase(),
            getLastSyncUseCase: makeGetLastSyncUseCase()
        )
    }

    @MainActor func makeShareROMViewModel() -> ShareROMViewModel {
        ShareROMViewModel(getShareFilesUseCase: makeGetROMShareFilesUseCase())
    }

    @MainActor func makeBatteryConflictResolver() -> PBatteryConflictResolver {
        BatteryConflictResolver(
            saveStore: makeSyncAccess().saveStore,
            uploadSaveUseCase: makeUploadSaveUseCase(),
            downloadSaveUseCase: makeDownloadSaveUseCase(),
            confirmSaveDownloadUseCase: makeConfirmSaveDownloadUseCase(),
            syncDevice: syncDeviceRepository,
            getDownloadedROMUseCase: makeGetDownloadedROMUseCase()
        )
    }

    @MainActor func makeBatteryConflictViewModel(romId: Int, saveId: Int, onResolved: @escaping () async -> Void) -> BatteryConflictViewModel {
        BatteryConflictViewModel(
            romId: romId,
            saveId: saveId,
            saveStore: saveStore,
            listSavesUseCase: makeListServerSavesUseCase(),
            resolver: makeBatteryConflictResolver(),
            onResolved: onResolved
        )
    }

    #if !APP_STORE
    @MainActor func makeGetWebPlayerStorageUseCase() -> PGetWebPlayerStorageUseCase {
        GetWebPlayerStorageUseCase(serverData: serverData, session: WebPlayerSession())
    }

    @MainActor func makeLibretroEmulatorViewModel(rom: Rom, core: LibretroCore) -> LibretroEmulatorViewModel {
        LibretroEmulatorViewModel(
            rom: rom,
            core: core,
            getDownloadedROM: makeGetDownloadedROMUseCase(),
            resolveROMFile: makeResolveROMFileUseCase(),
            findROMsByFileStem: makeFindROMsByFileStemUseCase(),
            saveStates: makeEmulatorSaveStatesUseCase(),
            biosSync: makeBIOSSyncUseCase(),
            aspectRatioPreference: libretroAspectRatioPreference,
            screenPositionPreference: emulatorScreenPositionPreference,
            menuShortcutPreference: emulatorMenuShortcutPreference,
            factory: self
        )
    }
    #endif

    // MARK: - SFTP ViewModels
    
    @MainActor func makeSFTPDirectoryBrowserViewModel(connection: SFTPConnection) -> SFTPDirectoryBrowserViewModel {
        SFTPDirectoryBrowserViewModel(
            connection: connection,
            factory: self
        )
    }
    
    @MainActor func makeSFTPUploadViewModel(rom: Rom, autoStartLocalDownload: Bool = false) -> SFTPUploadViewModel {
        SFTPUploadViewModel(
            rom: rom,
            autoStartLocalDownload: autoStartLocalDownload,
            factory: self
        )
    }
    
    @MainActor func makeAddEditSFTPDeviceViewModel(connection: SFTPConnection?) -> AddEditSFTPDeviceViewModel {
        AddEditSFTPDeviceViewModel(
            connection: connection,
            factory: self
        )
    }
}
