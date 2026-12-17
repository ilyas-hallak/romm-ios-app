import Testing
@testable import romm

@MainActor
struct DisplayRefreshRateMatcherTests {
    @Test func requestsTheCoresRate() {
        let display = SpyDisplayCriteriaMatching()
        let matcher = DisplayRefreshRateMatcher(matcher: display, hintPreference: InMemoryPALFrameRateHintPreference())

        matcher.coreFPSChanged(to: 50.0)

        #expect(display.requestedRefreshRate == 50.0)
    }

    @Test func picksUpARetimeWhileRunning() {
        let display = SpyDisplayCriteriaMatching()
        let matcher = DisplayRefreshRateMatcher(matcher: display, hintPreference: InMemoryPALFrameRateHintPreference())

        matcher.coreFPSChanged(to: 60.0)
        matcher.coreFPSChanged(to: 50.0)

        #expect(display.requestedRefreshRate == 50.0)
    }

    @Test func ignoresABogusRate() {
        let display = SpyDisplayCriteriaMatching()
        let matcher = DisplayRefreshRateMatcher(matcher: display, hintPreference: InMemoryPALFrameRateHintPreference())

        matcher.coreFPSChanged(to: 0)
        matcher.coreFPSChanged(to: -5)
        matcher.coreFPSChanged(to: .nan)

        #expect(display.requestedRefreshRate == nil)
    }

    @Test func resetDoesNothingBeforeARateWasRequested() {
        let display = SpyDisplayCriteriaMatching()
        let matcher = DisplayRefreshRateMatcher(matcher: display, hintPreference: InMemoryPALFrameRateHintPreference())

        matcher.reset()

        #expect(display.requestedRefreshRate == nil)
    }

    @Test func resetClearsAPreviouslyRequestedRate() {
        let display = SpyDisplayCriteriaMatching()
        let matcher = DisplayRefreshRateMatcher(matcher: display, hintPreference: InMemoryPALFrameRateHintPreference())
        matcher.coreFPSChanged(to: 50.0)

        matcher.reset()

        #expect(display.requestedRefreshRate == nil)
    }

    @Test func suspendClearsTheDisplayButResumeBringsItBack() {
        let display = SpyDisplayCriteriaMatching()
        let matcher = DisplayRefreshRateMatcher(matcher: display, hintPreference: InMemoryPALFrameRateHintPreference())
        matcher.coreFPSChanged(to: 50.0)

        matcher.suspend()
        #expect(display.requestedRefreshRate == nil)

        matcher.resumeIfNeeded()
        #expect(display.requestedRefreshRate == 50.0)
    }

    @Test func resumeDoesNothingWithoutAPriorRequest() {
        let display = SpyDisplayCriteriaMatching()
        let matcher = DisplayRefreshRateMatcher(matcher: display, hintPreference: InMemoryPALFrameRateHintPreference())

        matcher.resumeIfNeeded()

        #expect(display.requestedRefreshRate == nil)
    }

    @Test func showsTheHintOnlyWhenMatchingIsOffAndTheRateIsOffSixty() {
        let onMatcher = DisplayRefreshRateMatcher(
            matcher: SpyDisplayCriteriaMatching(isDisplayCriteriaMatchingEnabled: true),
            hintPreference: InMemoryPALFrameRateHintPreference()
        )
        onMatcher.coreFPSChanged(to: 50.0)
        #expect(!onMatcher.shouldShowHint)

        let offMatcher = DisplayRefreshRateMatcher(
            matcher: SpyDisplayCriteriaMatching(isDisplayCriteriaMatchingEnabled: false),
            hintPreference: InMemoryPALFrameRateHintPreference()
        )
        offMatcher.coreFPSChanged(to: 59.94)
        #expect(!offMatcher.shouldShowHint)

        offMatcher.coreFPSChanged(to: 50.0)
        #expect(offMatcher.shouldShowHint)
    }

    @Test func hidesTheHintOnceDismissed() {
        let hint = InMemoryPALFrameRateHintPreference()
        let matcher = DisplayRefreshRateMatcher(
            matcher: SpyDisplayCriteriaMatching(isDisplayCriteriaMatchingEnabled: false),
            hintPreference: hint
        )
        matcher.coreFPSChanged(to: 50.0)
        #expect(matcher.shouldShowHint)

        matcher.dismissHint()

        #expect(!matcher.shouldShowHint)
        #expect(hint.hasDismissedHint)
    }

    @Test func hidesTheHintAfterReset() {
        let matcher = DisplayRefreshRateMatcher(
            matcher: SpyDisplayCriteriaMatching(isDisplayCriteriaMatchingEnabled: false),
            hintPreference: InMemoryPALFrameRateHintPreference()
        )
        matcher.coreFPSChanged(to: 50.0)

        matcher.reset()

        #expect(!matcher.shouldShowHint)
    }
}

@MainActor
final class SpyDisplayCriteriaMatching: PDisplayCriteriaMatching {
    var isDisplayCriteriaMatchingEnabled: Bool
    var requestedRefreshRate: Double?

    init(isDisplayCriteriaMatchingEnabled: Bool = false) {
        self.isDisplayCriteriaMatchingEnabled = isDisplayCriteriaMatchingEnabled
    }
}
