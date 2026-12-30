import Foundation

/// The part of `LibretroFrontend` rewind drives, so its state handling can be
/// tested without a running core.
@MainActor
protocol PRewindFrontend: AnyObject {
    var onFrameDidRun: (() -> Void)? { get set }
    var currentFPS: Double { get }
    func saveStateData() -> Data?
    func loadStateData(_ data: Data) -> Bool
    func stepOnce()
    func flushAudio()
    func pause()
    func resume()
}

extension LibretroFrontend: PRewindFrontend {}

/// Paces backward playback, a `DisplayLinkDriver` outside of tests.
protocol PRewindTicker: AnyObject {
    func start()
    func invalidate()
}

extension DisplayLinkDriver: PRewindTicker {}

/// Drives rewind for any core where `LibretroCore.supportsRewind` is true:
/// captures a delta-compressed save state every few core frames into a
/// byte-budgeted ring buffer (`LibretroRewindBuffer`), and while active
/// pauses the normal run loop and steps backward through it at the display's
/// own rate until released or the buffer is exhausted.
///
/// Owned by `LibretroSession` (see the extension below); kept in its own type
/// and file so it never has to touch `LibretroControllerInput.swift`, which
/// wires the combo that calls `setRewinding`.
@MainActor
final class LibretroRewindController {

    /// How many captured core frames make up one rewind step, and so the
    /// backward playback speed while held: at 60 fps this is 4/60 s of game
    /// time per display tick, roughly a 4x rewind. Within the 2-6 frame range
    /// the PS1 pacing measurement (`romm-281-messung/ergebnis.md`) suggests
    /// there is headroom for: retro_run alone costs 4-8 ms median of a
    /// 16.7 ms tick there, and serialize/unserialize on PS1's few-MB state is
    /// well under a millisecond of memcpy, so adding a capture or a rewind
    /// step on top of an ordinary frame should not push it over budget. That
    /// is an estimate from the existing measurement, not a rewind-specific
    /// one; confirming it needs a real capture (`harness/notes/romm-281-messung/rec.sh`
    /// with the "LibretroFrame" category, "rewindCapture" and "rewindStep").
    static let captureIntervalFrames = 4

    /// Keeps the buffer's actual memory bounded regardless of how
    /// compressible a scene is, across every core that uses this budget.
    /// Sized against PS1, the largest state of the 2D cores this now covers:
    /// measured on the tvOS simulator, a raw state is a few MB on PS1 versus
    /// roughly 1.2 KB on Stella (Atari 2600), ~520 KB on mGBA (GBA) and
    /// ~800 KB on snes9x (SNES). At the interval above a raw, uncompressed
    /// 15s PS1 buffer would need over a gigabyte, not viable. This budget
    /// instead holds comfortably more than 15-20s of PS1 history in typical,
    /// mostly-static gameplay (deltas compress to a small fraction of the
    /// full state), and correspondingly more for every smaller-state core,
    /// degrading to a shorter window only in sustained high-motion scenes,
    /// never to unbounded growth.
    static let maxBufferBytes = 64 * 1024 * 1024

    /// How far a held rewind has gotten: seconds of game time undone so far,
    /// and how much of the buffer captured when it started is still left to
    /// step back through. `nil` means rewind isn't active right now, which
    /// the TV overlay reads as "hide".
    struct RewindProgress: Equatable {
        let secondsRewound: Double
        let bufferRemainingFraction: Double
    }

    private let frontend: PRewindFrontend
    private let makeTicker: (@escaping () -> Void) -> PRewindTicker
    private var buffer = LibretroRewindBuffer(maxBytes: LibretroRewindController.maxBufferBytes)
    /// Full bytes of the most recently captured checkpoint, needed both to
    /// delta-encode the next capture against and as the starting cursor for
    /// backward playback. The buffer itself only ever holds the (much
    /// smaller) deltas between consecutive checkpoints.
    private var lastCapturedState: Data?
    private var frameCounter = 0
    private var rewindCursor: Data?
    private var rewindDriver: PRewindTicker?
    private(set) var isActive = false
    /// How many entries the buffer held when this hold started, the
    /// denominator for `RewindProgress.bufferRemainingFraction`.
    private var startingEntryCount = 0
    private var stepsPerformed = 0
    /// `nil` while idle: the overlay this drives is hidden then.
    var onProgress: ((RewindProgress?) -> Void)?
    /// The combo fired but there is nothing captured yet to rewind to.
    var onNothingToRewind: (() -> Void)?

    init(
        frontend: PRewindFrontend,
        makeTicker: @escaping (@escaping () -> Void) -> PRewindTicker = { tick in DisplayLinkDriver { _ in tick() } }
    ) {
        self.frontend = frontend
        self.makeTicker = makeTicker
        frontend.onFrameDidRun = { [weak self] in self?.captureFrameIfDue() }
    }

    private func captureFrameIfDue() {
        guard !isActive else { return }
        frameCounter += 1
        guard frameCounter >= Self.captureIntervalFrames else { return }
        frameCounter = 0
        guard let newState = LibretroSignposts.frame.withIntervalSignpost("rewindCapture", around: { frontend.saveStateData() }) else {
            LibretroSignposts.frame.emitEvent("rewindCaptureSkipped", "saveStateData returned nil")
            return
        }
        if let previous = lastCapturedState {
            if previous.count == newState.count {
                buffer.push(LibretroStateDelta.encode(previous, newState))
            } else {
                // If this fires every capture, the core's serialized size is
                // not stable between calls and the buffer never gets an
                // entry to rewind to.
                LibretroSignposts.frame.emitEvent("rewindCaptureSkipped", "size mismatch \(previous.count) -> \(newState.count)")
            }
        }
        lastCapturedState = newState
    }

    /// Starts or stops backward playback. A no-op when already in the
    /// requested state, so holding or releasing the combo past the first
    /// frame does not repeatedly re-pause the core.
    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        if active {
            guard !buffer.isEmpty, let cursor = lastCapturedState else {
                LibretroSignposts.frame.emitEvent("rewindGate", "bailed: entries=\(self.buffer.count) bytes=\(self.buffer.totalBytes) hasState=\(self.lastCapturedState != nil)")
                onNothingToRewind?()
                return
            }
            LibretroSignposts.frame.emitEvent("rewindGate", "engaged: entries=\(self.buffer.count) bytes=\(self.buffer.totalBytes)")
            isActive = true
            rewindCursor = cursor
            startingEntryCount = buffer.count
            stepsPerformed = 0
            frontend.pause()
            onProgress?(RewindProgress(secondsRewound: 0, bufferRemainingFraction: 1))
            let driver = makeTicker { [weak self] in self?.step() }
            rewindDriver = driver
            driver.start()
        } else {
            stopDriver()
            frontend.resume()
            onProgress?(nil)
        }
    }

    /// Drops everything captured so far, for a jump that must not be undone.
    func discardHistory() {
        buffer = LibretroRewindBuffer(maxBytes: Self.maxBufferBytes)
        lastCapturedState = nil
    }

    /// Stops a rewind in progress without resuming the run loop, for when the
    /// pause menu opens or the session is torn down: both already pause or
    /// stop the frontend themselves, so resuming here would fight that.
    func cancelWithoutResuming() {
        guard isActive else { return }
        stopDriver()
        onProgress?(nil)
    }

    private func stopDriver() {
        rewindDriver?.invalidate()
        rewindDriver = nil
        isActive = false
        // The furthest point reached becomes where play resumes from, same as
        // loading a save-state slot does.
        if let cursor = rewindCursor {
            lastCapturedState = cursor
        }
        rewindCursor = nil
        frameCounter = 0
    }

    private func step() {
        guard let cursor = rewindCursor, let delta = buffer.popLast() else { return }
        let previous = LibretroSignposts.frame.withIntervalSignpost("rewindStep", around: {
            LibretroStateDelta.decode(delta, into: cursor)
        })
        rewindCursor = previous
        _ = frontend.loadStateData(previous)
        frontend.stepOnce()
        frontend.flushAudio()
        // `stepOnce` runs the core's input poll, which can see Select+L2 let
        // go and stop the rewind right there. Reporting progress after that
        // would bring back the overlay the stop just hid.
        guard isActive else { return }
        stepsPerformed += 1
        let seconds = Double(stepsPerformed * Self.captureIntervalFrames) / frontend.currentFPS
        let remaining = startingEntryCount > 0 ? Double(buffer.count) / Double(startingEntryCount) : 0
        onProgress?(RewindProgress(secondsRewound: seconds, bufferRemainingFraction: remaining))
    }
}

extension LibretroSession {

    /// Starts or stops rewinding. `nil`-safe and a no-op when the preference
    /// is off or the core is not PS1: the caller (the combo detector in
    /// `LibretroControllerInput`) does not need to check either itself. Also
    /// satisfies `PControllerHotkeyActions.setRewinding(_:)` for the Select+L2
    /// hold combo.
    func setRewinding(_ active: Bool) {
        // `rewindController == nil` here means the combo reached the session
        // but found nothing to act on (wrong core or the preference off),
        // separate from `rewindGate` below, which fires only when a
        // controller exists but its buffer gate still said no.
        LibretroSignposts.frame.emitEvent("rewindCombo", "active=\(active) controller=\(self.rewindController != nil)")
        rewindController?.setActive(active)
    }

    var canRewind: Bool { rewindController != nil }

    var isRewinding: Bool { rewindController?.isActive ?? false }
}
