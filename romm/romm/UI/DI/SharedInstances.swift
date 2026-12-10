import Foundation

// The app wide instances of types that live below the UI layer but are wired
// up from the iOS dependency factory, which those layers must not reach.

extension DownloadQueueManager {
    static let shared = DownloadQueueManager(apiClient: DefaultDependencyFactory.shared.apiClient)
}

extension RomUploadQueueManager {
    static let shared = RomUploadQueueManager(
        repository: DefaultDependencyFactory.shared.romUploadRepository,
        stagingRepository: DefaultDependencyFactory.shared.incomingRomFileRepository
    )
}

extension IncomingURLRouter {
    static let shared = IncomingURLRouter(
        makeStageIncomingRomUseCase: { DefaultDependencyFactory.shared.makeStageIncomingRomUseCase() }
    )
}
