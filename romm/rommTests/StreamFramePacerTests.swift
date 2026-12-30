import Foundation
import Testing
@testable import romm

struct StreamFramePacerTests {
    @Test(arguments: [50.0, 60.0])
    func evensOutUnevenArrivals(framesPerSecond: Double) {
        var pacer = StreamFramePacer(delay: 0.033, longestDelay: 0.1)
        let jitter = [0.0, 0.012, 0.002, 0.009, 0.0, 0.006]
        let arrivals: [Double] = (0..<600).map { Double($0) / framesPerSecond + jitter[$0 % jitter.count] }
        let shown = arrivals.map { pacer.showTime(arrival: $0) }

        let arrivalSpread = Self.spread(of: arrivals.suffix(300))
        let shownSpread = Self.spread(of: shown.suffix(300))
        #expect(arrivalSpread > 0.015)
        #expect(shownSpread < arrivalSpread / 5)
    }

    @Test func neverShowsAPictureBeforeItArrivedOrFarTooLate() {
        var pacer = StreamFramePacer(delay: 0.033, longestDelay: 0.1)
        // Steady, then a burst after a hiccup, then steady again.
        let steady: [Double] = (0..<60).map { Double($0) / 60 }
        let burst: [Double] = (0..<8).map { 1.08 + Double($0) * 0.001 }
        let steadyAgain: [Double] = (0..<60).map { 1.1 + Double($0) / 60 }
        for arrival in steady + burst + steadyAgain {
            let time = pacer.showTime(arrival: arrival)
            #expect(time >= arrival)
            #expect(time <= arrival + 0.1 + 0.000001)
        }
    }

    /// Every half second nothing arrives for 80 ms, then all of it at once.
    @Test func hidesRepeatedHiccupsAfterTheFirstOnes() {
        var pacer = StreamFramePacer(delay: 0.033, longestDelay: 0.1)
        let arrivals: [Double] = (0..<1200).map { index in
            let due = Double(index) / 60
            let hiccup = (due * 2).rounded(.down) / 2
            return max(due, hiccup > 0 ? hiccup + 0.08 : 0)
        }
        let shown = arrivals.map { pacer.showTime(arrival: $0) }
        #expect(Self.spread(of: arrivals.suffix(600)) > 0.08)
        #expect(Self.spread(of: shown.suffix(600)) < 0.02)
        #expect(pacer.delay > 0.05)
    }

    @Test func holdsPicturesBackLessOnceTheyComeInTime() {
        var pacer = StreamFramePacer(delay: 0.033, longestDelay: 0.1)
        _ = pacer.showTime(arrival: 0)
        for index in 0..<7 { _ = pacer.showTime(arrival: 0.12 + Double(index) * 0.0001) }
        #expect(pacer.delay > 0.08)
        for index in 1...6000 { _ = pacer.showTime(arrival: 0.12 + Double(index) / 60) }
        #expect(abs(pacer.delay - 0.033) < 0.001)
    }

    /// Like a menu that changes ten times a second, then the game again.
    @Test func aSlowSceneIsNotLate() {
        var pacer = StreamFramePacer(delay: 0.033, longestDelay: 0.1)
        let menu: [Double] = (0..<20).map { Double($0) / 10 }
        let game: [Double] = (0..<180).map { 2 + Double($0) / 60 }
        let waits = (menu + game).map { pacer.showTime(arrival: $0) - $0 }
        #expect(pacer.delay < 0.034)
        // Back to the usual wait within a second.
        #expect(waits.suffix(120).max()! < 0.04)
    }

    @Test func startsOverAfterAPause() {
        var pacer = StreamFramePacer(delay: 0.033, longestDelay: 0.1)
        _ = pacer.showTime(arrival: 1)
        #expect(abs(pacer.showTime(arrival: 5) - 5.033) < 0.000001)
    }

    private static func spread(of times: ArraySlice<Double>) -> Double {
        let gaps = zip(times.dropFirst(), times).map { $0 - $1 }
        return gaps.max()! - gaps.min()!
    }
}
