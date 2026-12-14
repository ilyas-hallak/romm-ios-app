import Foundation
@testable import romm

@MainActor
final class FakeTVDownloadQueueHandling: TVDownloadQueueHandling {
    var tasks: [DownloadTask] = []
    var statusByRomId: [Int: DownloadTask.Status] = [:]
    private(set) var enqueuedRomIds: [Int] = []
    var onEnqueue: ((Rom) -> Void)?

    func status(forRomId id: Int) -> DownloadTask.Status? {
        statusByRomId[id]
    }

    func enqueue(rom: Rom) {
        enqueuedRomIds.append(rom.id)
        onEnqueue?(rom)
    }
}
