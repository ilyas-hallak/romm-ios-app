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

    /// `emulator` narrows the bank to the core of a running session. Without
    /// one, every core this app writes counts. A slot two of our cores hold
    /// (the player switched cores) is left out then, since nothing says which
    /// one the local file belongs to; the next session sorts it out.
    init(snapshot: SnapshotSchema?, emulator: String?) {
        snapshotId = snapshot?.id
        createdAt = snapshot?.createdAt
        states = snapshot?.states ?? [:]

        let cores = states.keys.filter { core in emulator.map { $0 == core } ?? Self.isOwnCore(core) }
        var candidates: [Int: [Entry]] = [:]
        for core in cores {
            for (key, state) in states[core] ?? [:] {
                guard let slot = Self.slot(fromKey: key) else { continue }
                candidates[slot, default: []].append(Entry(core: core, stateId: state.id, contentHash: state.contentHash))
            }
        }
        entries = candidates.compactMapValues { $0.count == 1 ? $0[0] : nil }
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

    /// Which core a slot's upload goes under: the session's, else the one the
    /// server already files the slot under, else the only core of ours there.
    func core(forUploadOf slot: Int, emulator: String?) -> String? {
        if let emulator { return emulator }
        if let entry = entries[slot] { return entry.core }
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
