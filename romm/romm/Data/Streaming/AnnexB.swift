import CoreMedia
import Foundation

/// Turns the encoder's Annex-B frames into what VideoToolbox reads.
nonisolated enum AnnexB {
    /// The NAL units without their start codes.
    static func units(in data: Data) -> [Data] {
        var ranges: [Range<Int>] = []
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var start: Int?
            var index = 0
            while index + 2 < bytes.count {
                // A start code cannot begin here or at the next two bytes.
                if bytes[index + 2] > 1 {
                    index += 3
                } else if bytes[index] == 0, bytes[index + 1] == 0, bytes[index + 2] == 1 {
                    if let start { ranges.append(start..<trimmedEnd(index, from: start, in: bytes)) }
                    start = index + 3
                    index += 3
                } else {
                    index += 1
                }
            }
            if let start { ranges.append(start..<bytes.count) }
        }
        return ranges.filter { !$0.isEmpty }.map { data.subdata(in: data.startIndex + $0.lowerBound..<data.startIndex + $0.upperBound) }
    }

    /// A four-byte start code leaves its first zero at the end of the unit before.
    private static func trimmedEnd(_ end: Int, from start: Int, in bytes: UnsafeRawBufferPointer) -> Int {
        var end = end
        while end > start, bytes[end - 1] == 0 { end -= 1 }
        return end
    }

    static func isParameterSet(_ unit: Data, codec: SelkiesVideoCodec) -> Bool {
        guard let first = unit.first else { return false }
        switch codec {
        case .h264: return [7, 8].contains(first & 0x1F)
        case .h265: return [32, 33, 34].contains((first >> 1) & 0x3F)
        }
    }

    /// The units joined with four-byte lengths instead of start codes.
    static func lengthPrefixed(_ units: [Data]) -> Data {
        var result = Data(capacity: units.reduce(0) { $0 + $1.count + 4 })
        for unit in units {
            withUnsafeBytes(of: UInt32(unit.count).bigEndian) { result.append(contentsOf: $0) }
            result.append(unit)
        }
        return result
    }

    static func formatDescription(parameterSets: [Data], codec: SelkiesVideoCodec) -> CMVideoFormatDescription? {
        // Copied into one block, so every pointer stays valid during the call.
        let joined = parameterSets.reduce(into: [UInt8]()) { $0.append(contentsOf: $1) }
        let sizes = parameterSets.map(\.count)
        var description: CMFormatDescription?
        let status = joined.withUnsafeBufferPointer { buffer -> OSStatus in
            guard let base = buffer.baseAddress else { return kCMFormatDescriptionError_InvalidParameter }
            var offset = 0
            let pointers = sizes.map { size in
                defer { offset += size }
                return base + offset
            }
            switch codec {
            case .h264:
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: nil, parameterSetCount: sizes.count, parameterSetPointers: pointers,
                    parameterSetSizes: sizes, nalUnitHeaderLength: 4, formatDescriptionOut: &description
                )
            case .h265:
                return CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                    allocator: nil, parameterSetCount: sizes.count, parameterSetPointers: pointers,
                    parameterSetSizes: sizes, nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &description
                )
            }
        }
        return status == noErr ? description : nil
    }
}
