//
//  TVCloudSaveSyncFactory.swift
//  romm
//
//  Builds the cloud save sync for one tvOS player session, the counterpart
//  of `DefaultDependencyFactory.makeCloudSaveSyncService` on the iPhone.
//

import Foundation

@MainActor
struct TVCloudSaveSyncFactory {
    private let apiClient: PRommAPIClient
    private let saveStore: PSaveStore
    private let savesRepository: PSavesRepository
    private let statesRepository: PStatesRepository
    private let syncDevice: PSyncDeviceRepository

    init(apiClient: PRommAPIClient, saveStore: PSaveStore? = nil) {
        self.apiClient = apiClient
        self.saveStore = saveStore ?? LocalSaveStoreRepository()
        self.savesRepository = SavesRepository(apiClient: apiClient)
        self.statesRepository = StatesRepository(apiClient: apiClient)
        self.syncDevice = SyncDeviceRepository(apiClient: apiClient, heartbeat: HeartbeatRepository(apiClient: apiClient))
    }

    func make(rom: Rom, core: LibretroCore, batteryFileName: String) -> CloudSaveSyncService {
        CloudSaveSyncService(
            config: .init(
                romId: rom.id,
                stateScope: .libretro(core),
                batteryFileName: batteryFileName,
                platformSlug: rom.platformSlug
            ),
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
            settings: CloudSaveSyncSettings.shared,
            pendingUploads: CloudSaveSyncSettings.shared,
            apiClient: apiClient,
            syncDevice: syncDevice
        )
    }
}
