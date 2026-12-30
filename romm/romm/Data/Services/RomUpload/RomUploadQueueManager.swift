//
//  RomUploadQueueManager.swift
//  romm
//
//  Drives the chunked ROM upload queue, one job at a time. Unlike downloads
//  this does not run on a true background URLSession: a chunk upload is a
//  short, foreground-initiated request, and the whole job is wrapped in a
//  `UIApplication` background task so a brief backgrounding (switching apps,
//  the screen locking) does not kill it mid-chunk.
//
//  Requests carry whatever sign-in is current, so a job is only sent while its
//  own account is signed in. Signing out pauses it until that account is back.
//

import Foundation
import Observation
import UIKit

@Observable
@MainActor
final class RomUploadQueueManager {
    static let shared = RomUploadQueueManager(
        repository: DefaultDependencyFactory.shared.romUploadRepository,
        stagingRepository: DefaultDependencyFactory.shared.incomingRomFileRepository,
        serverData: DefaultDependencyFactory.shared.serverData
    )

    /// Every account's uploads.
    private var allJobs: [RomUploadJob]
    private var accountId: String?

    @ObservationIgnored private let repository: PRomUploadRepository
    @ObservationIgnored private let stagingRepository: PIncomingRomFileRepository
    @ObservationIgnored private let store: PRomUploadJobStore
    @ObservationIgnored private let serverData: PServerDataRepository
    @ObservationIgnored private let logger = Logger.data
    @ObservationIgnored private var processingTask: Task<Void, Never>?
    /// The job `processQueue` is currently awaiting, and the task running it,
    /// so `cancel(id:)` can stop that one upload in place instead of only
    /// marking it cancelled and letting it run to completion underneath.
    @ObservationIgnored private var activeJobId: UUID?
    @ObservationIgnored private var activeTask: Task<Void, Never>?
    @ObservationIgnored private var activeSignIn = 0
    @ObservationIgnored private var backgroundTaskId: UIBackgroundTaskIdentifier = .invalid

    init(
        repository: PRomUploadRepository,
        stagingRepository: PIncomingRomFileRepository,
        serverData: PServerDataRepository,
        store: PRomUploadJobStore = RomUploadJobStore(),
        notificationCenter: NotificationCenter = .default
    ) {
        self.repository = repository
        self.stagingRepository = stagingRepository
        self.serverData = serverData
        self.store = store
        self.allJobs = store.allJobs()
        self.accountId = serverData.currentAccountId
        notificationCenter.addObserver(
            forName: .signedInAccountChanged, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.accountChanged() }
        }
    }

    // MARK: - Derived state

    /// The signed in account's uploads, and finished ones nobody owns.
    var jobs: [RomUploadJob] {
        allJobs.filter { $0.accountId == nil ? $0.state.isSettled : $0.accountId == accountId }
    }

    /// Held back until the user says where they go.
    var unassignedJobs: [RomUploadJob] {
        allJobs.filter { $0.accountId == nil && !$0.state.isSettled }
    }

    /// Waiting for their own account to sign in again.
    var otherAccountsJobs: [RomUploadJob] {
        allJobs.filter { $0.accountId != nil && $0.accountId != accountId && !$0.state.isSettled }
    }

    var activeCount: Int {
        jobs.filter(\.state.isActive).count
    }

    // MARK: - Queue operations

    /// Also takes a file that is waiting without an account. It starts over,
    /// its platform and upload session may be another server's.
    func enqueue(file: StagedRomFile, platformId: Int, platformName: String) {
        let totalChunks = RomUploadChunkPlan.totalChunks(fileSize: file.fileSize)
        let job = RomUploadJob(
            id: file.id,
            fileName: file.fileName,
            fileSize: file.fileSize,
            platformId: platformId,
            platformName: platformName,
            stagedFilePath: file.relativePath,
            uploadId: nil,
            nextChunkIndex: 0,
            totalChunks: totalChunks,
            state: .queued,
            accountId: serverData.isSettled ? serverData.currentAccountId : nil
        )
        allJobs.removeAll { $0.id == job.id }
        allJobs.append(job)
        store.add(job)
        kickProcessing()
    }

    func cancel(id: UUID) {
        guard let job = allJobs.first(where: { $0.id == id }) else { return }
        if id == activeJobId {
            activeTask?.cancel()
        }
        if let uploadId = job.uploadId, maySend(job) {
            Task { try? await repository.cancel(uploadId: uploadId) }
        }
        cleanUpStagedFile(for: job)
        update(id: id) { $0.state = .cancelled }
    }

    func retry(id: UUID) {
        guard let job = allJobs.first(where: { $0.id == id }), case .failed = job.state else { return }
        update(id: id) { $0.state = .queued }
        kickProcessing()
    }

    func remove(id: UUID) {
        guard let job = allJobs.first(where: { $0.id == id }) else { return }
        guard !job.state.isActive else { return }
        cleanUpStagedFile(for: job)
        drop(job)
    }

    /// Gives up uploads that are held back, and deletes their files.
    func discard(_ jobs: [RomUploadJob]) {
        for job in jobs where job.id != activeJobId {
            cleanUpStagedFile(for: job)
            drop(job)
        }
    }

    func stagedFile(for job: RomUploadJob) -> StagedRomFile {
        StagedRomFile(
            id: job.id,
            fileName: job.fileName,
            fileSize: job.fileSize,
            fileURL: stagingRepository.resolve(relativePath: job.stagedFilePath),
            relativePath: job.stagedFilePath
        )
    }

    func clearFinished() {
        let finished = jobs.filter { !$0.state.isActive }
        for job in finished {
            // No-op for completed/cancelled jobs, which already cleaned up
            // their staged copy; a failed job still has one, and it can be a
            // multi-gigabyte file left behind otherwise.
            cleanUpStagedFile(for: job)
            drop(job)
        }
    }

    /// Puts a job interrupted by the app being killed mid-upload back in the
    /// queue (it keeps `nextChunkIndex`, so the resend picks up where it left
    /// off), then kicks the processing loop. Called once at app start.
    func resumeInterruptedJobs() {
        for job in allJobs where job.state.isActive {
            update(id: job.id) { $0.state = .queued }
        }
        kickProcessing()
    }

    // MARK: - Account

    private func accountChanged() {
        accountId = serverData.currentAccountId
        // The last request is let through: it is on its way as the right user,
        // and without its answer the whole file would be sent again.
        if let job = allJobs.first(where: { $0.id == activeJobId }), job.state != .finishing,
           !maySend(job, signIn: activeSignIn) {
            activeTask?.cancel()
        }
        kickProcessing()
    }

    private func maySend(_ job: RomUploadJob) -> Bool {
        guard let accountId = job.accountId else { return false }
        return serverData.isSettled && serverData.currentAccountId == accountId
    }

    /// A job that started under an earlier sign-in is stopped even if the same
    /// account is back.
    private func maySend(_ job: RomUploadJob, signIn: Int) -> Bool {
        serverData.signInCount == signIn && maySend(job)
    }

    // MARK: - Processing

    private var nextJob: RomUploadJob? {
        allJobs.first { $0.state == .queued && maySend($0) }
    }

    private func kickProcessing() {
        guard processingTask == nil, nextJob != nil else { return }
        processingTask = Task { [weak self] in
            await self?.processQueue()
            self?.processingTask = nil
        }
    }

    private func processQueue() async {
        beginBackgroundTask()
        defer { endBackgroundTask() }

        while let job = nextJob {
            let signIn = serverData.signInCount
            activeJobId = job.id
            activeSignIn = signIn
            let task = Task { await self.run(job, signIn: signIn) }
            activeTask = task
            await task.value
            activeTask = nil
            activeJobId = nil
        }
    }

    /// Drives one job through start, every chunk, and complete. `isRestart`
    /// guards the one-shot retry when the server no longer recognizes the
    /// upload session (TTL expiry, cache flush): it is set when this call is
    /// itself that retry, so a session that keeps expiring fails outright
    /// instead of looping forever.
    private func run(_ job: RomUploadJob, signIn: Int, isRestart: Bool = false) async {
        let fileURL = stagingRepository.resolve(relativePath: job.stagedFilePath)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            update(id: job.id) { $0.state = .failed("The file is no longer available.") }
            return
        }

        guard !hasStopped(job, signIn: signIn) else { return }

        do {
            var uploadId = job.uploadId
            if uploadId == nil {
                uploadId = try await repository.start(
                    platformId: job.platformId,
                    fileName: job.fileName,
                    fileSize: job.fileSize,
                    totalChunks: job.totalChunks
                )
                if isCancelled(job.id) {
                    // The session was created after cancel(id:) already ran,
                    // so nothing else will ever clean it up server side.
                    if let newUploadId = uploadId, maySend(job, signIn: signIn) {
                        try? await repository.cancel(uploadId: newUploadId)
                    }
                    return
                }
                update(id: job.id) { $0.uploadId = uploadId }
                if hasStopped(job, signIn: signIn) { return }
            }
            guard let uploadId else { throw RomUploadError.other("No upload id") }

            update(id: job.id) { $0.state = .uploading(progress: progress(for: job)) }

            var index = job.nextChunkIndex
            while index < job.totalChunks {
                let chunkURL = try await Self.makeChunkFile(fileURL: fileURL, index: index, fileSize: job.fileSize)
                defer { try? FileManager.default.removeItem(at: chunkURL) }
                if hasStopped(job, signIn: signIn) { return }

                let chunkIndex = index
                try await repository.uploadChunk(uploadId: uploadId, index: chunkIndex, fileURL: chunkURL) { [weak self] chunkProgress in
                    Task { @MainActor in
                        self?.applyProgress(jobId: job.id, index: chunkIndex, chunkProgress: chunkProgress, totalChunks: job.totalChunks)
                    }
                }

                index += 1
                update(id: job.id) { $0.nextChunkIndex = index }
                if hasStopped(job, signIn: signIn) { return }
                update(id: job.id) { $0.state = .uploading(progress: Double(index) / Double(job.totalChunks)) }
            }

            if hasStopped(job, signIn: signIn) { return }

            update(id: job.id) { $0.state = .finishing }
            try await repository.complete(uploadId: uploadId)

            cleanUpStagedFile(for: job)
            update(id: job.id) { $0.state = .completed }
        } catch {
            if hasStopped(job, signIn: signIn) { return }
            if isCancellation(error) {
                update(id: job.id) { $0.state = .cancelled }
                return
            }
            if case RomUploadError.sessionExpired = error, !isRestart {
                update(id: job.id) {
                    $0.uploadId = nil
                    $0.nextChunkIndex = 0
                }
                if let resetJob = allJobs.first(where: { $0.id == job.id }) {
                    await run(resetJob, signIn: signIn, isRestart: true)
                }
                return
            }
            if let romError = error as? RomUploadError {
                update(id: job.id) { $0.state = .failed(romError.localizedDescription) }
                return
            }
            logger.error("ROM upload \(job.id) failed: \(error.localizedDescription)")
            update(id: job.id) { $0.state = .failed(error.localizedDescription) }
        }
    }

    private func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private func isCancelled(_ id: UUID) -> Bool {
        allJobs.first(where: { $0.id == id })?.state == .cancelled
    }

    /// Checked after every await in `run`, right before the next request. A job
    /// whose account is gone goes back to the queue and keeps its progress.
    private func hasStopped(_ job: RomUploadJob, signIn: Int) -> Bool {
        if isCancelled(job.id) { return true }
        guard maySend(job, signIn: signIn) else {
            update(id: job.id) { $0.state = .queued }
            return true
        }
        return false
    }

    private func progress(for job: RomUploadJob) -> Double {
        guard job.totalChunks > 0 else { return 0 }
        return Double(job.nextChunkIndex) / Double(job.totalChunks)
    }

    /// Reads one chunk's byte range into its own small temp file, since
    /// `uploadTask(with:fromFile:)` needs a file URL rather than an in-memory
    /// body for a transfer this size. `nonisolated` and `@concurrent` so this
    /// disk I/O, run once per chunk, never blocks the main actor.
    @concurrent
    nonisolated private static func makeChunkFile(fileURL: URL, index: Int, fileSize: Int64) async throws -> URL {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        let range = RomUploadChunkPlan.range(forChunk: index, fileSize: fileSize)
        try handle.seek(toOffset: UInt64(range.lowerBound))
        let length = Int(range.upperBound - range.lowerBound)
        let chunkData = try handle.read(upToCount: length) ?? Data()

        let chunkURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("rom-upload-chunk-\(UUID().uuidString)")
        try chunkData.write(to: chunkURL)
        return chunkURL
    }

    private func cleanUpStagedFile(for job: RomUploadJob) {
        stagingRepository.removeStagedFile(relativePath: job.stagedFilePath)
    }

    private func drop(_ job: RomUploadJob) {
        allJobs.removeAll { $0.id == job.id }
        store.remove(jobId: job.id)
    }

    private func update(id: UUID, _ mutate: (inout RomUploadJob) -> Void) {
        guard let index = allJobs.firstIndex(where: { $0.id == id }) else { return }
        mutate(&allJobs[index])
        store.replace(allJobs[index])
    }

    /// A mid-chunk progress tick: applied only while the job is still
    /// `.uploading`, and only if it is not behind what is already shown, so a
    /// callback that lands late (after the job finished, failed, or was
    /// cancelled) cannot resurrect it. Not persisted to the store, since
    /// `nextChunkIndex` already covers what a relaunch needs to resume from
    /// and a write per tick would hammer disk for no benefit.
    private func applyProgress(jobId: UUID, index: Int, chunkProgress: Double, totalChunks: Int) {
        guard let jobIndex = allJobs.firstIndex(where: { $0.id == jobId }),
              case .uploading(let currentProgress) = allJobs[jobIndex].state,
              totalChunks > 0 else { return }
        let completed = (Double(index) + chunkProgress) / Double(totalChunks)
        guard completed > currentProgress else { return }
        allJobs[jobIndex].state = .uploading(progress: completed)
    }

    // MARK: - Background task

    private func beginBackgroundTask() {
        guard backgroundTaskId == .invalid else { return }
        backgroundTaskId = UIApplication.shared.beginBackgroundTask(withName: "RomUpload") { [weak self] in
            self?.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTaskId != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskId)
        backgroundTaskId = .invalid
    }
}
