import Foundation
@testable import romm

@MainActor
final class FakeTVDownloadQueueHandling: TVDownloadQueueHandling {
    var tasks: [DownloadTask] = []
    var statusByRomId: [Int: DownloadTask.Status] = [:]
    private(set) var enqueuedRomIds: [Int] = []
    private(set) var cancelledRomIds: [Int] = []
    var onEnqueue: ((Rom) -> Void)?
    var onCancel: ((Int) -> Void)?

    func status(forRomId id: Int) -> DownloadTask.Status? {
        statusByRomId[id]
    }

    func enqueue(rom: Rom) {
        enqueuedRomIds.append(rom.id)
        onEnqueue?(rom)
    }

    func cancel(id: Int) {
        cancelledRomIds.append(id)
        onCancel?(id)
    }
}
