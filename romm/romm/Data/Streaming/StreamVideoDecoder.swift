import CoreMedia
import Foundation
import VideoToolbox

/// Decodes the stream's frames in hardware. Call it on `queue` only.
nonisolated final class StreamVideoDecoder: @unchecked Sendable {
    /// A decoded picture and how long decoding took. Called on a VideoToolbox thread.
    var onPicture: (@Sendable (CMSampleBuffer, Duration) -> Void)?
    /// The stream cannot go on without a new key frame. Called on `queue`.
    var onNeedsKeyFrame: (@Sendable () -> Void)?

    private var session: VTDecompressionSession?
    private var format: CMVideoFormatDescription?
    private var parameterSets: [Data] = []
    private var chain = StreamFrameChain()
    private let queue: DispatchQueue

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    deinit { reset() }

    func reset() {
        if let session { VTDecompressionSessionInvalidate(session) }
        session = nil
        format = nil
        parameterSets = []
        chain.restart()
    }

    func decode(_ frame: SelkiesVideoFrame) {
        let units = AnnexB.units(in: frame.payload)
        if frame.isKeyFrame {
            prepare(parameterSets: units.filter { AnnexB.isParameterSet($0, codec: frame.codec) }, codec: frame.codec)
        }
        guard let session, let format, chain.canDecode(frame) else {
            onNeedsKeyFrame?()
            return
        }

        let pictures = units.filter { !AnnexB.isParameterSet($0, codec: frame.codec) }
        guard let sample = Self.sampleBuffer(AnnexB.lengthPrefixed(pictures), format: format) else {
            chain.restart()
            onNeedsKeyFrame?()
            return
        }
        chain.append(frame.id)
        let link = chain.link

        let started = ContinuousClock.now
        let status = VTDecompressionSessionDecodeFrame(
            session, sampleBuffer: sample, flags: [._EnableAsynchronousDecompression, ._1xRealTimePlayback], infoFlagsOut: nil
        ) { [weak self] status, _, imageBuffer, _, _ in
            guard let self else { return }
            guard status == noErr, let imageBuffer, let picture = Self.displayNow(imageBuffer) else {
                self.queue.async { self.decodingFailed(in: link) }
                return
            }
            self.onPicture?(picture, ContinuousClock.now - started)
        }
        if status != noErr {
            // Also reached after the app was in the background, which ends the session.
            reset()
            onNeedsKeyFrame?()
        }
    }

    private func decodingFailed(in link: Int) {
        // A key frame since then has repaired it already.
        guard link == chain.link else { return }
        // The session itself can be what failed, so the key frame gets a new one.
        reset()
        onNeedsKeyFrame?()
    }

    private func prepare(parameterSets: [Data], codec: SelkiesVideoCodec) {
        guard !parameterSets.isEmpty, parameterSets != self.parameterSets || session == nil else { return }
        reset()
        guard let format = AnnexB.formatDescription(parameterSets: parameterSets, codec: codec) else { return }
        let attributes = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
            kCVPixelBufferMetalCompatibilityKey: true,
        ] as CFDictionary
        var session: VTDecompressionSession?
        VTDecompressionSessionCreate(
            allocator: nil, formatDescription: format, decoderSpecification: nil,
            imageBufferAttributes: attributes, outputCallback: nil, decompressionSessionOut: &session
        )
        guard let session else { return }
        VTSessionSetProperty(session, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        self.session = session
        self.format = format
        self.parameterSets = parameterSets
    }

    private static func sampleBuffer(_ data: Data, format: CMVideoFormatDescription) -> CMSampleBuffer? {
        guard !data.isEmpty else { return nil }
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: data.count, blockAllocator: nil, customBlockSource: nil,
            offsetToData: 0, dataLength: data.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
        ) == noErr, let block else { return nil }
        let copied = data.withUnsafeBytes { bytes in
            bytes.baseAddress.map {
                CMBlockBufferReplaceDataBytes(with: $0, blockBuffer: block, offsetIntoDestination: 0, dataLength: data.count)
            }
        }
        guard copied == noErr else { return nil }
        var sample: CMSampleBuffer?
        var size = data.count
        CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
            sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size,
            sampleBufferOut: &sample
        )
        return sample
    }

    /// Marks the picture to be shown at once instead of at a time stamp.
    private static func displayNow(_ imageBuffer: CVImageBuffer) -> CMSampleBuffer? {
        guard let format = try? CMVideoFormatDescription(imageBuffer: imageBuffer),
              let sample = try? CMSampleBuffer(
                imageBuffer: imageBuffer, formatDescription: format,
                sampleTiming: CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
              ) else { return nil }
        sample.sampleAttachments[0][.displayImmediately] = true
        return sample
    }
}
