//
//  KingfisherCacheManager.swift
//  romm
//
//  Created by Ilyas Hallak on 27.08.25.
//

import Foundation
import Kingfisher
import UIKit

// MARK: - Kingfisher Configuration Manager

class KingfisherCacheManager: ObservableObject {
    static let shared = KingfisherCacheManager()
    
    private let settings = ImageCacheSettings.shared

    private var authModifier: CoverAuthModifier?

    /// Cover images are decoded at two sizes so list cells don't evict the memory cache.
    enum CoverImageTier {
        /// List rows and grid cards.
        case thumbnail
        /// Detail hero, screenshots and sheets.
        case full

        /// Downsampling target in points. Both tiers produce their own cache key, which is
        /// intentional: `.cacheOriginalImage` lets the second tier be derived locally instead
        /// of costing another network download.
        var downsampleSize: CGSize {
            switch self {
            case .thumbnail: return CGSize(width: 300, height: 300)
            case .full: return CGSize(width: 600, height: 600)
            }
        }

        /// Short, stable name used to keep the prefetch bookkeeping apart per tier.
        var identifier: String {
            switch self {
            case .thumbnail: return "thumbnail"
            case .full: return "full"
            }
        }
    }

    /// Shared downsampling target so on-demand loads and prefetch produce the same cache key.
    static let downsampleSize = CoverImageTier.full.downsampleSize

    /// Timeout for a single cover download, used for the downloader and its session configuration.
    private static let downloadTimeout: TimeInterval = 30.0

    /// The server thumbnails are 240x360, so a decoded cover costs about 350 KB. Together with
    /// the count limit below that keeps roughly 500 covers resident, which is many screens worth
    /// of scrolling in either direction. The detail tier is the expensive one at around 2 MB.
    private static let memoryCacheLimitBytes = 180 * 1024 * 1024

    /// The prefetch may use most of the connection budget, because visible cells request their
    /// cover with a higher task priority and therefore overtake the queued prefetch downloads.
    private static let maxConcurrentPrefetchDownloads = 6

    /// The RomM server speaks HTTP/1.1, so every parallel request needs its own connection and
    /// `httpMaximumConnectionsPerHost` is a hard cap for the whole app. Measured against a real
    /// server, throughput stops improving above 8 connections.
    private static let maxConnectionsPerHost = 8

    /// Requests are queued once the connection budget is used up, so the caller has to say
    /// whether the image is needed right now or only soon.
    enum LoadPriority {
        /// A cell the user is looking at right now.
        case visible
        /// Warming the cache ahead of the scroll.
        case prefetch

        var taskPriority: Float {
            switch self {
            case .visible: return URLSessionTask.highPriority
            case .prefetch: return URLSessionTask.lowPriority
            }
        }
    }

    /// Image options shared between CachedKFImage and prefetching so both hit the same cache entry.
    ///
    /// The priority only ends up on the `URLSessionTask`, it is not part of the cache key, so a
    /// prefetched cover and a visible cell still share one entry.
    static func imageOptions(for tier: CoverImageTier, priority: LoadPriority = .visible) -> KingfisherOptionsInfo {
        [
            .diskCacheExpiration(.days(30)),
            .backgroundDecode,
            .scaleFactor(UIScreen.main.scale),
            .processor(DownsamplingImageProcessor(size: tier.downsampleSize)),
            .cacheOriginalImage,
            .downloadPriority(priority.taskPriority)
        ]
    }

    /// Image options shared between CachedKFImage and prefetching so both hit the same cache entry.
    static var sharedImageOptions: KingfisherOptionsInfo {
        imageOptions(for: .full)
    }

    // MARK: - Prefetch State

    /// Guards the prefetch bookkeeping, which is touched from the main actor and from
    /// Kingfisher's completion handlers.
    private let prefetchLock = NSLock()

    /// Cache keys (per tier) that were already requested, so scrolling back and forth does not
    /// start the same prefetch over and over.
    private var requestedPrefetchKeys = Set<String>()

    /// Kingfisher does not retain a prefetcher, so we keep it alive until its completion fires.
    private var activePrefetchers = [UUID: ImagePrefetcher]()

    private var memoryWarningObserver: NSObjectProtocol?

    /// The downloader session may only be replaced once, see `configureDownloaderSessionIfNeeded()`.
    private var didConfigureDownloaderSession = false

    private init() {
        configureKingfisher()
    }

    deinit {
        if let memoryWarningObserver {
            NotificationCenter.default.removeObserver(memoryWarningObserver)
        }
    }
    
    func configureKingfisher() {
        // Configure memory cache with reasonable defaults (not user-configurable)
        ImageCache.default.memoryStorage.config.totalCostLimit = Self.memoryCacheLimitBytes
        ImageCache.default.memoryStorage.config.countLimit = 500

        // Configure disk cache with size limit AND expiry
        ImageCache.default.diskStorage.config.sizeLimit = UInt(settings.diskCacheLimitBytes)
        ImageCache.default.diskStorage.config.expiration = .seconds(settings.diskCacheExpirySeconds)

        // Configure downloader
        ImageDownloader.default.downloadTimeout = Self.downloadTimeout

        // updateSettings() runs this again, so the session has to stay a one-time assignment.
        configureDownloaderSessionIfNeeded()

        // Configure default options for KingfisherManager
        KingfisherManager.shared.defaultOptions = [
            .diskCacheExpiration(.seconds(settings.diskCacheExpirySeconds)),
            .backgroundDecode,
            .scaleFactor(UIScreen.main.scale),
            .cacheOriginalImage
        ]

        // updateSettings() runs this again, so the observer has to stay a one-time registration.
        registerMemoryWarningObserverIfNeeded()

        Logger.general.info("🖼️ Kingfisher configured: Memory=\(Self.memoryCacheLimitBytes / 1024 / 1024)MB, Disk=\(settings.diskCacheLimitBytes / 1024 / 1024)MB, Expiry=\(settings.diskCacheExpirySeconds / 86400)d")
    }

    /// Raises the connection budget of Kingfisher's downloader.
    ///
    /// Mutating `sessionConfiguration.httpMaximumConnectionsPerHost` in place has no effect:
    /// `URLSessionConfiguration` is a reference type, so writing through the reference never
    /// triggers the `didSet` that rebuilds the session, and the session keeps the configuration
    /// it was built with. Only assigning a freshly built configuration works.
    ///
    /// That assignment invalidates the running session and cancels every download in flight, so
    /// it must happen exactly once even though `configureKingfisher()` runs on every settings
    /// change.
    private func configureDownloaderSessionIfNeeded() {
        guard !didConfigureDownloaderSession else { return }
        didConfigureDownloaderSession = true

        // `.ephemeral` is Kingfisher's own default, the downloader must not use a persistent
        // URL cache next to the image cache. Cover requests carry the same auth header as the
        // API client, so they need the same cookie-free configuration to pass 5.3's CSRF check.
        let configuration = URLSessionConfiguration.ephemeral.withoutCookies()
        configuration.httpMaximumConnectionsPerHost = Self.maxConnectionsPerHost
        configuration.timeoutIntervalForRequest = Self.downloadTimeout
        ImageDownloader.default.sessionConfiguration = configuration
    }

    private func registerMemoryWarningObserverIfNeeded() {
        guard memoryWarningObserver == nil else { return }

        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Emulator cores need a lot of RAM, so images are the first thing to give up.
            self?.cancelPrefetching()
            self?.clearMemoryCache()
        }
    }
    
    func updateSettings() {
        configureKingfisher()
        // Let Kingfisher handle cache management automatically
    }
    
    func clearMemoryCache() {
        ImageCache.default.clearMemoryCache()
    }
    
    func clearDiskCache() {
        ImageCache.default.clearDiskCache()
    }
    
    func clearAllCaches() {
        ImageCache.default.clearCache()
    }
    
    func getCacheUsage() -> (memory: Int, disk: Int) {
        // Memory cache: Kingfisher doesn't expose actual memory usage
        // We return 0 since memory cache is transient and not measurable
        let memoryUsed = 0
        
        // For disk cache, we return the last calculated value
        let diskUsed = lastCalculatedDiskSize
        
        return (memory: memoryUsed, disk: diskUsed)
    }
    
    private var lastCalculatedDiskSize: Int = 0
    
    func getCacheUsageAsync(completion: @escaping (Int, Int) -> Void) {
        // Memory cache is transient and not measurable
        let memoryUsed = 0
        
        ImageCache.default.calculateDiskStorageSize { [weak self] result in
            let diskUsed = switch result {
            case .success(let size): Int(size)
            case .failure(_): 0
            }

            Task { @MainActor in
                guard let self else { return }
                // Store the calculated disk size for sync access
                self.lastCalculatedDiskSize = diskUsed

                // Log cache usage but don't force cleanup - let Kingfisher handle it
                let limitBytes = self.settings.diskCacheLimitBytes
                if diskUsed > limitBytes {
                    print("ℹ️ Cache usage: \(diskUsed) bytes (limit: \(limitBytes) bytes)")
                }

                completion(memoryUsed, diskUsed)
            }
        }
    }
    
    // MARK: - Prefetching

    /// Existing call sites prefetch list and grid covers, so they stay on the thumbnail tier.
    func preloadImages(urls: [URL]) {
        prefetch(urls: urls, tier: .thumbnail)
    }

    /// Warms the cache for the given URLs in the given tier.
    ///
    /// URLs that were already requested for the same tier are skipped, and the prefetcher is
    /// retained until its completion handler fires, since Kingfisher does not keep it alive.
    func prefetch(urls: [URL], tier: CoverImageTier) {
        guard settings.preloadEnabled, !urls.isEmpty else { return }

        let pendingURLs = claimPrefetchURLs(urls, tier: tier)
        guard !pendingURLs.isEmpty else { return }

        var options = Self.imageOptions(for: tier, priority: .prefetch)
        if let authModifier {
            options.append(.requestModifier(authModifier))
        }

        let token = UUID()
        let prefetcher = ImagePrefetcher(
            urls: pendingURLs,
            options: options,
            completionHandler: { [weak self] _, failedResources, _ in
                self?.finishPrefetching(token: token, failedResources: failedResources, tier: tier)
            }
        )
        prefetcher.maxConcurrentDownloads = Self.maxConcurrentPrefetchDownloads

        // Retain before starting, the completion handler may fire as soon as start() is called.
        prefetchLock.lock()
        activePrefetchers[token] = prefetcher
        prefetchLock.unlock()

        prefetcher.start()
    }

    /// Stops every running prefetcher and forgets what was requested, so a later scroll can
    /// start over. Used on memory warnings.
    func cancelPrefetching() {
        prefetchLock.lock()
        let running = Array(activePrefetchers.values)
        activePrefetchers.removeAll()
        requestedPrefetchKeys.removeAll()
        prefetchLock.unlock()

        running.forEach { $0.stop() }
    }

    /// Reserves the dedup keys and returns only the URLs that are not requested yet.
    private func claimPrefetchURLs(_ urls: [URL], tier: CoverImageTier) -> [URL] {
        prefetchLock.lock()
        defer { prefetchLock.unlock() }

        return urls.filter { requestedPrefetchKeys.insert(Self.prefetchKey(for: $0.cacheKey, tier: tier)).inserted }
    }

    private func finishPrefetching(token: UUID, failedResources: [any Resource], tier: CoverImageTier) {
        prefetchLock.lock()
        activePrefetchers[token] = nil
        // Failures stay retryable, otherwise a single flaky response hides a cover for good.
        for resource in failedResources {
            requestedPrefetchKeys.remove(Self.prefetchKey(for: resource.cacheKey, tier: tier))
        }
        prefetchLock.unlock()
    }

    private static func prefetchKey(for cacheKey: String, tier: CoverImageTier) -> String {
        "\(tier.identifier)|\(cacheKey)"
    }
    
    // MARK: - Cache Management
    
    private func checkAndCleanCacheIfNeeded() {
        // Only clean expired cache - no aggressive cleanup
        ImageCache.default.cleanExpiredDiskCache()
    }
    
    private func cleanCacheToLimit() {
        // Only clean expired cache - don't be aggressive
        ImageCache.default.cleanExpiredDiskCache()
        
        // Don't clear entire cache - let Kingfisher handle it automatically
        // The size limit in configureKingfisher() will handle automatic cleanup
    }
    
    func forceCacheCleanup() {
        cleanCacheToLimit()
    }

    // MARK: - Auth

    func configureAuth(tokenProvider: PTokenProvider) {
        let modifier = CoverAuthModifier(tokenProvider: tokenProvider)
        self.authModifier = modifier
        KingfisherManager.shared.defaultOptions += [.requestModifier(modifier)]
    }
}

/// Adds the auth header to cover requests for the active server. Kingfisher
/// asks from its own queue, the token provider belongs to the main actor.
@MainActor
private final class CoverAuthModifier: AsyncImageDownloadRequestModifier {
    private let tokenProvider: PTokenProvider

    init(tokenProvider: PTokenProvider) {
        self.tokenProvider = tokenProvider
    }

    nonisolated var onDownloadTaskStarted: (@Sendable (Kingfisher.DownloadTask?) -> Void)? { nil }

    nonisolated func modified(for request: URLRequest) async -> URLRequest? {
        await authorized(request)
    }

    private func authorized(_ request: URLRequest) -> URLRequest {
        // The host is read per request: at launch there may be no server yet,
        // and the app can switch to the alternative address at any time.
        guard let serverURL = tokenProvider.getServerURL() else { return request }
        var r = request

        // Covers loaded before an endpoint switch still point at the old address; rebase
        // the request onto the active one so it actually reaches a live host.
        if let requestURL = r.url {
            r.url = ServerURLRebaser.rebase(
                requestURL,
                activeBaseURL: serverURL,
                knownBaseURLs: tokenProvider.getKnownServerURLs()
            )
        }

        guard let serverHost = URL(string: serverURL)?.host,
              r.url?.host == serverHost else { return r }
        let authMethod = tokenProvider.getAuthMethod()
        switch authMethod {
        case .clientToken, .deviceFlow:
            if let token = tokenProvider.getClientToken() {
                r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
        case .classic:
            if let username = tokenProvider.getUsername(),
               let password = tokenProvider.getPassword(),
               let data = "\(username):\(password)".data(using: .utf8) {
                r.setValue("Basic \(data.base64EncodedString())", forHTTPHeaderField: "Authorization")
            }
        }
        return r
    }
}
