import Foundation

/// Local copy of the collections and of each opened collection's games, kept per server.
protocol PCollectionsCacheRepository {
    func snapshot() -> CollectionsSnapshot?
    func saveSnapshot(_ snapshot: CollectionsSnapshot)
    func roms(forCollectionKey key: String) -> [CachedCollectionRom]?
    func saveRoms(_ roms: [CachedCollectionRom], forCollectionKey key: String)
}
