import Foundation
import UIKit

/// Represents the current iOS device (iPhone/iPad) as a download target
struct LocalDevice: PDevice, Codable {
    let id: UUID
    var name: String
    var isDefault: Bool
    var lastConnectedAt: Date?
    let createdAt: Date
    var updatedAt: Date

    // Local device specific properties
    let deviceModel: String
    let systemVersion: String
    var availableStorageBytes: Int64
    var totalStorageBytes: Int64

    var deviceType: DeviceType {
        return .local
    }

    // MARK: - Codable Implementation

    private enum CodingKeys: String, CodingKey {
        case id, name, isDefault, lastConnectedAt, createdAt, updatedAt
        case deviceModel, systemVersion, availableStorageBytes, totalStorageBytes
    }

    init(
        id: UUID = UUID(),
        name: String,
        isDefault: Bool = true,
        lastConnectedAt: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        deviceModel: String,
        systemVersion: String,
        availableStorageBytes: Int64,
        totalStorageBytes: Int64
    ) {
        self.id = id
        self.name = name
        self.isDefault = isDefault
        self.lastConnectedAt = lastConnectedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deviceModel = deviceModel
        self.systemVersion = systemVersion
        self.availableStorageBytes = availableStorageBytes
        self.totalStorageBytes = totalStorageBytes
    }

    // MARK: - Computed Properties

    var availableStorageFormatted: String {
        ByteCountFormatter.string(fromByteCount: availableStorageBytes, countStyle: .file)
    }

    var totalStorageFormatted: String {
        ByteCountFormatter.string(fromByteCount: totalStorageBytes, countStyle: .file)
    }

    var hasLowStorage: Bool {
        // Consider storage low if less than 1GB available
        return availableStorageBytes < 1_000_000_000
    }

    // MARK: - Static Factory

    /// Creates a LocalDevice instance representing the current device
    /// - Parameter storageURL: Any URL on the volume the app stores its files on
    static func current(storageURL: URL) -> LocalDevice {
        let deviceName = UIDevice.current.name
        let deviceModel = UIDevice.current.model
        let systemVersion = UIDevice.current.systemVersion

        let storage = storageCapacity(at: storageURL)

        return LocalDevice(
            name: deviceName,
            isDefault: true,
            deviceModel: deviceModel,
            systemVersion: systemVersion,
            availableStorageBytes: storage.available,
            totalStorageBytes: storage.total
        )
    }

    // MARK: - Storage Update

    /// Updates the storage information for this device
    mutating func updateStorageInfo(storageURL: URL) {
        let storage = Self.storageCapacity(at: storageURL)
        availableStorageBytes = storage.available
        totalStorageBytes = storage.total
        updatedAt = Date()
    }

    /// Free and total bytes of the volume `url` lives on, zero if unreadable.
    nonisolated static func storageCapacity(at url: URL) -> (available: Int64, total: Int64) {
        do {
            #if os(tvOS)
            // tvOS has no "important usage" figure, everything there is purgeable.
            let values = try url.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeTotalCapacityKey])
            let available = Int64(values.volumeAvailableCapacity ?? 0)
            #else
            let values = try url.resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeTotalCapacityKey
            ])
            let available = values.volumeAvailableCapacityForImportantUsage ?? 0
            #endif
            return (available, Int64(values.volumeTotalCapacity ?? 0))
        } catch {
            print("Error retrieving storage info: \(error)")
            return (0, 0)
        }
    }

    /// Checks if there's enough storage for a given file size
    func hasEnoughStorage(for sizeInBytes: Int64) -> Bool {
        // Add a 10% buffer for safety
        let requiredBytes = Int64(Double(sizeInBytes) * 1.1)
        return availableStorageBytes >= requiredBytes
    }

    // MARK: - Equatable

    static func == (lhs: LocalDevice, rhs: LocalDevice) -> Bool {
        return lhs.id == rhs.id
    }
}
