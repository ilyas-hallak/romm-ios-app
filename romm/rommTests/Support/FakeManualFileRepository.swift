import Foundation
@testable import romm

@MainActor
final class FakeManualFileRepository: PManualFileRepository {
    var hasManual = true
    var result: Result<URL, Error> = .success(URL(fileURLWithPath: "/manual.pdf"))
    private(set) var pages: [Int: Int] = [:]
    private(set) var discardedRomIds: [Int] = []

    func hasManual(romId: Int) async -> Bool { hasManual }
    func manualFile(romId: Int, onProgress: @escaping @MainActor (Double?) -> Void) async throws -> URL { try result.get() }
    func discardManual(romId: Int) { discardedRomIds.append(romId) }
    func lastReadPage(romId: Int) -> Int { pages[romId] ?? 0 }
    func setLastReadPage(_ page: Int, romId: Int) { pages[romId] = page }
}
