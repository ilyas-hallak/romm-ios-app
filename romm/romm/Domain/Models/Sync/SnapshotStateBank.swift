import Foundation

/// The save states a channel's current snapshot holds for this app, keyed by
/// local slot, plus the manifest that carries them into the next snapshot.
///
/// A snapshot groups states by core. The web player files its own states
/// under its own cores, in a format our emulators cannot load, so only cores
/// this app writes count as ours.
struct SnapshotStateBank {
    struct Entry: Equatable {
        let core: String
        let stateId: Int
        let contentHash: String?
    }

    let snapshotId: Int?
    let createdAt: Date?
    let entries: [Int: Entry]
    private let ownCores: Set<String>
    private let states: [String: [String: SnapshotStateSchema]]

    /// `scope` narrows the bank to the cores that can load what the device's
    /// core writes (see `StateCoreScope`). Without one, every core this app
    /// writes counts. A slot two counted cores hold (the player switched
    /// cores) is left out then, since nothing says which one the local file
    /// belongs to; the next session sorts it out. With a scope the device's
    /// own core wins such a slot.
    init(snapshot: SnapshotSchema?, scope: StateCoreScope?) {
        snapshotId = snapshot?.id
        createdAt = snapshot?.createdAt
        states = snapshot?.states ?? [:]

        let cores = states.keys.filter { core in
            Self.isOwnCore(core) && (scope?.accepts(stateTaggedWith: core) ?? true)
        }
        var candidates: [Int: [Entry]] = [:]
        for core in cores {
            for (key, state) in states[core] ?? [:] {
                guard let slot = Self.slot(fromKey: key) else { continue }
                candidates[slot, default: []].append(Entry(core: core, stateId: state.id, contentHash: state.contentHash))
            }
        }
        entries = candidates.compactMapValues { held in
            held.count == 1 ? held[0] : held.first { $0.core == scope?.emulatorTag }
        }
        ownCores = Set(cores)
    }

    static func slotKey(_ slot: Int) -> String { "slot\(slot)" }

    static func slot(fromKey key: String) -> Int? {
        guard key.hasPrefix("slot"), let slot = Int(key.dropFirst("slot".count)), slot >= 0 else { return nil }
        return slot
    }

    /// The tags `CloudSaveSyncService.Config.emulator` gets from the emulator
    /// view models.
    static func isOwnCore(_ core: String) -> Bool {
        core == "delta-ios" || core.hasPrefix("libretro-")
    }

    /// Which core a slot's upload goes under: the one the server already files
    /// the slot under, so the iPhone and Apple TV builds of one libretro core
    /// keep sharing it, else the device's own core, else the only core of
    /// ours there.
    func core(forUploadOf slot: Int, scope: StateCoreScope?) -> String? {
        if let entry = entries[slot] { return entry.core }
        if let scope { return scope.emulatorTag }
        return ownCores.count == 1 ? ownCores.first : nil
    }

    /// The `states` of a push manifest. A listed core replaces its slots on the
    /// server wholesale, so every slot it already holds is carried along,
    /// including slots this app does not know. Nil when a carried slot has no
    /// hash, since leaving it out would delete it.
    func manifestStates(uploading uploads: [String: [String: String]]) -> [String: [String: String]]? {
        var result: [String: [String: String]] = [:]
        for (core, newSlots) in uploads {
            var slots: [String: String] = [:]
            for (key, state) in states[core] ?? [:] {
                guard let hash = state.contentHash else { return nil }
                slots[key] = hash
            }
            slots.merge(newSlots) { _, new in new }
            result[core] = slots
        }
        return result
    }
}
