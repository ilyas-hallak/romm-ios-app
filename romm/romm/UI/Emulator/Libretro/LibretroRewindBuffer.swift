import Foundation

/// XOR-delta + zero-run-length encoding between two same-size buffers.
///
/// A PS1 save state is several MB (RAM, VRAM, SPU RAM, CPU/GPU registers), far
/// too large to store one per captured frame: at the rewind buffer's 4-frame
/// capture interval a raw, uncompressed 15s window would need over a
/// gigabyte. Between two states only a few emulated frames apart almost all
/// of that memory is untouched, so XORing them turns most of the buffer into
/// zero runs, which this then run-length encodes.
///
/// XOR is its own inverse and commutative, so the same `decode` reconstructs
/// either endpoint from the other: `decode(encode(a, b), into: a) == b` and
/// `decode(encode(a, b), into: b) == a`. The rewind controller uses this to
/// walk backward one captured step at a time from whatever state it already
/// holds, so there is no need for periodic full keyframes the way a
/// random-access scheme would need.
enum LibretroStateDelta {

    private static let comparedBlock = 256

    /// Encodes `a XOR b` as a stream of (zero-run length, literal-run length,
    /// literal bytes) varint-prefixed triples. A trailing run of unchanged
    /// bytes needs no entry: `decode` leaves anything past the last triple
    /// untouched, which is already correct.
    static func encode(_ a: Data, _ b: Data) -> Data {
        precondition(a.count == b.count, "states must be the same size to delta-encode")
        var out = Data()
        a.withUnsafeBytes { aRaw in
            b.withUnsafeBytes { bRaw in
                guard let aBase = aRaw.baseAddress, let bBase = bRaw.baseAddress else { return }
                let count = aRaw.count
                /// Where the last literal run ended, the zero run before the next starts here.
                var written = 0
                var i = 0
                while i < count {
                    // Most of a state is unchanged. This runs on the main thread
                    // between two frames, so skip whole blocks where possible.
                    if count - i >= comparedBlock, memcmp(aBase + i, bBase + i, comparedBlock) == 0 {
                        i += comparedBlock
                        continue
                    }
                    let blockEnd = min(i + comparedBlock, count)
                    while i < blockEnd {
                        guard aRaw[i] != bRaw[i] else { i += 1; continue }
                        let start = i
                        while i < count, aRaw[i] != bRaw[i] { i += 1 }
                        appendVarint(UInt64(start - written), to: &out)
                        appendVarint(UInt64(i - start), to: &out)
                        out.append(contentsOf: (start..<i).lazy.map { aRaw[$0] ^ bRaw[$0] })
                        written = i
                    }
                }
            }
        }
        return out
    }

    /// Reverses `encode`, applying `delta` on top of `base` to produce the
    /// other endpoint of the pair it was built from.
    static func decode(_ delta: Data, into base: Data) -> Data {
        guard !delta.isEmpty else { return base }
        var result = base
        let deltaBytes = [UInt8](delta)
        var offset = 0
        result.withUnsafeMutableBytes { (resultRaw: UnsafeMutableRawBufferPointer) in
            let rp = resultRaw.bindMemory(to: UInt8.self)
            var cursor = 0
            while offset < deltaBytes.count {
                let zeroRun = Int(readVarint(deltaBytes, &offset))
                cursor += zeroRun
                let literalCount = Int(readVarint(deltaBytes, &offset))
                guard literalCount > 0, cursor + literalCount <= rp.count else { continue }
                for i in 0..<literalCount {
                    rp[cursor + i] ^= deltaBytes[offset + i]
                }
                cursor += literalCount
                offset += literalCount
            }
        }
        return result
    }

    private static func appendVarint(_ value: UInt64, to out: inout Data) {
        var v = value
        while v >= 0x80 {
            out.append(UInt8((v & 0x7F) | 0x80))
            v >>= 7
        }
        out.append(UInt8(v))
    }

    private static func readVarint(_ bytes: [UInt8], _ offset: inout Int) -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while offset < bytes.count {
            let byte = bytes[offset]
            offset += 1
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 { break }
            shift += 7
        }
        return result
    }
}

/// Byte-budgeted ring buffer of delta-encoded save states, newest at the back.
///
/// Sized in bytes rather than slot count: how well a captured delta
/// compresses depends entirely on the game (a static menu versus a fast
/// action scene), so a fixed slot count would either waste memory in quiet
/// stretches or blow past a sane budget in busy ones. Pushing past the budget
/// drops the oldest entries first, the same trade-off RetroArch's own rewind
/// buffer makes: in a demanding scene the window gets shorter rather than the
/// buffer growing without bound.
struct LibretroRewindBuffer {

    let maxBytes: Int
    private var entries: [Data] = []
    private(set) var totalBytes = 0

    init(maxBytes: Int) {
        self.maxBytes = maxBytes
    }

    var isEmpty: Bool { entries.isEmpty }
    var count: Int { entries.count }

    /// Appends the newest entry, evicting the oldest ones until back under
    /// budget. `removeFirst()` is O(n), but pushes happen only a handful of
    /// times a second and each one evicts at most a few entries, so this
    /// stays cheap without a dedicated deque.
    mutating func push(_ entry: Data) {
        entries.append(entry)
        totalBytes += entry.count
        while totalBytes > maxBytes, entries.count > 1 {
            totalBytes -= entries.removeFirst().count
        }
    }

    /// Removes and returns the most recently pushed entry not yet undone,
    /// i.e. the next step back from "now".
    mutating func popLast() -> Data? {
        guard let entry = entries.popLast() else { return nil }
        totalBytes -= entry.count
        return entry
    }

    mutating func removeAll() {
        entries.removeAll()
        totalBytes = 0
    }
}
