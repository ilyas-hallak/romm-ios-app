//
//  MockDependencyFactory.swift
//  rommTests
//
//  Created by Ilyas Hallak on 27.08.25.
//

import Foundation
@testable import romm

// MARK: - Mock Factory for Testing

/// Test double for `PDependencyFactory`. Every dependency must be injected
/// explicitly; anything left unset traps with `fatalError` on first access
/// instead of falling back to a real implementation. This guarantees a test
/// that forgets a dependency fails loudly rather than silently hitting the
/// network, the keychain or the disk.
///
/// Dependencies that only talk to the server go through the injected
/// `apiClient` (defaulting to `FakeAPIClient()`), so they can be built for
/// real without any risk of a real request escaping.
class MockDependencyFactory: PDependencyFactory {
    // Repositories that only reach the server via `apiClient` are built for
    // real against the (fake) client, so no request ever leaves the process.
    var authRepository: PAuthRepository
    var romsRepository: PRomsRepository
    var platformsRepository: PPlatformsRepository
    var collectionsRepository: PCollectionsRepository
    var statsRepository: PStatsRepository
    var heartbeatRepository: PHeartbeatRepository
    lazy var romUploadRepository: PRomUploadRepository = RomUploadRepository(
        apiClient: apiClient,
        tokenProvider: tokenProvider,
        heartbeat: heartbeatRepository,
        authRepository: authRepository
    )
    lazy var incomingRomFileRepository: PIncomingRomFileRepository = IncomingRomFileRepository()
    var apiClient: PRommAPIClient
    var tasksRepository: PTasksRepository
    var serverEndpointRepository: PServerEndpointRepository = ServerEndpointRepository(
        userDefaults: UserDefaults(suiteName: "MockDependencyFactory.serverEndpoint")!
    )

    // Side-effecting dependencies (disk, keychain, Core Data). These trap on
    // access unless a test injects a double, via the `_injected…` backing
    // stores below.
    private let _injectedTransferHistoryRepository: PTransferHistoryRepository?
    var transferHistoryRepository: PTransferHistoryRepository {
        _injectedTransferHistoryRepository ?? { fatalError("PTransferHistoryRepository was not stubbed") }()
    }

    private let _injectedLocalROMRepository: PLocalROMRepository?
    var localROMRepository: PLocalROMRepository {
        _injectedLocalROMRepository ?? { fatalError("PLocalROMRepository was not stubbed") }()
    }

    private let _injectedSetupRepository: PSetupRepository?
    var setupRepository: PSetupRepository {
        _injectedSetupRepository ?? { fatalError("PSetupRepository was not stubbed") }()
    }

    private let _injectedSFTPRepository: PSFTPRepository?
    var sftpRepository: PSFTPRepository {
        _injectedSFTPRepository ?? { fatalError("PSFTPRepository was not stubbed") }()
    }

    private let _injectedFileSystemRepository: PFileSystemRepository?
    var fileSystemRepository: PFileSystemRepository {
        _injectedFileSystemRepository ?? { fatalError("PFileSystemRepository was not stubbed") }()
    }

    private let _injectedSFTPKeychainService: PSFTPKeychainService?
    var sftpKeychainService: PSFTPKeychainService {
        _injectedSFTPKeychainService ?? { fatalError("PSFTPKeychainService was not stubbed") }()
    }

    private let _injectedSFTPService: PSFTPService?
    var sftpService: PSFTPService {
        _injectedSFTPService ?? { fatalError("PSFTPService was not stubbed") }()
    }

    private let _injectedSFTPConnectionManager: PSFTPConnectionManager?
    var sftpConnectionManager: PSFTPConnectionManager {
        _injectedSFTPConnectionManager ?? { fatalError("PSFTPConnectionManager was not stubbed") }()
    }

    private let _injectedFileValidationService: PFileValidationService?
    var fileValidationService: PFileValidationService {
        _injectedFileValidationService ?? { fatalError("PFileValidationService was not stubbed") }()
    }

    private let _injectedScanRepository: PScanRepository?
    var scanRepository: PScanRepository {
        _injectedScanRepository ?? { fatalError("PScanRepository was not stubbed") }()
    }

    // Unlike the side-effecting dependencies above, `makeSaveSyncRunner()` has
    // a safe real default (built from fakes against the shared `apiClient`),
    // so a test only needs to inject a double when it wants to control the
    // runner itself, e.g. to observe `SyncOverviewViewModel`'s guard against a
    // second concurrent `syncNow()`.
    private let _injectedSaveSyncRunner: PSaveSyncRunner?

    /// Share copies go to a temp folder of their own instead of the test
    /// host's Documents, where parallel tests would purge each other's copies.
    lazy var shareRootDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("ROMShareTests-\(UUID().uuidString)", isDirectory: true)

    // Emulator engine
    lazy var enginePreference: PEmulatorEnginePreference = UserDefaultsEmulatorEnginePreferenceStore()
    lazy var libretroAspectRatioPreference: PLibretroAspectRatioPreference = InMemoryLibretroAspectRatioPreference()
    lazy var emulatorScreenPositionPreference: PEmulatorScreenPositionPreference = InMemoryEmulatorScreenPositionPreference()
    lazy var emulatorMenuShortcutPreference: PEmulatorMenuShortcutPreference = UserDefaultsEmulatorMenuShortcutPreferenceStore()
    lazy var gamepadFaceButtonPreference: PGamepadFaceButtonPreference = UserDefaultsGamepadFaceButtonPreferenceStore()
    lazy var analogSticksPreference: PAnalogSticksPreference = UserDefaultsAnalogSticksPreferenceStore()
    lazy var rumblePreference: PRumblePreference = UserDefaultsRumblePreferenceStore()
    lazy var emulatorBezelPreference: PEmulatorBezelPreference = UserDefaultsEmulatorBezelPreferenceStore()
    lazy var externalDisplayPreference: PExternalDisplayPreference = InMemoryExternalDisplayPreference()
    lazy var externalDisplayDiagnostics: PExternalDisplayDiagnostics = DiagnosticsSpy()
    lazy var screenBrightness: PScreenBrightness = UIScreenBrightness()

    // External emulator apps
    lazy var playTargetPreference: PPlayTargetPreference = UserDefaultsPlayTargetPreferenceStore()
    var externalEmulatorHandoffStore: PExternalEmulatorHandoffStore
    var externalAppLauncher: PExternalAppLauncher

    // MARK: - Changelog / Update Check

    lazy var appUpdateRepository: PAppUpdateRepository = AppUpdateRepository()
    private lazy var appUpdateStateStore: PAppUpdateStateStore = UserDefaultsAppUpdateStateStore()

    func makeAppUpdateUseCase() -> PAppUpdateUseCase {
        AppUpdateUseCase(repository: appUpdateRepository, stateStore: appUpdateStateStore)
    }

    lazy var appUpdateStore: AppUpdateStore = AppUpdateStore(useCase: makeAppUpdateUseCase())

    // Controller skins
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
    
    init(
        authRepository: PAuthRepository? = nil,
        romsRepository: PRomsRepository? = nil,
        platformsRepository: PPlatformsRepository? = nil,
        collectionsRepository: PCollectionsRepository? = nil,
        setupRepository: PSetupRepository? = nil,
        sftpRepository: PSFTPRepository? = nil,
        fileSystemRepository: PFileSystemRepository? = nil,
        statsRepository: PStatsRepository? = nil,
        heartbeatRepository: PHeartbeatRepository? = nil,
        sftpKeychainService: PSFTPKeychainService? = nil,
        sftpService: PSFTPService? = nil,
        sftpConnectionManager: PSFTPConnectionManager? = nil,
        apiClient: PRommAPIClient? = nil,
        fileValidationService: PFileValidationService? = nil,
        transferHistoryRepository: PTransferHistoryRepository? = nil,
        localROMRepository: PLocalROMRepository? = nil,
        scanRepository: PScanRepository? = nil,
        saveSyncRunner: PSaveSyncRunner? = nil,
        externalEmulatorHandoffStore: PExternalEmulatorHandoffStore? = nil,
        externalAppLauncher: PExternalAppLauncher? = nil
    ) {
        // Resolve the API client first so every server-only repository shares it.
        // Defaults to a harmless fake, never the production client.
        let resolvedAPIClient = apiClient ?? FakeAPIClient()
        self.apiClient = resolvedAPIClient
        self.externalEmulatorHandoffStore = externalEmulatorHandoffStore ?? UserDefaultsExternalEmulatorHandoffStore()
        self.externalAppLauncher = externalAppLauncher ?? UIExternalAppLauncher()

        // Server-only repositories: real implementations are safe because they
        // can only reach the (fake) client, so use the injected double or build
        // one against the fake client.
        self.authRepository = authRepository ?? AuthRepository(apiClient: resolvedAPIClient)
        self.romsRepository = romsRepository ?? RomsRepository(apiClient: resolvedAPIClient)
        self.platformsRepository = platformsRepository ?? PlatformsRepository(apiClient: resolvedAPIClient)
        self.collectionsRepository = collectionsRepository ?? CollectionsRepository(apiClient: resolvedAPIClient)
        self.statsRepository = statsRepository ?? StatsRepository(apiClient: resolvedAPIClient)
        self.heartbeatRepository = heartbeatRepository ?? HeartbeatRepository(apiClient: resolvedAPIClient)
        self.tasksRepository = TasksRepository(apiClient: resolvedAPIClient)

        // Side-effecting dependencies: kept as injected doubles only. When a
        // test omits one, the corresponding property traps on access instead of
        // touching the keychain, the disk or the shared connection manager.
        _injectedSetupRepository = setupRepository
        _injectedFileSystemRepository = fileSystemRepository
        _injectedSFTPKeychainService = sftpKeychainService
        _injectedSFTPRepository = sftpRepository
        _injectedFileValidationService = fileValidationService
        _injectedSFTPService = sftpService
        _injectedSFTPConnectionManager = sftpConnectionManager
        _injectedTransferHistoryRepository = transferHistoryRepository
        _injectedLocalROMRepository = localROMRepository
        _injectedScanRepository = scanRepository
        _injectedSaveSyncRunner = saveSyncRunner
    }

    func makeGetLatestLibraryScanUseCase() -> GetLatestLibraryScanUseCase {
        GetLatestLibraryScanUseCase(tasksRepository: tasksRepository)
    }

    func makeStartLibraryScanUseCase() -> StartLibraryScanUseCase {
        StartLibraryScanUseCase(scanRepository: scanRepository)
    }

    func makeGetCurrentUserUseCase() -> GetCurrentUserUseCase {
        GetCurrentUserUseCase(authRepository: authRepository)
    }

    func makeRefreshRetroAchievementsUseCase() -> RefreshRetroAchievementsUseCase {
        RefreshRetroAchievementsUseCase(authRepository: authRepository)
    }

    func makeSetRetroAchievementsUsernameUseCase() -> SetRetroAchievementsUsernameUseCase {
        SetRetroAchievementsUsernameUseCase(authRepository: authRepository)
    }
    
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
    
    lazy var manualRepository: PManualRepository = ManualRepository(apiClient: apiClient)

    func makeLoadManualUseCase() -> LoadManualUseCase {
        LoadManualUseCase(manualRepository: manualRepository)
    }
    
    func makeGetPlatformsUseCase() -> GetPlatformsUseCase {
        GetPlatformsUseCase(platformsRepository: platformsRepository)
    }
    
    func makeAddPlatformUseCase() -> AddPlatformUseCase {
        AddPlatformUseCase(platformsRepository: platformsRepository)
    }

    func makeGetStatsUseCase() -> GetStatsUseCase {
        GetStatsUseCase(statsRepository: statsRepository)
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
    
    // MARK: - ROM Upload Use Cases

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

    /// In memory rather than `.standard`: tests must not see a hint left shown
    /// by a previous run, and must not leak one into the next.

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
    
    // MARK: - UI Use Cases
    
    lazy var fileSystemService: PFileSystemService = DefaultFileSystemService()
    lazy var viewModePreferenceRepository: PViewModePreferenceRepository = UserDefaultsViewModePreferenceStore()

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

    lazy var downloadSortPreferenceRepository: PDownloadSortPreferenceRepository = InMemoryDownloadSortPreferenceStore()

    func makeGetDownloadSortOptionUseCase() -> PGetDownloadSortOptionUseCase {
        GetDownloadSortOptionUseCase(repository: downloadSortPreferenceRepository)
    }

    func makeSaveDownloadSortOptionUseCase() -> PSaveDownloadSortOptionUseCase {
        SaveDownloadSortOptionUseCase(repository: downloadSortPreferenceRepository)
    }

    func makeRecordLocalLastPlayedUseCase() -> PRecordLocalLastPlayedUseCase {
        RecordLocalLastPlayedUseCase(localROMRepository: localROMRepository)
    }

    // MARK: - SFTP ViewModels
    
    @MainActor func makeSFTPDevicesViewModel() -> SFTPDevicesViewModel {
        SFTPDevicesViewModel()
    }
    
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
    
    func makeSaveTransferHistoryUseCase() -> SaveTransferHistoryUseCase {
        .init(repository: transferHistoryRepository)
    }
    
    func makeGetTransferHistoryUseCase() -> GetTransferHistoryUseCase {
        .init(repository: transferHistoryRepository)
    }
    
    func makeGetTransferHistoryGroupedByPlatformUseCase() -> GetTransferHistoryGroupedByPlatformUseCase {
        .init(repository: transferHistoryRepository)
    }
    
    func makeClearTransferHistoryUseCase() -> ClearTransferHistoryUseCase {
        .init(repository: transferHistoryRepository)
    }
    
    func makeCheckEmulatorSupportUseCase() -> PCheckEmulatorSupportUseCase {
        CheckEmulatorSupportUseCase()
    }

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

    let serverData: PServerDataRepository = ServerDataRepository(
        fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json"),
        files: NoServerDataFiles(),
        userDefaults: UserDefaults(suiteName: "MockDependencyFactory.serverData")!
    )
    lazy var saveStore: PSaveStore = LocalSaveStoreRepository()
    lazy var cloudSaveSyncStore: PCloudSaveSyncStore = CloudSaveSyncSettings.shared
    /// In memory rather than the shared settings: the last run is read back in
    /// assertions, and the real store would carry it between test runs.
    lazy var saveSyncOutcomeStore: PSaveSyncOutcomeStore = InMemorySaveSyncOutcomeStore()
    lazy var syncDeviceRepository: PSyncDeviceRepository = SyncDeviceRepository(
        apiClient: apiClient,
        heartbeat: heartbeatRepository
    )

    func makeGetDownloadedROMUseCase() -> PGetDownloadedROMUseCase {
        GetDownloadedROMUseCase(localROMRepository: localROMRepository)
    }

    func makeFindROMsByFileStemUseCase() -> PFindROMsByFileStemUseCase {
        FindROMsByFileStemUseCase(localROMRepository: localROMRepository)
    }

    func makeResolveROMFileUseCase() -> PResolveROMFileUseCase {
        ResolveROMFileUseCase(resolver: ROMFileResolver(fileSystem: fileSystemService))
    }

    func makeResolveExternalGameIdentifierUseCase() -> PResolveExternalGameIdentifierUseCase {
        ResolveExternalGameIdentifierUseCase(resolver: ROMFileResolver(fileSystem: fileSystemService))
    }

    func makeEmulatorSaveStatesUseCase() -> PEmulatorSaveStatesUseCase {
        EmulatorSaveStatesUseCase(saveStore: saveStore)
    }

    func makeActivateServerDataUseCase() -> PActivateServerDataUseCase {
        ActivateServerDataUseCase(
            setupRepository: setupRepository, authRepository: authRepository, apiClient: apiClient,
            serverData: serverData, downloads: IdleDownloads()
        )
    }

    func makeMatchLocalGamesUseCase() -> PMatchLocalGamesUseCase {
        MatchLocalGamesUseCase(
            localROMRepository: _injectedLocalROMRepository ?? RecordingLocalROMRepository(), romsRepository: romsRepository, serverData: serverData
        )
    }

    func makeAssignLocalGameUseCase() -> PAssignLocalGameUseCase {
        AssignLocalGameUseCase(
            localROMRepository: _injectedLocalROMRepository ?? RecordingLocalROMRepository(), romsRepository: romsRepository, serverData: serverData
        )
    }

    func makeSyncPreviewUseCase() -> PSyncPreviewUseCase {
        SyncPreviewUseCase(
            saveStore: saveStore,
            syncDevice: syncDeviceRepository,
            apiClient: apiClient,
            tokenProvider: tokenProvider
        )
    }

    lazy var externalSaveOwnerStore: PExternalSaveOwnerStore = UserDefaultsExternalSaveOwnerStore(
        userDefaults: UserDefaults(suiteName: "MockDependencyFactory.saveOwners")!, serverData: serverData
    )

    func makeWaitingExternalSaveStore() -> PWaitingExternalSaveStore {
        WaitingExternalSaveRepository(
            rootDirectory: shareRootDirectory, saveStore: LocalSaveStoreRepository(rootDirectory: shareRootDirectory),
            serverData: SingleServerDataScope()
        )
    }

    @MainActor func makeExternalSaveUploader() -> PExternalSaveUploader {
        ExternalSaveUploader(
            folders: externalSaveFolderStore, owners: externalSaveOwnerStore,
            waitingSaves: makeWaitingExternalSaveStore(), saveStore: saveStore,
            listServerSaves: makeListServerSavesUseCase(), uploadSave: makeUploadSaveUseCase(),
            recordRun: makeRecordSaveSyncRunUseCase(), syncDevice: syncDeviceRepository,
            serverData: SingleServerDataScope(), activity: ExternalSaveActivity()
        )
    }

    lazy var externalSaveFolderStore: PExternalSaveFolderStore = UserDefaultsExternalSaveFolderStore()
    lazy var externalEmulatorSetupStore: PExternalEmulatorSetupStore = UserDefaultsExternalEmulatorSetupStore()

    func makeScanExternalSavesUseCase() -> PScanExternalSavesUseCase {
        ScanExternalSavesUseCase(
            saveFiles: ExternalSaveFileRepository(folderStore: externalSaveFolderStore),
            localROMs: localROMRepository,
            handoffStore: externalEmulatorHandoffStore
        )
    }

    func makeBIOSSyncUseCase() -> PBIOSSyncUseCase {
        BIOSSyncUseCase(apiClient: apiClient, fileSystem: fileSystemService)
    }

    lazy var tokenProvider: PTokenProvider = TokenProvider()
    lazy var savesRepository: PSavesRepository = SavesRepository(apiClient: apiClient)
    lazy var statesRepository: PStatesRepository = StatesRepository(apiClient: apiClient)
    lazy var snapshotsRepository: PSnapshotsRepository = SnapshotsRepository(apiClient: apiClient)

    func makeFindStateChannelUseCase() -> PFindStateChannelUseCase {
        FindStateChannelUseCase(apiClient: apiClient, snapshotsRepository: snapshotsRepository)
    }

    func makePushSnapshotUseCase() -> PPushSnapshotUseCase {
        PushSnapshotUseCase(repository: snapshotsRepository)
    }

    @MainActor func makeCloudSaveSyncService(romId: Int, emulator: String, batteryFileName: String, platformSlug: String?) -> CloudSaveSyncService {
        CloudSaveSyncService(
            config: .init(romId: romId, emulator: emulator, batteryFileName: batteryFileName, platformSlug: platformSlug),
            saveStore: saveStore,
            listSavesUseCase: ListServerSavesUseCase(repository: savesRepository),
            uploadSaveUseCase: UploadSaveUseCase(repository: savesRepository),
            updateSaveUseCase: UpdateSaveUseCase(repository: savesRepository),
            downloadSaveUseCase: DownloadSaveUseCase(repository: savesRepository),
            confirmSaveDownloadUseCase: ConfirmSaveDownloadUseCase(repository: savesRepository),
            listStatesUseCase: ListServerStatesUseCase(repository: statesRepository),
            uploadStateUseCase: UploadStateUseCase(repository: statesRepository),
            updateStateUseCase: UpdateStateUseCase(repository: statesRepository),
            downloadStateUseCase: DownloadStateUseCase(repository: statesRepository),
            apiClient: apiClient,
            syncDevice: syncDeviceRepository
        )
    }

    @MainActor func makeGetWebPlayerStorageUseCase() -> PGetWebPlayerStorageUseCase {
        GetWebPlayerStorageUseCase(serverData: serverData, session: WebPlayerSession(dataStore: .nonPersistent()))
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

    // MARK: - Save/State Sync Use Cases

    func makeListServerSavesUseCase() -> PListServerSavesUseCase { ListServerSavesUseCase(repository: savesRepository) }
    func makeListServerStatesUseCase() -> PListServerStatesUseCase { ListServerStatesUseCase(repository: statesRepository) }
    func makeDownloadSaveUseCase() -> PDownloadSaveUseCase { DownloadSaveUseCase(repository: savesRepository) }
    func makeDownloadStateUseCase() -> PDownloadStateUseCase { DownloadStateUseCase(repository: statesRepository) }
    func makeConfirmSaveDownloadUseCase() -> PConfirmSaveDownloadUseCase { ConfirmSaveDownloadUseCase(repository: savesRepository) }
    func makeUploadSaveUseCase() -> PUploadSaveUseCase { UploadSaveUseCase(repository: savesRepository) }
    func makeUpdateSaveUseCase() -> PUpdateSaveUseCase { UpdateSaveUseCase(repository: savesRepository) }
    func makeUploadStateUseCase() -> PUploadStateUseCase { UploadStateUseCase(repository: statesRepository) }
    func makeUpdateStateUseCase() -> PUpdateStateUseCase { UpdateStateUseCase(repository: statesRepository) }
    func makeCompleteSyncSessionUseCase() -> PCompleteSyncSessionUseCase { CompleteSyncSessionUseCase(repository: syncDeviceRepository) }
    func makeRecordSyncUseCase() -> PRecordSyncUseCase { RecordSyncUseCase(store: cloudSaveSyncStore) }
    func makeGetLastSyncUseCase() -> PGetLastSyncUseCase { GetLastSyncUseCase(store: cloudSaveSyncStore) }
    func makeRecordSaveSyncRunUseCase() -> PRecordSaveSyncRunUseCase {
        RecordSaveSyncRunUseCase(store: saveSyncOutcomeStore)
    }
    func makeGetLastSaveSyncRunUseCase() -> PGetLastSaveSyncRunUseCase {
        GetLastSaveSyncRunUseCase(store: saveSyncOutcomeStore)
    }

    func makeGetLocalDataSummaryUseCase() -> PGetLocalDataSummaryUseCase {
        GetLocalDataSummaryUseCase(localROMRepository: localROMRepository, saveStore: saveStore, syncStore: cloudSaveSyncStore)
    }
    func makeDeleteLocalGameDataUseCase() -> PDeleteLocalGameDataUseCase {
        DeleteLocalGameDataUseCase(localROMRepository: localROMRepository, saveStore: saveStore)
    }

    func makeGetROMShareFilesUseCase() -> PGetROMShareFilesUseCase {
        GetROMShareFilesUseCase(localROMRepository: localROMRepository, shareRootDirectory: shareRootDirectory)
    }

    @MainActor func makeSyncSaveViewModel(rom: DownloadedROM) -> SyncSaveViewModel {
        SyncSaveViewModel(
            rom: rom,
            previewUseCase: makeSyncPreviewUseCase(),
            syncRunner: makeSaveSyncRunner(),
            stateSyncCoordinator: makeStateSyncCoordinator(),
            listSavesUseCase: makeListServerSavesUseCase(),
            downloadSaveUseCase: makeDownloadSaveUseCase(),
            saveStore: saveStore,
            syncDevice: syncDeviceRepository,
            recordSyncUseCase: makeRecordSyncUseCase(),
            getLastSyncUseCase: makeGetLastSyncUseCase()
        )
    }

    @MainActor func makeBatteryConflictResolver() -> PBatteryConflictResolver {
        BatteryConflictResolver(
            saveStore: saveStore,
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

    private func makeStateSyncCoordinator() -> StateSyncCoordinator {
        StateSyncCoordinator(
            saveStore: saveStore,
            listStatesUseCase: makeListServerStatesUseCase(),
            uploadStateUseCase: makeUploadStateUseCase(),
            updateStateUseCase: makeUpdateStateUseCase(),
            downloadStateUseCase: makeDownloadStateUseCase()
        )
    }

    @MainActor func makeShareROMViewModel() -> ShareROMViewModel {
        ShareROMViewModel(getShareFilesUseCase: makeGetROMShareFilesUseCase())
    }

    @MainActor func makeSaveSyncRunner() -> PSaveSyncRunner {
        _injectedSaveSyncRunner ?? SaveSyncRunner(
            saveStore: saveStore,
            uploadSaveUseCase: makeUploadSaveUseCase(),
            downloadSaveUseCase: makeDownloadSaveUseCase(),
            confirmSaveDownloadUseCase: makeConfirmSaveDownloadUseCase(),
            listServerStatesUseCase: makeListServerStatesUseCase(),
            uploadStateUseCase: makeUploadStateUseCase(),
            updateStateUseCase: makeUpdateStateUseCase(),
            downloadStateUseCase: makeDownloadStateUseCase(),
            completeSyncSessionUseCase: makeCompleteSyncSessionUseCase(),
            externalSaveUploader: makeExternalSaveUploader(),
            recordRunUseCase: makeRecordSaveSyncRunUseCase(),
            getDownloadedROMUseCase: makeGetDownloadedROMUseCase()
        )
    }
}

/// A device without any games from before servers were kept apart.
nonisolated struct NoServerDataFiles: PServerDataFiles {
    func legacyRomIds() throws -> Set<Int> { [] }
    func legacySaveIds() throws -> Set<Int> { [] }
    func hasROM(serverId: String, romId: Int) -> Bool { false }
    func hasSaves(accountId: String, romId: Int) -> Bool { false }
    func hasSaves(accountId: String) -> Bool { false }
}

struct IdleDownloads: PDownloadCancelling {
    func cancelAll() {}
    func clearCompleted() {}
}
