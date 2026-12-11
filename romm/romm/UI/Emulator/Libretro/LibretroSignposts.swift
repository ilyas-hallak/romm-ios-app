import Foundation
import os

/// Intervals for Instruments' os_signpost instrument, one per stage of a core
/// frame (run, video, audio, input), so a slow frame shows where its time went.
/// Filter on the "LibretroFrame" category.
enum LibretroSignposts {
    nonisolated static let frame = OSSignposter(
        subsystem: Bundle.main.bundleIdentifier ?? "com.romm.app",
        category: "LibretroFrame"
    )
}
