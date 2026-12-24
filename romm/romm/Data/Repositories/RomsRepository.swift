//
//  RomsRepository.swift
//  romm
//
//  Created by Ilyas Hallak on 06.08.25.
//

import Foundation

class RomsRepository: PRomsRepository {
    private let apiClient: PRommAPIClient
    private let tokenProvider: PTokenProvider
    private let logger = Logger.data

    /// Resolves the relative cover paths against the server. Computed on purpose, the server URL
    /// can still change after the repository was built, for example right after the setup.
    private var coverResolver: CoverURLResolver {
        CoverURLResolver(serverURL: tokenProvider.getServerURL())
    }

    init(apiClient: PRommAPIClient, tokenProvider: PTokenProvider = TokenProvider()) {
        self.apiClient = apiClient
        self.tokenProvider = tokenProvider
    }
    
    /// Newer servers also group other sorts, by year for example, and name those
    /// groups in the same index.
    private static func hasLetters(_ orderBy: String?) -> Bool {
        (orderBy ?? "name") == "name"
    }

    func getRoms(platformId: Int?, searchTerm: String?, limit: Int, offset: Int = 0, orderBy: String? = nil, orderDir: String? = nil, collectionId: Int? = nil) async throws -> PaginatedRomsResponse {
        // Keep the old implementation for backward compatibility 
        // This uses OpenAPI but without filter parameters
        logger.info("🕹️ Getting ROMs (legacy) - Platform: \(platformId?.description ?? "all"), Collection: \(collectionId?.description ?? "none"), Search: \(searchTerm ?? "none"), Limit: \(limit), Offset: \(offset)")
        
        do {
            let romsPage = try await apiClient.getRomsWithFilters(
                searchTerm: searchTerm,
                platformId: platformId,
                collectionId: collectionId,
                limit: limit,
                offset: offset,
                withCharIndex: Self.hasLetters(orderBy),
                orderBy: orderBy ?? "name",
                orderDir: orderDir ?? "asc",
                filters: .empty // No filter parameters - keep it simple
            )

            let domainRoms = romsPage.items.mapToDomain(resolver: coverResolver)

            let paginatedResponse = PaginatedRomsResponse(
                roms: domainRoms,
                total: romsPage.total ?? 0,
                limit: romsPage.limit ?? limit,
                offset: romsPage.offset ?? offset,
                charIndex: romsPage.charIndex
            )
            
            logger.info("✅ Retrieved \(domainRoms.count) ROMs (Total: \(paginatedResponse.total), HasMore: \(paginatedResponse.hasMore))")
            return paginatedResponse
        } catch {
            logger.error("❌ Error getting ROMs: \(error)")
            throw RomError.networkError
        }
    }
    
    func getRomsWithFilters(
        platformId: Int?,
        searchTerm: String?,
        limit: Int,
        offset: Int = 0,
        orderBy: String? = nil,
        orderDir: String? = nil,
        collectionId: Int? = nil,
        filters: RomFilters
    ) async throws -> PaginatedRomsResponse {
        logger.info("🕹️ Getting ROMs with filters - Platform: \(platformId?.description ?? "all"), Collection: \(collectionId?.description ?? "none"), Search: \(searchTerm ?? "none"), Limit: \(limit), Offset: \(offset)")
        logger.info("🔧 Filters active: \(filters.hasActiveFilters)")
        
        do {
            // Use the clean OpenAPI facade with RomFilters object
            let romsPage = try await apiClient.getRomsWithFilters(
                searchTerm: searchTerm,
                platformId: platformId,
                collectionId: collectionId,
                limit: limit,
                offset: offset,
                withCharIndex: Self.hasLetters(orderBy),
                orderBy: orderBy ?? "name",
                orderDir: orderDir ?? "asc",
                filters: filters
            )
            
            let domainRoms = romsPage.items.mapToDomain(resolver: coverResolver)

            let paginatedResponse = PaginatedRomsResponse(
                roms: domainRoms,
                total: romsPage.total ?? 0,
                limit: romsPage.limit ?? limit,
                offset: romsPage.offset ?? offset,
                charIndex: romsPage.charIndex
            )
            
            logger.info("✅ Retrieved \(domainRoms.count) filtered ROMs (Total: \(paginatedResponse.total), HasMore: \(paginatedResponse.hasMore))")
            return paginatedResponse
        } catch {
            logger.error("❌ Error getting filtered ROMs: \(error)")
            throw RomError.networkError
        }
    }

    func getRomDetails(id: Int) async throws -> RomDetails {
        logger.info("📄 Getting ROM details for ID: \(id)")
        
        do {
            let apiRom = try await apiClient.get("api/roms/\(id)", responseType: DetailedRomSchema.self)
            let domainRom = RomMapper.mapDetailsFromAPI(apiRom, resolver: coverResolver)
            
            logger.info("✅ Retrieved ROM details: \(domainRom.name)")
            return domainRom
        } catch {
            logger.error("❌ Error getting ROM details: \(error)")
            throw RomError.networkError
        }
    }
    
    // The server rejects a `rom_ids` scope larger than this with a 422.
    private static let maxRomIdsPerRequest = 500

    func getRoms(byIds romIds: [Int]) async throws -> [Rom] {
        guard !romIds.isEmpty else { return [] }
        logger.info("🕹️ Getting \(romIds.count) ROM(s) by id for their rom_user")

        do {
            var domainRoms: [Rom] = []
            var remaining = romIds[...]
            while !remaining.isEmpty {
                let chunk = Array(remaining.prefix(Self.maxRomIdsPerRequest))
                remaining = remaining.dropFirst(chunk.count)
                let romsPage = try await apiClient.getRoms(byIds: chunk)
                domainRoms.append(contentsOf: romsPage.items.mapToDomain(resolver: coverResolver))
            }
            logger.info("✅ Retrieved \(domainRoms.count) ROM(s) by id")
            return domainRoms
        } catch {
            logger.error("❌ Error getting ROMs by id: \(error)")
            throw RomError.networkError
        }
    }

    func toggleRomFavorite(romId: Int, isFavorite: Bool) async throws {
        logger.info("❤️ Toggling favorite for ROM \(romId): \(isFavorite)")
        
        do {
            let collection = isFavorite
                ? try await favouritesCollection()
                : try await findFavouritesCollection()

            guard let collection else {
                // Nothing to remove the ROM from, so the desired state is already reached.
                logger.info("✅ No favourites collection, ROM \(romId) is not a favourite anyway")
                return
            }

            _ = isFavorite
                ? try await apiClient.addRomsToCollection(id: collection.id, romIds: [romId])
                : try await apiClient.removeRomsFromCollection(id: collection.id, romIds: [romId])

            logger.info("✅ ROM favorite toggled: \(romId)")
        } catch {
            logger.error("❌ Error toggling ROM favorite: \(error)")
            
            // Check if it's already a RomError, if so, rethrow it
            if let romError = error as? RomError {
                throw romError
            }
            
            // For other errors, provide more context
            if error.localizedDescription.contains("The Internet connection appears to be offline") {
                logger.error("❌ Network connectivity issue")
            } else if case APIClientError.authenticationRequired = error {
                logger.error("❌ Authentication issue")
            } else if case APIClientError.invalidResponse(403, _) = error {
                logger.error("❌ Forbidden (server error)")
            }
            
            throw RomError.networkError
        }
    }
    
    func updateLastPlayed(romId: Int) async throws {
        logger.info("⏱️ Updating last_played for ROM \(romId)")
        do {
            _ = try await apiClient.updateRomLastPlayed(id: romId)
            logger.info("✅ last_played updated for ROM \(romId)")
        } catch {
            logger.error("❌ Failed to update last_played for ROM \(romId): \(error)")
            throw RomError.networkError
        }
    }

    func isRomFavorite(romId: Int) async throws -> Bool {
        logger.info("🔍 Checking favorite status for ROM \(romId)")
        
        do {
            guard let collection = try await findFavouritesCollection() else {
                logger.info("ℹ️ No favourites collection yet, treating ROM as not favourite")
                return false
            }
            let isFavorite = collection.romIds.contains(romId)
            
            logger.info("✅ ROM \(romId) favorite status: \(isFavorite)")
            return isFavorite
        } catch {
            logger.error("❌ Error checking ROM favorite status: \(error)")
            logger.error("❌ Error details: \(String(describing: error))")
            
            // Check for specific error types to provide better logging
            if let apiError = error as? APIClientError {
                switch apiError {
                case .invalidResponse(let code, let message):
                    logger.error("❌ API returned status \(code): \(message)")
                case .networkError(let networkError):
                    logger.error("❌ Network error: \(networkError.localizedDescription)")
                case .noConfiguration:
                    logger.error("❌ No API configuration found")
                case .noCredentials:
                    logger.error("❌ No credentials available")
                default:
                    logger.error("❌ Other API error: \(apiError)")
                }
            }
            
            throw error
        }
    }
    
    func searchRoms(query: String) async throws -> [Rom] {
        logger.info("🔍 Direct API Search: Searching ROMs with query: '\(query)'")
        
        do {
            // Use OpenAPI directly for search
            let response = try await apiClient.searchRomsWithOpenAPI(query: query)
            let domainRoms = response.items.mapToDomain(resolver: coverResolver)
            
            logger.info("✅ Direct API Search: Found \(domainRoms.count) ROMs out of \(response.total ?? 0) total matches")
            return domainRoms
        } catch {
            logger.error("❌ Direct API Search failed: \(error)")
            throw RomError.networkError
        }
    }
    
    func searchRomsLegacy(query: String) async throws -> [Rom] {
        logger.info("🔍 Legacy Search: Searching ROMs with query: '\(query)'")
        
        // Search ROMs using the normal getRoms API with search term
        let response = try await getRoms(platformId: nil, searchTerm: query, limit: 50, offset: 0, collectionId: nil)
        
        logger.info("🔍 Legacy Search completed: found \(response.roms.count) ROMs out of \(response.total) total matches")
        return response.roms
    }

    func getRecommendations(limit: Int) async throws -> [Recommendation] {
        logger.info("✨ Getting recommendations (limit: \(limit))")

        do {
            let recommendations = try await apiClient.getRecommendations(limit: limit)
            // Keep the first occurrence of each rom id: the server orders by rank,
            // and SwiftUI's ForEach can't cope with duplicate ids.
            var seenRomIds = Set<Int>()
            let domainRecommendations = recommendations.compactMap { item -> Recommendation? in
                guard seenRomIds.insert(item.rom.id).inserted else { return nil }
                return Recommendation(rom: RomMapper.mapFromAPI(item.rom, resolver: coverResolver), seedRomName: item.seedRomName)
            }

            logger.info("✅ Retrieved \(domainRecommendations.count) recommendations")
            return domainRecommendations
        } catch {
            logger.error("❌ Error getting recommendations: \(error)")
            throw RomError.networkError
        }
    }

    // MARK: - Favourites Collection

    /// Finds the user's own favourites collection, identified by the `is_favorite` flag.
    /// The collection has no fixed ID, so it cannot be hardcoded. The owner has to be
    /// checked as well, because the endpoint also returns other users' public collections
    /// and writing to one of those fails with a permission error.
    private func findFavouritesCollection() async throws -> CollectionSchema? {
        let currentUserId = try await apiClient.getCurrentUser().id
        let collections = try await apiClient.getCollections(limit: nil, offset: nil)
        return collections.first { $0.isFavorite == true && $0.userId == currentUserId }
    }

    /// Same as `findFavouritesCollection`, but creates the collection when it is missing.
    /// RomM never creates it on its own, neither during setup nor when a user is added, so
    /// the first favourite has to. The name matches the one the web frontend uses so both
    /// clients end up on the same collection.
    private func favouritesCollection() async throws -> CollectionSchema {
        if let existing = try await findFavouritesCollection() {
            return existing
        }

        logger.info("❤️ No favourites collection on the server yet, creating one")
        return try await apiClient.createCollection(
            name: "Favorites",
            description: "",
            isPublic: false,
            isFavorite: true,
            artwork: nil
        )
    }
}
