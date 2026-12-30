import Foundation

/// What the last second of a stream looked like.
nonisolated struct StreamStatistics: Equatable, Sendable {
    var width = 0
    var height = 0
    var receivedFramesPerSecond = 0
    var shownFramesPerSecond = 0
    var megabitsPerSecond = 0.0
    var decodeMilliseconds = 0.0
    var roundTripMilliseconds: Double?
    var audioQueueMilliseconds = 0.0
    /// Frames that never arrived or could not be decoded, since the stream started.
    var droppedFrames = 0
    /// Frames so small that they only repeat the picture. Normal on a still
    /// menu, while playing it means the server has nothing new to show.
    var unchangedFrames = 0
    /// Buttons and sticks that were sent.
    var inputs = 0
    var serverFramesPerSecond: Double?
    var serverEncodeMilliseconds: Double?
    var serverPipelineMilliseconds: Double?
    /// The longest wait for a frame, and how many came noticeably late.
    var longestGapMilliseconds = 0.0
    var lateFrames = 0
    var longestDecodeMilliseconds = 0.0
    /// The longest time one frame kept the connection from reading the next.
    var longestHandlingMilliseconds = 0.0
    /// Most frames that were with the decoder at once.
    var decoderQueue = 0
    var keyFrames = 0
    var largestFrameBytes = 0
    var longestAcknowledgeGapMilliseconds = 0.0
}
