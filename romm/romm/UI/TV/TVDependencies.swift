//
//  TVDependencies.swift
//  romm
//
//  Composition root for the Apple TV app. Deliberately small and independent
//  from `DefaultDependencyFactory`: that factory wires in SFTP, controller
//  skins and other iPhone-only features that don't exist here, and pulls in
//  types that don't compile on tvOS (UIScreenBrightness, MFTSFTPClient).
//  tvOS only ever needs pairing, the library and downloads, so it gets its
//  own small set of use cases built directly on the shared repositories.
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
    let deviceAuthService: PDeviceAuthService
    let sharedSignInRepository: PSharedSignInRepository
    let downloadQueueManager: DownloadQueueManager
    let playbackHandler: TVRomPlaybackHandling

    init(
        apiClient: PRommAPIClient = RommAPIClient.shared,
        tokenProvider: PTokenProvider = TokenProvider(),
        setupRepository: PSetupRepository = SetupRepository(),
        deviceAuthService: PDeviceAuthService = DeviceAuthService(),
        sharedSignInRepository: PSharedSignInRepository = SharedSignInRepository(),
        playbackHandler: TVRomPlaybackHandling = UnavailableTVRomPlaybackHandler()
    ) {
        self.apiClient = apiClient
        self.tokenProvider = tokenProvider
        self.setupRepository = setupRepository
        self.platformsRepository = PlatformsRepository(apiClient: apiClient)
        self.romsRepository = RomsRepository(apiClient: apiClient, tokenProvider: tokenProvider)
        self.deviceAuthService = deviceAuthService
        self.sharedSignInRepository = sharedSignInRepository
        self.downloadQueueManager = DownloadQueueManager(apiClient: apiClient)
        self.playbackHandler = playbackHandler
    }

    func makeGetPlatformsUseCase() -> GetPlatformsUseCase {
        GetPlatformsUseCase(platformsRepository: platformsRepository)
    }

    func makeGetRomsWithFiltersUseCase() -> GetRomsWithFiltersUseCase {
        GetRomsWithFiltersUseCase(romsRepository: romsRepository)
    }

    func makeGetRomDetailsUseCase() -> GetRomDetailsUseCase {
        GetRomDetailsUseCase(romsRepository: romsRepository)
    }
}
