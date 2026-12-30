import AVFoundation
import os
import SwiftUI

/// Hands decoded pictures to the layer that shows them.
final class StreamDisplay {
    let layer = AVSampleBufferDisplayLayer()
    /// Unlike the layer, it takes pictures from any thread.
    private nonisolated(unsafe) let renderer: AVSampleBufferVideoRenderer
    /// Two frames at 60 per second.
    private nonisolated static let smoothingDelay = 0.033
    /// More would be felt in the controls.
    private nonisolated static let longestSmoothingDelay = 0.1
    private nonisolated let pacer = OSAllocatedUnfairLock(
        initialState: StreamFramePacer(delay: smoothingDelay, longestDelay: longestSmoothingDelay)
    )

    init() {
        renderer = layer.sampleBufferRenderer
        layer.videoGravity = .resizeAspect
        if let timebase = try? CMTimebase(sourceClock: .hostTimeClock) {
            try? timebase.setTime(CMClock.hostTimeClock.time)
            try? timebase.setRate(1)
            layer.controlTimebase = timebase
        }
    }

    nonisolated func show(_ picture: CMSampleBuffer) {
        if renderer.status == .failed { renderer.flush() }
        let now = CMClock.hostTimeClock.time.seconds
        let time = pacer.withLock { $0.showTime(arrival: now) }
        renderer.enqueue(Self.timed(picture, at: time) ?? picture)
    }

    private nonisolated static func timed(_ picture: CMSampleBuffer, at seconds: Double) -> CMSampleBuffer? {
        let timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMTime(seconds: seconds, preferredTimescale: 1_000_000),
            decodeTimeStamp: .invalid
        )
        guard let copy = try? CMSampleBuffer(copying: picture, withNewTiming: [timing]) else { return nil }
        copy.sampleAttachments[0][.displayImmediately] = false
        return copy
    }
}

struct StreamDisplayView: UIViewRepresentable {
    let display: StreamDisplay

    func makeUIView(context: Context) -> StreamDisplayUIView { StreamDisplayUIView(display: display) }
    func updateUIView(_ view: StreamDisplayUIView, context: Context) {}
}

final class StreamDisplayUIView: UIView {
    private let display: StreamDisplay

    init(display: StreamDisplay) {
        self.display = display
        super.init(frame: .zero)
        layer.addSublayer(display.layer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        display.layer.frame = bounds
    }
}
