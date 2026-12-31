//
//  RommAPIClient.swift
//  romm
//
//  Created by Ilyas Hallak on 06.08.25.
//

import Foundation
import os

enum HTTPMethod: String {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case delete = "DELETE"
    case patch = "PATCH"
}

@MainActor
protocol PRommAPIClient {
    func makeRequest<T: Codable>(path: String, method: HTTPMethod, body: Data?, responseType: T.Type) async throws -> T
    func makeRequest(path: String, method: HTTPMethod, body: Data?) async throws -> Data
    func downloadFile(path: String, expectedSize: Int64, progressHandler: ((Int64, Int64, Double?) -> Void)?) async throws -> URL
    func multipartRequest(path: String, method: HTTPMethod, boundary: String, formData: Data, additionalHeaders: [String: String]?) async throws -> Data
    func get<T: Codable>(_ path: String, responseType: T.Type) async throws -> T
    func get(_ path: String) async throws -> Data
    func getBinary(_ path: String) async throws -> Data
    func post<RequestBody: Codable, ResponseType: Codable>(_ path: String, body: RequestBody, responseType: ResponseType.Type) async throws -> ResponseType
    func post(_ path: String, body: Data?) async throws -> Data
    func put<RequestBody: Codable, ResponseType: Codable>(_ path: String, body: RequestBody, responseType: ResponseType.Type) async throws -> ResponseType
    func put<RequestBody: Codable>(_ path: String, body: RequestBody) async throws -> Data
    func put(_ path: String, body: Data?) async throws -> Data
    func delete(_ path: String) async throws -> Data
    func getRomManual(romId: Int) async throws -> Manual?
    func getManualPDFData(manualURL: String) async throws -> Data
    func getRomDetails(id: Int) async throws -> DetailedRomSchema

    // ROM API Wrapper methods
    func getRoms(
        searchTerm: String?,
        platformId: Int?,
        limit: Int
    ) async throws -> CustomLimitOffsetPageSimpleRomSchema

    func getRomsWithFilters(
        searchTerm: String?,
        platformId: Int?,
        collectionId: Int?,
        limit: Int,
        offset: Int?,
        withCharIndex: Bool?,
        orderBy: String?,
        orderDir: String?,
        filters: RomFilters
    ) async throws -> CustomLimitOffsetPageSimpleRomSchema

    /// Bulk `rom_user` lookup for an exact set of ROM ids.
    func getRoms(byIds romIds: [Int]) async throws -> CustomLimitOffsetPageSimpleRomSchema

    // ROM Search API Wrapper methods
    func searchRomsWithOpenAPI(query: String) async throws -> CustomLimitOffsetPageSimpleRomSchema

    // Recommendations API Wrapper methods
    func getRecommendations(limit: Int) async throws -> [RecommendedRomSchema]

    // Collections API Wrapper methods
    func getCollections(limit: Int?, offset: Int?) async throws -> [CollectionSchema]
    func getCollection(id: Int) async throws -> CollectionSchema
    func getVirtualCollections(type: String, limit: Int?) async throws -> [VirtualCollectionSchema]
    func getSmartCollections() async throws -> [SmartCollectionSchema]
    func getVirtualCollection(id: String) async throws -> VirtualCollectionSchema
    func createCollection(name: String, description: String, isPublic: Bool, isFavorite: Bool, artwork: URL?) async throws -> CollectionSchema
    func updateCollection(id: Int, name: String, description: String, isPublic: Bool, romIds: [Int]?, artwork: URL?) async throws -> CollectionSchema
    func deleteCollection(id: Int) async throws -> String
    func addRomsToCollection(id: Int, romIds: [Int]) async throws -> CollectionSchema
    func removeRomsFromCollection(id: Int, romIds: [Int]) async throws -> CollectionSchema
    func getCurrentUser() async throws -> UserSchema
    func updateRetroAchievementsUsername(userId: Int, username: String) async throws -> UserSchema

    // Platforms API Wrapper methods
    func getPlatforms() async throws -> [PlatformSchema]
    func addPlatform(name: String, slug: String) async throws -> PlatformSchema
    func deletePlatform(id: Int) async throws -> String

    // Firmware API Wrapper methods
    func getPlatformFirmware(platformId: Int) async throws -> [FirmwareSchema]
    func downloadFirmwareContent(id: Int, fileName: String) async throws -> Data

    // Heartbeat API Wrapper methods
    func getHeartbeat() async throws -> HeartbeatResponse
    func getHeartbeat(from serverURL: String) async throws -> HeartbeatResponse
    /// Quick check with a few seconds budget, for work that must not wait on
    /// a server that is down or a device that is offline.
    func isServerReachable() async -> Bool

    // ROM user props
    func updateRomLastPlayed(id: Int) async throws -> RomUserSchema

    // Download request building
    /// Builds an authenticated URLRequest for downloading a file from a remote path,
    /// allowing callers outside the client to obtain a complete request with auth headers.
    func makeDownloadRequest(path: String) throws -> URLRequest

    /// Builds an authenticated URLRequest for one file of a ROM.
    ///
    /// - Parameters:
    ///   - fileId: The server's id of the file. A game folder comes as one ZIP
    ///     without it.
    ///   - usesLegacyContentPath: Which of the two content endpoints to ask.
    ///     Whether a download has to fall back to the legacy one is the caller's
    ///     decision, this only builds the path for it.
    func makeROMContentDownloadRequest(romId: Int, fileName: String, fileId: Int?, usesLegacyContentPath: Bool) throws -> URLRequest

    // Stats, Saves, States
    func getStats() async throws -> StatsReturn
    func getSaves(romId: Int) async throws -> [SaveSchema]
    func getStates(romId: Int) async throws -> [StateSchema]

    // Tasks
    func getTasksStatus() async throws -> [TaskStatusSchema]
    func startLibraryScan(_ request: ScanStartRequest) async throws

    // Saves sync
    func uploadSave(romId: Int, emulator: String?, slot: String?, deviceId: String?, sessionId: String?, autocleanup: Bool?, overwrite: Bool?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> SaveSchema
    func updateSave(id: Int, emulator: String?, deviceId: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> SaveSchema
    func downloadSave(id: Int, deviceId: String?, sessionId: String?) async throws -> Data
    func deleteSaves(ids: [Int]) async throws
    func confirmSaveDownloaded(id: Int, deviceId: String) async throws -> SaveSchema

    // States sync
    func uploadState(romId: Int, emulator: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> StateSchema
    func updateState(id: Int, emulator: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> StateSchema
    func downloadState(id: Int) async throws -> Data
    func deleteStates(ids: [Int]) async throws

    // Save-sync API (RomM 5.0+)
    func registerDevice(_ body: DeviceRegisterRequest) async throws -> DeviceSchema
    func negotiateSync(_ body: SyncNegotiateRequest) async throws -> SyncNegotiateResponse
    func completeSyncSession(sessionId: String, operationsCompleted: Int, operationsFailed: Int) async throws

    // Snapshot sync (RomM 5.5+)
    func getSaveChannels(romFileIds: [Int], deviceId: String?) async throws -> [ChannelSchema]
    func pushSnapshot(manifest: SnapshotManifest, parts: [SnapshotStatePart], deviceId: String?) async throws -> SnapshotPushResult

    // ROM upload (RomM 4.8.0+, chunked)
    func startRomUpload(platformId: Int, fileName: String, fileSize: Int64, totalChunks: Int) async throws -> String
    func uploadRomChunk(uploadId: String, index: Int, fileURL: URL, progressHandler: ((Double) -> Void)?) async throws
    func completeRomUpload(uploadId: String) async throws
    func cancelRomUpload(uploadId: String) async throws
}

enum APIClientError: LocalizedError {
    case noConfiguration
    case noCredentials
    case invalidURL(String)
    case authenticationRequired
    case networkError(Error)
    case invalidResponse(Int, String)
    case decodingError(Error)
    case cloudflareProtection(String)
    /// HTTP 409. The sync API uses this specifically to mean a slot moved on
    /// since this device's last sync, so callers need to tell it apart from a
    /// generic failure instead of counting it as one.
    case conflict(String)

    var errorDescription: String? {
        switch self {
        case .noConfiguration:
            return "No configuration found - please complete setup"
        case .noCredentials:
            return "No authentication credentials found - please setup login"
        case .invalidURL(let url):
            return "Invalid URL: \(url)"
        case .authenticationRequired:
            return "Authentication required - please check credentials"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .invalidResponse(let code, let message):
            return "Server error (\(code)): \(message)"
        case .decodingError(let error):
            return "Data decoding error: \(error.localizedDescription)"
        case .cloudflareProtection:
            return "Server is protected by Cloudflare - browser authentication required"
        case .conflict(let message):
            return "Conflict: \(message)"
        }
    }
}

// MARK: - Core Client

class RommAPIClient: PRommAPIClient {
    static let shared = RommAPIClient()

    let tokenProvider: PTokenProvider
    let urlSession: URLSession
    let logger = Logger.network
    private let sessionDelegate = PrivateNetworkURLSessionDelegate()
    private let requestTimeout: TimeInterval

    /// - Parameters:
    ///   - waitsForConnectivity: False makes a request fail at once while
    ///     offline, where it would otherwise wait up to an hour.
    ///   - requestTimeout: How long the server may stay silent, in seconds.
    init(tokenProvider: PTokenProvider = TokenProvider(),
         urlSession: URLSession? = nil,
         waitsForConnectivity: Bool = true,
         requestTimeout: TimeInterval = 30) {
        self.tokenProvider = tokenProvider
        self.requestTimeout = requestTimeout

        if let urlSession = urlSession {
            self.urlSession = urlSession
        } else {
            let configuration = URLSessionConfiguration.authenticated
            configuration.timeoutIntervalForRequest = requestTimeout
            configuration.timeoutIntervalForResource = 60 * 60
            configuration.waitsForConnectivity = waitsForConnectivity
            configuration.allowsCellularAccess = true
            configuration.allowsExpensiveNetworkAccess = true
            configuration.allowsConstrainedNetworkAccess = true
            self.urlSession = URLSession(configuration: configuration, delegate: sessionDelegate, delegateQueue: nil)
        }
    }

    // No-op after OpenAPI removal – credentials are read fresh on each request
    func invalidateConfiguration() {}

    // MARK: - makeRequest (generic)

    func makeRequest<T: Codable>(path: String, method: HTTPMethod, body: Data? = nil, responseType: T.Type) async throws -> T {
        let data = try await makeRequest(path: path, method: method, body: body)
        do {
            return try JSONDecoder().decode(responseType, from: data)
        } catch {
            let responsePreview = String(data: data.prefix(200), encoding: .utf8) ?? "Binary data"
            logger.error("Decoding error for \(responseType) at path \(path): \(error)")
            logger.error("Response data preview: \(responsePreview)")
            throw APIClientError.decodingError(error)
        }
    }

    // MARK: - makeRequest (raw Data)

    func makeRequest(path: String, method: HTTPMethod, body: Data? = nil) async throws -> Data {
        let measurement = PerformanceMeasurement(operation: "\(method.rawValue) \(path)")
        logger.logNetworkRequest(method: method.rawValue, url: path)

        let url = try buildURL(path: path)
        let authHeader = try makeAuthHeader()

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = requestTimeout

        if let body {
            request.httpBody = body
            logger.debug("Request body size: \(body.count) bytes")
        }

        logger.info("Request URL: \(url.absoluteString)")

        do {
            let (data, response) = try await urlSession.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse else {
                logger.error("Invalid response type")
                throw APIClientError.networkError(URLError(.badServerResponse))
            }

            logger.logNetworkRequest(method: method.rawValue, url: path, statusCode: httpResponse.statusCode)
            logger.debug("Response data size: \(data.count) bytes")

            switch httpResponse.statusCode {
            case 200...299:
                measurement.end()
                return data
            case 401:
                logger.warning("Authentication failed - invalid credentials")
                NotificationCenter.default.post(name: .sessionExpired, object: self)
                throw APIClientError.authenticationRequired
            case 403:
                let msg = String(data: data, encoding: .utf8) ?? "Forbidden"

                // Check if this is a Cloudflare challenge
                if isCloudflareChallenge(response: httpResponse, body: msg) {
                    logger.warning("Cloudflare protection detected")
                    throw APIClientError.cloudflareProtection(msg)
                }

                // 403 is a regular error, never a logout trigger. Only 401 means the
                // credentials themselves are rejected.
                logger.error("Forbidden (\(httpResponse.statusCode)): \(msg)")
                throw APIClientError.invalidResponse(httpResponse.statusCode, msg)
            case 409:
                let msg = String(data: data, encoding: .utf8) ?? "Conflict"
                logger.warning("Conflict (409): \(msg)")
                throw APIClientError.conflict(msg)
            case 400...499:
                let msg = String(data: data, encoding: .utf8) ?? "Client error"
                logger.error("Client error (\(httpResponse.statusCode)): \(msg)")
                throw APIClientError.invalidResponse(httpResponse.statusCode, msg)
            case 500...599:
                let msg = String(data: data, encoding: .utf8) ?? "Server error"
                logger.error("Server error (\(httpResponse.statusCode)): \(msg)")
                throw APIClientError.invalidResponse(httpResponse.statusCode, msg)
            default:
                let msg = String(data: data, encoding: .utf8) ?? "Unknown error"
                logger.error("Unexpected status (\(httpResponse.statusCode)): \(msg)")
                throw APIClientError.invalidResponse(httpResponse.statusCode, msg)
            }
        } catch let error as URLError {
            logger.logNetworkError(method: method.rawValue, url: path, error: error)
            
            // Check if this might be a Cloudflare issue based on error type
            if error.code == .networkConnectionLost || 
               error.code == .cannotConnectToHost ||
               error.code == .notConnectedToInternet {
                logger.warning("⚠️ Connection error that might indicate Cloudflare protection: \(error.code)")
            }
            
            throw APIClientError.networkError(error)
        } catch let error as APIClientError {
            throw error
        } catch {
            logger.logNetworkError(method: method.rawValue, url: path, error: error)
            throw APIClientError.networkError(error)
        }
    }

    // MARK: - makeDownloadRequest

    func makeDownloadRequest(path: String) throws -> URLRequest {
        let url = try buildURL(path: path)
        let authHeader = try makeAuthHeader()

        var request = URLRequest(url: url)
        request.httpMethod = HTTPMethod.get.rawValue
        request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 60.0

        logger.debug("Download URL: \(url.absoluteString)")
        #if DEBUG
        logger.debug("Download Auth header (debug-only): \(authHeader)")
        #endif

        return request
    }

    func makeROMContentDownloadRequest(romId: Int, fileName: String, fileId: Int?, usesLegacyContentPath: Bool) throws -> URLRequest {
        try makeDownloadRequest(
            path: Self.romContentPath(
                romId: romId,
                fileName: fileName,
                fileId: fileId,
                usesLegacyContentPath: usesLegacyContentPath
            )
        )
    }

    /// RomM 5.1 serves every file of a ROM under its own name, RomM 5.0 only
    /// knows the bare content endpoint and picks the file itself.
    ///
    /// Static and nonisolated so test doubles of the client can compose the same
    /// path instead of inventing one of their own.
    nonisolated static func romContentPath(romId: Int, fileName: String, fileId: Int?, usesLegacyContentPath: Bool) -> String {
        let query = fileId.map { "?file_ids=\($0)" } ?? ""
        guard !usesLegacyContentPath else { return "api/roms/\(romId)/content\(query)" }
        return "api/roms/\(romId)/content/\(encodePathComponent(fileName))\(query)"
    }

    /// Percent encodes one path component. `urlPathAllowed` lets slashes through,
    /// which would turn a file name into two components, so it is taken out.
    private nonisolated static func encodePathComponent(_ value: String) -> String {
        var allowedCharacterSet = CharacterSet.urlPathAllowed
        allowedCharacterSet.remove(charactersIn: "/")
        return value.addingPercentEncoding(withAllowedCharacters: allowedCharacterSet) ?? value
    }

    // MARK: - downloadFile

    /// - Parameters:
    ///   - expectedSize: Size the caller already knows, e.g. from the ROM metadata.
    ///     Used as the total whenever the response announces none, which RomM does
    ///     for archives it builds on the fly. Pass 0 if unknown.
    ///   - progressHandler: Called with `(bytesWritten, totalBytesExpected, bytesPerSecond)`.
    ///     The bytes are counted as they are written here, not taken from the system's
    ///     progress reporting. A non-positive total means the size is unknown; the rate
    ///     is nil until enough time has passed to measure one.
    func downloadFile(
        path: String,
        expectedSize: Int64 = 0,
        progressHandler: ((Int64, Int64, Double?) -> Void)? = nil
    ) async throws -> URL {
        let measurement = PerformanceMeasurement(operation: "DOWNLOAD \(path)")
        logger.logNetworkRequest(method: HTTPMethod.get.rawValue, url: path)

        let request = try makeDownloadRequest(path: path)

        // Streamed through a data task so the bytes can be counted here as they
        // are written. The system's own progress reporting is unusable when the
        // server announces no size, which RomM does whenever it builds the
        // archive on the fly.
        let stagingURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("romm-download-\(UUID().uuidString)")
        let progressDelegate = DownloadProgressDelegate(
            destinationURL: stagingURL,
            fallbackExpectedSize: expectedSize,
            progressHandler: progressHandler
        )
        let downloadSession = URLSession(
            configuration: urlSession.configuration,
            delegate: progressDelegate,
            delegateQueue: nil
        )
        defer { downloadSession.finishTasksAndInvalidate() }

        let tempURL: URL
        let response: URLResponse
        do {
            (tempURL, response) = try await withCheckedThrowingContinuation { continuation in
                progressDelegate.completion = { continuation.resume(with: $0) }
                downloadSession.dataTask(with: request).resume()
            }
        } catch {
            try? FileManager.default.removeItem(at: stagingURL)
            logger.logNetworkError(method: HTTPMethod.get.rawValue, url: path, error: error)
            if let urlError = error as? URLError {
                throw APIClientError.networkError(urlError)
            }
            throw APIClientError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            try? FileManager.default.removeItem(at: tempURL)
            logger.error("Invalid download response type")
            throw APIClientError.networkError(URLError(.badServerResponse))
        }

        logger.logNetworkRequest(method: HTTPMethod.get.rawValue, url: path, statusCode: httpResponse.statusCode)
        let headerKeys = ["Content-Length", "Content-Type", "Content-Encoding", "Transfer-Encoding", "Location", "Server", "X-Accel-Redirect"]
        let headerDump = headerKeys.compactMap { key -> String? in
            guard let value = httpResponse.value(forHTTPHeaderField: key) else { return nil }
            return "\(key)=\(value)"
        }.joined(separator: " | ")
        logger.info("Download response headers: \(headerDump)")
        // Size comes from the file attributes rather than reading the file in:
        // a ROM can be several gigabytes and logging must not pull that into memory.
        let attributes = try? FileManager.default.attributesOfItem(atPath: tempURL.path)
        let receivedBytes = attributes?[.size] as? Int64 ?? 0
        logger.info("Download body bytes received: \(receivedBytes)")

        switch httpResponse.statusCode {
        case 200...299:
            // The URLSession temp file carries no meaningful extension, so derive it
            // from the Content-Disposition filename (falling back to the requested
            // path, then the temp file) to preserve e.g. `.zip` for archive ROMs.
            let contentDisposition = httpResponse.value(forHTTPHeaderField: "Content-Disposition")
            let fileExtension = DownloadFilename.fileExtension(
                contentDisposition: contentDisposition,
                requestedPath: path,
                tempURL: tempURL
            )
            var persistentURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
            if !fileExtension.isEmpty {
                persistentURL.appendPathExtension(fileExtension)
            }
            do {
                try FileManager.default.moveItem(at: tempURL, to: persistentURL)
            } catch {
                logger.error("Failed to persist download temp file: \(error)")
                throw APIClientError.networkError(URLError(.cannotCreateFile))
            }
            measurement.end()
            return persistentURL

        case 401:
            try? FileManager.default.removeItem(at: tempURL)
            logger.warning("Authentication failed during download")
            NotificationCenter.default.post(name: .sessionExpired, object: self)
            throw APIClientError.authenticationRequired

        case 400...599:
            // Error bodies are never streamed to disk, the delegate keeps them.
            let message: String
            if let serverMessage = String(data: progressDelegate.errorBody.prefix(500), encoding: .utf8),
               !serverMessage.isEmpty {
                message = serverMessage
            } else {
                message = "Download request failed"
            }
            try? FileManager.default.removeItem(at: tempURL)
            logger.error("Download failed (\(httpResponse.statusCode)): \(message)")
            throw APIClientError.invalidResponse(httpResponse.statusCode, message)

        default:
            try? FileManager.default.removeItem(at: tempURL)
            let message = "Unexpected status code: \(httpResponse.statusCode)"
            logger.error(message)
            throw APIClientError.invalidResponse(httpResponse.statusCode, message)
        }
    }

    // MARK: - multipartRequest

    func multipartRequest(
        path: String,
        method: HTTPMethod,
        boundary: String,
        formData: Data,
        additionalHeaders: [String: String]? = nil
    ) async throws -> Data {
        let measurement = PerformanceMeasurement(operation: "\(method.rawValue) \(path) [multipart]")
        logger.logNetworkRequest(method: method.rawValue, url: path)

        let url = try buildURL(path: path)
        let authHeader = try makeAuthHeader()

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 60.0
        additionalHeaders?.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = formData

        do {
            let (data, response) = try await urlSession.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse else {
                logger.error("Invalid multipart response type")
                throw APIClientError.networkError(URLError(.badServerResponse))
            }

            logger.logNetworkRequest(method: method.rawValue, url: path, statusCode: httpResponse.statusCode)

            switch httpResponse.statusCode {
            case 200...299:
                measurement.end()
                return data
            case 401:
                logger.warning("Authentication failed for multipart request")
                NotificationCenter.default.post(name: .sessionExpired, object: self)
                throw APIClientError.authenticationRequired
            case 403:
                let msg = String(data: data, encoding: .utf8) ?? "Forbidden"

                if isCloudflareChallenge(response: httpResponse, body: msg) {
                    logger.warning("Cloudflare protection detected on multipart request")
                    throw APIClientError.cloudflareProtection(msg)
                }

                // 403 is a regular error, never a logout trigger. Only 401 means the
                // credentials themselves are rejected.
                logger.error("Multipart forbidden (\(httpResponse.statusCode)): \(msg)")
                throw APIClientError.invalidResponse(httpResponse.statusCode, msg)
            case 409:
                let msg = String(data: data, encoding: .utf8) ?? "Conflict"
                logger.warning("Multipart conflict (409): \(msg)")
                throw APIClientError.conflict(msg)
            case 400...499:
                let msg = String(data: data, encoding: .utf8) ?? "Client error"
                logger.error("Multipart client error (\(httpResponse.statusCode)): \(msg)")
                throw APIClientError.invalidResponse(httpResponse.statusCode, msg)
            case 500...599:
                let msg = String(data: data, encoding: .utf8) ?? "Server error"
                logger.error("Multipart server error (\(httpResponse.statusCode)): \(msg)")
                throw APIClientError.invalidResponse(httpResponse.statusCode, msg)
            default:
                let msg = String(data: data, encoding: .utf8) ?? "Unknown error"
                logger.error("Multipart unexpected status (\(httpResponse.statusCode)): \(msg)")
                throw APIClientError.invalidResponse(httpResponse.statusCode, msg)
            }
        } catch let error as URLError {
            logger.logNetworkError(method: method.rawValue, url: path, error: error)
            throw APIClientError.networkError(error)
        } catch let error as APIClientError {
            throw error
        } catch {
            logger.logNetworkError(method: method.rawValue, url: path, error: error)
            throw APIClientError.networkError(error)
        }
    }

    // MARK: - Convenience Methods

    func get<T: Codable>(_ path: String, responseType: T.Type) async throws -> T {
        try await makeRequest(path: path, method: .get, responseType: responseType)
    }

    func get(_ path: String) async throws -> Data {
        try await makeRequest(path: path, method: .get)
    }

    func getBinary(_ path: String) async throws -> Data {
        let url = try buildURL(path: path)
        let authHeader = try makeAuthHeader()
        var request = URLRequest(url: url)
        request.httpMethod = HTTPMethod.get.rawValue
        request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30.0
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIClientError.networkError(URLError(.badServerResponse)) }
        switch http.statusCode {
        case 200...299: return data
        case 401:
            NotificationCenter.default.post(name: .sessionExpired, object: self)
            throw APIClientError.authenticationRequired
        default:
            let msg = String(data: data.prefix(500), encoding: .utf8) ?? "Error"
            throw APIClientError.invalidResponse(http.statusCode, msg)
        }
    }

    func post<RequestBody: Codable, ResponseType: Codable>(
        _ path: String,
        body: RequestBody,
        responseType: ResponseType.Type
    ) async throws -> ResponseType {
        let jsonData = try JSONEncoder().encode(body)
        return try await makeRequest(path: path, method: .post, body: jsonData, responseType: responseType)
    }

    func post(_ path: String, body: Data? = nil) async throws -> Data {
        try await makeRequest(path: path, method: .post, body: body)
    }

    func put<RequestBody: Codable, ResponseType: Codable>(
        _ path: String,
        body: RequestBody,
        responseType: ResponseType.Type
    ) async throws -> ResponseType {
        let jsonData = try JSONEncoder().encode(body)
        return try await makeRequest(path: path, method: .put, body: jsonData, responseType: responseType)
    }

    func put<RequestBody: Codable>(_ path: String, body: RequestBody) async throws -> Data {
        let jsonData = try JSONEncoder().encode(body)
        return try await makeRequest(path: path, method: .put, body: jsonData)
    }

    func put(_ path: String, body: Data? = nil) async throws -> Data {
        try await makeRequest(path: path, method: .put, body: body)
    }

    func delete(_ path: String) async throws -> Data {
        try await makeRequest(path: path, method: .delete)
    }

    // MARK: - Internal Helpers

    func buildURL(path: String) throws -> URL {
        guard let serverURL = tokenProvider.getServerURL() else {
            logger.error("No server URL configured")
            throw APIClientError.noConfiguration
        }
        let cleanServerURL = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let cleanPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let fullURLString = "\(cleanServerURL)/\(cleanPath)"
        guard let url = URL(string: fullURLString) else {
            logger.error("Invalid URL: \(fullURLString)")
            throw APIClientError.invalidURL(fullURLString)
        }
        return url
    }

    func makeAuthHeader() throws -> String {
        let authMethod = tokenProvider.getAuthMethod()
        switch authMethod {
        case .clientToken, .deviceFlow:
            // Browser device-flow yields a bound client token, stored and used
            // exactly like a pasted client token (Bearer auth).
            guard let token = tokenProvider.getClientToken() else {
                logger.error("No client token available")
                throw APIClientError.noCredentials
            }
            return "Bearer \(token)"
        case .classic:
            guard let username = tokenProvider.getUsername(),
                  let password = tokenProvider.getPassword() else {
                logger.error("No authentication credentials available")
                throw APIClientError.noCredentials
            }
            let loginString = "\(username):\(password)"
            guard let loginData = loginString.data(using: .utf8) else {
                logger.error("Failed to encode credentials")
                throw APIClientError.authenticationRequired
            }
            return "Basic \(loginData.base64EncodedString())"
        }
    }

    func withQuery(_ path: String, _ params: [(String, String?)]) -> String {
        let parts = params.compactMap { key, value -> String? in
            guard let value else { return nil }
            return "\(key)=\(value.addingURLFormValueEncoding())"
        }
        guard !parts.isEmpty else { return path }
        return "\(path)?\(parts.joined(separator: "&"))"
    }

    // MARK: - Cloudflare Detection

    func isCloudflareChallenge(response: HTTPURLResponse, body: String) -> Bool {
        // Check for Cloudflare-specific headers
        let hasCFHeaders = response.allHeaderFields.keys.contains { key in
            guard let headerName = key as? String else { return false }
            return headerName.lowercased().starts(with: "cf-")
        }

        // Check server header
        let serverHeader = (response.allHeaderFields["Server"] as? String)?.lowercased()
        let isCloudflareServer = serverHeader?.contains("cloudflare") == true

        // Check body content for Cloudflare challenge page markers
        let bodyLower = body.lowercased()
        let hasChallengePage = bodyLower.contains("just a moment") ||
                              bodyLower.contains("checking your browser") ||
                              bodyLower.contains("challenge-platform") ||
                              bodyLower.contains("cf-browser-verification") ||
                              (bodyLower.contains("<!doctype html>") && hasCFHeaders)

        let isCloudflare = (hasCFHeaders || isCloudflareServer) && hasChallengePage

        if isCloudflare {
            logger.warning("🔒 Cloudflare challenge detected!")
            logger.debug("CF Headers: \(hasCFHeaders), CF Server: \(isCloudflareServer), Challenge Page: \(hasChallengePage)")
        }

        return isCloudflare
    }

}

extension NSNotification.Name {
    /// Posted when the server rejects the stored credentials.
    static let sessionExpired = NSNotification.Name("SessionExpired")
}
