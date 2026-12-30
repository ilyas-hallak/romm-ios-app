//
//  RomUploadJob.swift
//  romm
//

import Foundation

struct RomUploadJob: Codable, Identifiable, Equatable {
    enum State: Codable, Equatable {
        case queued
        case uploading(progress: Double)
        case finishing
        case completed
        case failed(String)
        case cancelled

        var isActive: Bool {
            switch self {
            case .queued, .uploading, .finishing: return true
            case .completed, .failed, .cancelled: return false
            }
        }

        /// Nothing left to send, the staged file is gone.
        var isSettled: Bool {
            switch self {
            case .completed, .cancelled: return true
            case .queued, .uploading, .finishing, .failed: return false
            }
        }
    }

    let id: UUID
    let fileName: String
    let fileSize: Int64
    let platformId: Int
    let platformName: String
    /// Relative to `Application Support`, resolved via `PIncomingRomFileRepository`.
    let stagedFilePath: String
    var uploadId: String?
    var nextChunkIndex: Int
    let totalChunks: Int
    var state: State
    /// The only account this may be uploaded to. `nil` when that is not known,
    /// for uploads from before they were kept per account.
    var accountId: String?
}
