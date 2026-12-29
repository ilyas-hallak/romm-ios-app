//
//  PManualFileRepository.swift
//  romm
//
//  A game's manual as a file on this device, for readers that open the PDF
//  page by page instead of holding all of it in memory.
//

import Foundation

@MainActor
protocol PManualFileRepository: AnyObject {
    /// Whether there is a manual to open, here or on the server.
    func hasManual(romId: Int) async -> Bool
    /// The local PDF, downloaded first if needed.
    /// - Parameter onProgress: 0 to 1, `nil` while the size is unknown.
    func manualFile(romId: Int, onProgress: @escaping @MainActor (Double?) -> Void) async throws -> URL
    /// Drops a file that can't be opened, so the next try downloads it again.
    func discardManual(romId: Int)
    /// Where the reader was left, so it opens there again.
    func lastReadPage(romId: Int) -> Int
    func setLastReadPage(_ page: Int, romId: Int)
}
