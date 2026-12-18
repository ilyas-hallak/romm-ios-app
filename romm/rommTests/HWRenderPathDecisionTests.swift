import Testing
@testable import romm

struct HWRenderPathDecisionTests {

    @Test func picksZeroCopyWhenMetalDeviceAvailableAndNoOverride() {
        let backend = HWRenderPathDecision.initialBackend(hasMetalDevice: true, debugOverride: nil)
        #expect(backend == .zeroCopy)
    }

    @Test func picksReadbackWhenNoMetalDevice() {
        let backend = HWRenderPathDecision.initialBackend(hasMetalDevice: false, debugOverride: nil)
        #expect(backend == .readback)
    }

    @Test func debugOverrideWinsEvenWithMetalDevice() {
        let backend = HWRenderPathDecision.initialBackend(hasMetalDevice: true, debugOverride: .readback)
        #expect(backend == .readback)
    }

    @Test func debugOverrideCannotForceZeroCopyWithoutDeviceCallerStillFallsBack() {
        // initialBackend alone can resolve to .zeroCopy here; LibretroFrontend's
        // caller is responsible for falling back when there is no actual device
        // to hand to hwRenderSetupZeroCopyTarget (see setupZeroCopyTarget's
        // `guard backend == .zeroCopy, let device else { ... }`).
        let backend = HWRenderPathDecision.initialBackend(hasMetalDevice: false, debugOverride: .zeroCopy)
        #expect(backend == .zeroCopy)
    }

    @Test func mupen64plusAlwaysGetsReadbackEvenWithMetalDevice() {
        let backend = HWRenderPathDecision.initialBackend(
            hasMetalDevice: true, debugOverride: nil, coreIdentifier: LibretroCore.mupen64plusNext.rawValue
        )
        #expect(backend == .readback)
    }

    @Test func pcsxRearmedStillGetsZeroCopyWithMetalDevice() {
        let backend = HWRenderPathDecision.initialBackend(
            hasMetalDevice: true, debugOverride: nil, coreIdentifier: LibretroCore.pcsxRearmed.rawValue
        )
        #expect(backend == .zeroCopy)
    }

    @Test func ppsspStillGetsZeroCopyWithMetalDevice() {
        let backend = HWRenderPathDecision.initialBackend(
            hasMetalDevice: true, debugOverride: nil, coreIdentifier: LibretroCore.ppsspp.rawValue
        )
        #expect(backend == .zeroCopy)
    }

    @Test func debugOverrideWinsOverMupen64plusReadbackOnlyRule() {
        let backend = HWRenderPathDecision.initialBackend(
            hasMetalDevice: true, debugOverride: .zeroCopy, coreIdentifier: LibretroCore.mupen64plusNext.rawValue
        )
        #expect(backend == .zeroCopy)
    }

    #if DEBUG
    @Test func environmentReadbackParsesToReadback() {
        #expect(HWRenderPathDecision.debugOverride(environment: ["ROMM_HW_RENDER_PATH": "readback"]) == .readback)
    }

    @Test func environmentZerocopyParsesToZeroCopy() {
        #expect(HWRenderPathDecision.debugOverride(environment: ["ROMM_HW_RENDER_PATH": "zerocopy"]) == .zeroCopy)
    }

    @Test func unsetEnvironmentYieldsNoOverride() {
        #expect(HWRenderPathDecision.debugOverride(environment: [:]) == nil)
    }

    @Test func unknownValueYieldsNoOverride() {
        #expect(HWRenderPathDecision.debugOverride(environment: ["ROMM_HW_RENDER_PATH": "bogus"]) == nil)
    }
    #endif
}
