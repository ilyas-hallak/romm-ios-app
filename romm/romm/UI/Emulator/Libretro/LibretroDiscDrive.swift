import Foundation

/// The core's disc tray, so the drive's bookkeeping can be tested without one.
@MainActor
protocol PLibretroDiscControl: AnyObject {
    var discCount: Int { get }
    var currentDiscIndex: Int { get }
    func setTrayOpen(_ open: Bool) -> Bool
    func selectDisc(at index: Int) -> Bool
    func setDiscFile(_ path: String, at index: Int) -> Bool
    func addDiscSlot() -> Bool
}

enum LibretroDiscError: LocalizedError, Equatable {
    case missingDisc(number: Int?)
    case changeFailed(number: Int)

    var errorDescription: String? {
        switch self {
        case .missingDisc(let number?):
            "This save state needs disc \(number). Download that disc first."
        case .missingDisc(nil):
            "This save state needs another disc of the game."
        case .changeFailed(let number):
            "Disc \(number) could not be read. Download it again and retry."
        }
    }
}

/// Keeps track of which disc sits in which of the core's slots.
///
/// PCSX ReARMed writes the slot of the current disc into every save state and
/// switches to that slot on load. So a disc must have the same slot in every
/// session, whatever else is downloaded. The disc a game was started from is
/// always slot 0, where it also is in states from before discs could be
/// changed. The others follow in order.
@MainActor
final class LibretroDiscDrive {
    private static let slotCount = 8

    private let control: PLibretroDiscControl
    private let source: PGameDiscSource?
    /// The loaded file holds all discs itself, as an m3u or a multi-disc pbp.
    private let holdsAllDiscs: Bool
    private var filledSlots: Set<Int>

    init(control: PLibretroDiscControl, source: PGameDiscSource?) {
        self.control = control
        self.source = source
        holdsAllDiscs = control.discCount > 1
        filledSlots = holdsAllDiscs ? Set(0..<control.discCount) : [0]
        // With all slots there, a state from another disc leaves the current
        // slot empty, which `insertDiscOfLoadedState` can tell. Without them the
        // core would go on with the wrong disc.
        while !holdsAllDiscs, control.discCount < Self.slotCount, control.addDiscSlot() {}
    }

    var hasSeveralDiscs: Bool { holdsAllDiscs || source != nil }

    var availableNumbers: [Int] {
        holdsAllDiscs ? (1...control.discCount).map { $0 } : source?.availableNumbers() ?? []
    }

    var currentNumber: Int? { number(ofSlot: control.currentDiscIndex) }

    /// Leaves the tray open. The game only notices the change when it runs for
    /// a moment before `closeTray`.
    func change(to number: Int) throws {
        let previousSlot = control.currentDiscIndex
        guard let slot = slot(ofNumber: number) else { throw LibretroDiscError.changeFailed(number: number) }
        _ = control.setTrayOpen(true)
        do {
            try fill(slot: slot, number: number)
            guard control.selectDisc(at: slot) else { throw LibretroDiscError.changeFailed(number: number) }
        } catch {
            if slot != 0, !holdsAllDiscs { filledSlots.remove(slot) }
            _ = control.selectDisc(at: previousSlot)
            _ = control.setTrayOpen(false)
            throw LibretroDiscError.changeFailed(number: number)
        }
    }

    func closeTray() {
        _ = control.setTrayOpen(false)
    }

    /// Call after every loaded state. Throws when the state's disc is not on
    /// this device, the core then has no disc at all.
    func insertDiscOfLoadedState() throws {
        let slot = control.currentDiscIndex
        guard !filledSlots.contains(slot) else { return }
        let number = number(ofSlot: slot)
        guard let number, source?.availableNumbers().contains(number) == true else {
            throw LibretroDiscError.missingDisc(number: number)
        }
        // Filling the current slot also inserts the disc.
        try fill(slot: slot, number: number)
    }

    private func fill(slot: Int, number: Int) throws {
        guard !filledSlots.contains(slot) else { return }
        guard let path = try source?.fileURL(forDisc: number).path, control.setDiscFile(path, at: slot) else {
            throw LibretroDiscError.changeFailed(number: number)
        }
        filledSlots.insert(slot)
    }

    private func slot(ofNumber number: Int) -> Int? {
        if holdsAllDiscs { return number - 1 }
        guard let started = source?.startedNumber else { return nil }
        let slot = number == started ? 0 : (number < started ? number : number - 1)
        return slot < Self.slotCount ? slot : nil
    }

    private func number(ofSlot slot: Int) -> Int? {
        if holdsAllDiscs { return slot + 1 }
        guard let started = source?.startedNumber else { return nil }
        return slot == 0 ? started : (slot < started ? slot : slot + 1)
    }
}
