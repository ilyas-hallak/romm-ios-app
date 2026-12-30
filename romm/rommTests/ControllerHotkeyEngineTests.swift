//
//  ControllerHotkeyEngineTests.swift
//  rommTests
//
//  The Select-held hotkey state machine: whether a lone Select still reaches
//  the core, which combo claims which button in either order, the tolerance
//  around Select's own window, and that a hold-to-fast-forward combo ends
//  cleanly from either side releasing first.
//
//  Every mutating call is assigned to a local `let` before `#expect`: the
//  macro's expansion captures its argument by value, so `#expect(engine.foo())`
//  on a mutating method fails to compile.
//

import Testing
@testable import romm

struct ControllerHotkeyEngineTests {
    @Test func selectReleasedBeforeTheWindowStaysPendingUntilItElapses() {
        var engine = ControllerHotkeyEngine()
        let press = engine.selectPressed()
        #expect(press.scheduleComboTimeout)
        // Nothing to send yet: the window keeps running so a trailing button
        // press can still complete the combo.
        let release = engine.selectReleased()
        #expect(release.core == .nothing)
        let elapsed = engine.comboWindowElapsed()
        #expect(elapsed == .forwardAsTap)
    }

    @Test func selectHeldPastTheWindowIsForwardedAsAPress() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        let elapsed = engine.comboWindowElapsed()
        #expect(elapsed == .forwardAsPress)
        let outcome = engine.selectReleased()
        #expect(outcome.core == .release)
        #expect(outcome.cleanup.isEmpty)
    }

    @Test func aSecondSelectPressWhileAlreadyDownSchedulesNoSecondTimeout() {
        var engine = ControllerHotkeyEngine()
        let first = engine.selectPressed()
        let second = engine.selectPressed()
        #expect(first.scheduleComboTimeout)
        #expect(!second.scheduleComboTimeout)
        #expect(second.retroactiveClaims.isEmpty)
    }

    @Test func aSecondSelectPressWhileTheToleranceWindowIsStillOpenIsIgnored() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        _ = engine.selectReleased()
        let second = engine.selectPressed()
        #expect(!second.scheduleComboTimeout)
        #expect(second.retroactiveClaims.isEmpty)
    }

    @Test func comboWindowElapsedWithoutASelectPressIsANoOp() {
        var engine = ControllerHotkeyEngine()
        let elapsed = engine.comboWindowElapsed()
        #expect(elapsed == .nothing)
    }

    @Test func theWindowElapsingAfterAComboAlreadyFiredIsANoOp() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        let action = engine.buttonPressed(.r1)
        #expect(action == .quickSave)
        let elapsed = engine.comboWindowElapsed()
        #expect(elapsed == .nothing)
    }

    @Test func r1WhileSelectIsPendingQuickSavesAndClaimsTheButton() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        let pressAction = engine.buttonPressed(.r1)
        #expect(pressAction == .quickSave)
        let release = engine.buttonReleased(.r1)
        #expect(release.consumed)
        #expect(release.action == nil)
        // Select itself never reaches the core: it was used as a modifier.
        let outcome = engine.selectReleased()
        #expect(outcome.core == .nothing)
        #expect(outcome.cleanup.isEmpty)
    }

    @Test func l1WhileSelectIsPendingQuickLoads() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        let action = engine.buttonPressed(.l1)
        #expect(action == .quickLoad)
    }

    @Test func r2HeldStartsFastForwardAndReleasingItEndsIt() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        let pressAction = engine.buttonPressed(.r2)
        #expect(pressAction == .setFastForwarding(true))
        let release = engine.buttonReleased(.r2)
        #expect(release.consumed)
        #expect(release.action == .setFastForwarding(false))
    }

    @Test func releasingSelectWhileR2IsStillHeldAlsoEndsFastForward() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        let pressAction = engine.buttonPressed(.r2)
        #expect(pressAction == .setFastForwarding(true))
        // R2 is still physically down; letting go of Select first must not
        // leave the game stuck at fast-forward speed.
        let outcome = engine.selectReleased()
        #expect(outcome.core == .nothing)
        #expect(outcome.cleanup == [.setFastForwarding(false)])
    }

    @Test func l2HeldStartsRewindAndReleasingItEndsIt() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        let pressAction = engine.buttonPressed(.l2)
        #expect(pressAction == .setRewinding(true))
        let release = engine.buttonReleased(.l2)
        #expect(release.consumed)
        #expect(release.action == .setRewinding(false))
    }

    @Test func releasingSelectWhileL2IsStillHeldAlsoEndsRewind() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        let pressAction = engine.buttonPressed(.l2)
        #expect(pressAction == .setRewinding(true))
        let outcome = engine.selectReleased()
        #expect(outcome.core == .nothing)
        #expect(outcome.cleanup == [.setRewinding(false)])
    }

    /// Both hold combos can be engaged at once (R2 and L2 are different
    /// shoulder buttons); releasing Select first must end both.
    @Test func releasingSelectEndsBothFastForwardAndRewindIfBothAreHeld() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        _ = engine.buttonPressed(.r2)
        _ = engine.buttonPressed(.l2)
        let outcome = engine.selectReleased()
        #expect(outcome.cleanup.contains(.setFastForwarding(false)))
        #expect(outcome.cleanup.contains(.setRewinding(false)))
    }

    @Test func buttonsPassThroughWhenSelectIsNotHeld() {
        var engine = ControllerHotkeyEngine()
        #expect(engine.buttonPressed(.r1) == nil)
        #expect(engine.buttonPressed(.l1) == nil)
        #expect(engine.buttonPressed(.r2) == nil)
        #expect(engine.buttonPressed(.l2) == nil)
    }

    @Test func buttonsPassThroughOnceSelectWasForwardedToTheCore() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        let elapsed = engine.comboWindowElapsed()
        #expect(elapsed == .forwardAsPress)
        // The window elapsed without a combo: Select is now real input to the
        // core, so a later L1/R1/R2 press is ordinary gameplay, not a combo.
        let action = engine.buttonPressed(.r1)
        #expect(action == nil)
    }

    @Test func anUnclaimedReleaseIsNotConsumed() {
        var engine = ControllerHotkeyEngine()
        let release = engine.buttonReleased(.l1)
        #expect(!release.consumed)
        #expect(release.action == nil)
    }

    @Test func oneShotActionsCanFireAgainWhileSelectStaysHeld() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        let firstPress = engine.buttonPressed(.r1)
        #expect(firstPress == .quickSave)
        _ = engine.buttonReleased(.r1)
        // Select is still down; pressing R1 again saves again.
        let secondPress = engine.buttonPressed(.r1)
        #expect(secondPress == .quickSave)
    }

    @Test func aFreshSelectPressAfterAFullReleaseStartsOverIdle() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        let firstPress = engine.buttonPressed(.r1)
        #expect(firstPress == .quickSave)
        _ = engine.selectReleased()
        // Nothing left over from the previous hold.
        let staleAction = engine.buttonPressed(.r1)
        #expect(staleAction == nil)
        let scheduled = engine.selectPressed()
        #expect(scheduled.scheduleComboTimeout)
    }

    // MARK: - Tolerance: Select released early, button follows within the window

    @Test func aButtonPressedAfterSelectWasReleasedEarlyStillClaimsTheCombo() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        _ = engine.selectReleased()
        let action = engine.buttonPressed(.r2)
        #expect(action == .setFastForwarding(true))
    }

    @Test func releasingThatButtonStillEndsItsHoldActionNormally() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        _ = engine.selectReleased()
        _ = engine.buttonPressed(.l2)
        let release = engine.buttonReleased(.l2)
        #expect(release.consumed)
        #expect(release.action == .setRewinding(false))
    }

    // MARK: - Tolerance: a button pressed first, Select follows within the window

    @Test func buttonPressedWhileSelectIsIdleOpensAClaimWindow() {
        var engine = ControllerHotkeyEngine()
        let shouldSchedule = engine.buttonPressedWithoutSelect(.l2)
        #expect(shouldSchedule)
    }

    @Test func selectPressedWhileAButtonClaimIsOpenReclaimsItRetroactively() {
        var engine = ControllerHotkeyEngine()
        _ = engine.buttonPressedWithoutSelect(.l2)
        let result = engine.selectPressed()
        #expect(!result.scheduleComboTimeout)
        #expect(result.retroactiveClaims == [.init(button: .l2, action: .setRewinding(true))])
    }

    @Test func selectPressedReclaimsEveryOpenButtonClaim() {
        var engine = ControllerHotkeyEngine()
        _ = engine.buttonPressedWithoutSelect(.r2)
        _ = engine.buttonPressedWithoutSelect(.l2)
        let result = engine.selectPressed()
        let claimedButtons = Set(result.retroactiveClaims.map(\.button))
        #expect(claimedButtons == [.r2, .l2])
    }

    @Test func releasingARetroactivelyClaimedButtonEndsItsHoldAction() {
        var engine = ControllerHotkeyEngine()
        _ = engine.buttonPressedWithoutSelect(.l2)
        _ = engine.selectPressed()
        let release = engine.buttonReleased(.l2)
        #expect(release.consumed)
        #expect(release.action == .setRewinding(false))
    }

    @Test func releasingSelectAfterARetroactiveClaimEndsTheHoldActionToo() {
        var engine = ControllerHotkeyEngine()
        _ = engine.buttonPressedWithoutSelect(.l2)
        _ = engine.selectPressed()
        let outcome = engine.selectReleased()
        #expect(outcome.core == .nothing)
        #expect(outcome.cleanup == [.setRewinding(false)])
    }

    @Test func releasingAButtonBeforeSelectArrivesClosesItsClaim() {
        var engine = ControllerHotkeyEngine()
        _ = engine.buttonPressedWithoutSelect(.r1)
        let release = engine.buttonReleased(.r1)
        #expect(!release.consumed)
        let result = engine.selectPressed()
        #expect(result.retroactiveClaims.isEmpty)
    }

    @Test func aButtonClaimWindowElapsingClosesItForALaterSelect() {
        var engine = ControllerHotkeyEngine()
        _ = engine.buttonPressedWithoutSelect(.r1)
        engine.buttonClaimWindowElapsed(.r1)
        let result = engine.selectPressed()
        #expect(result.retroactiveClaims.isEmpty)
    }

    @Test func buttonPressedWithoutSelectDoesNothingOnceSelectWasForwardedToTheCore() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        _ = engine.comboWindowElapsed()
        let shouldSchedule = engine.buttonPressedWithoutSelect(.r1)
        #expect(!shouldSchedule)
    }

    // MARK: - Force reset (detach, menu, preference reload)

    @Test func forceResetEndsAnActiveHoldImmediately() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        _ = engine.buttonPressed(.l2)
        let result = engine.forceReset()
        #expect(!result.releaseSelect)
        #expect(result.cleanup == [.setRewinding(false)])
    }

    @Test func forceResetReleasesSelectIfItHadAlreadyBeenForwardedToTheCore() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        _ = engine.comboWindowElapsed()
        let result = engine.forceReset()
        #expect(result.releaseSelect)
    }

    @Test func forceResetClosesOpenButtonClaimsToo() {
        var engine = ControllerHotkeyEngine()
        _ = engine.buttonPressedWithoutSelect(.r2)
        _ = engine.forceReset()
        let result = engine.selectPressed()
        #expect(result.retroactiveClaims.isEmpty)
    }

    @Test func aFreshSelectPressWorksAgainAfterForceReset() {
        var engine = ControllerHotkeyEngine()
        _ = engine.selectPressed()
        _ = engine.forceReset()
        let result = engine.selectPressed()
        #expect(result.scheduleComboTimeout)
    }

    // MARK: - Stick clicks

    @Test func holdingAStickClickRunsItsActionUntilRelease() {
        var engine = ControllerHotkeyEngine()
        #expect(engine.thumbstickPressed(.left) == .setRewinding(true))
        #expect(engine.thumbstickPressed(.left) == nil)
        #expect(engine.thumbstickReleased(.left) == .setRewinding(false))
        #expect(engine.thumbstickReleased(.left) == nil)
        #expect(engine.thumbstickPressed(.right) == .setFastForwarding(true))
        #expect(engine.thumbstickReleased(.right) == .setFastForwarding(false))
    }

    @Test func aQuickSaveDoesNotEndAHeldStickClick() {
        var engine = ControllerHotkeyEngine()
        _ = engine.thumbstickPressed(.right)
        _ = engine.selectPressed()
        #expect(engine.buttonPressed(.r1) == .quickSave)
        #expect(engine.selectReleased().cleanup.isEmpty)
        #expect(engine.thumbstickReleased(.right) == .setFastForwarding(false))
    }

    @Test func forceResetEndsAHeldStickClick() {
        var engine = ControllerHotkeyEngine()
        _ = engine.thumbstickPressed(.left)
        #expect(engine.forceReset().cleanup == [.setRewinding(false)])
        #expect(engine.thumbstickReleased(.left) == nil)
    }
}
