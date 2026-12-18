import Testing
@testable import romm

struct Mupen64PlusCoreOptionsTests {
    @Test func readsTheFirstChoiceAsDeclaredDefault() {
        #expect(Mupen64PlusCoreOptions.declaredDefault(in: "Analog Sensitivity; 100|105|110") == "100")
        #expect(Mupen64PlusCoreOptions.declaredDefault(in: "Single; only") == "only")
    }

    @Test func ignoresMalformedValues() {
        #expect(Mupen64PlusCoreOptions.declaredDefault(in: "no separator") == nil)
        #expect(Mupen64PlusCoreOptions.declaredDefault(in: "Empty; |a") == nil)
    }

    @Test func forcedValueWinsOverDeclaredDefault() {
        let declared = ["mupen64plus-cpucore": "dynamic_recompiler"]
        #expect(Mupen64PlusCoreOptions.answer(for: "mupen64plus-cpucore", declaredDefaults: declared) == "cached_interpreter")
    }

    @Test func fallsBackToDeclaredDefault() {
        let declared = ["mupen64plus-astick-sensitivity": "100"]
        #expect(Mupen64PlusCoreOptions.answer(for: "mupen64plus-astick-sensitivity", declaredDefaults: declared) == "100")
        #expect(Mupen64PlusCoreOptions.answer(for: "mupen64plus-unknown", declaredDefaults: declared) == nil)
    }

    @Test func leavesOtherCoresAlone() {
        let declared = ["ppsspp_cpu_core": "JIT"]
        #expect(Mupen64PlusCoreOptions.answer(for: "ppsspp_cpu_core", declaredDefaults: declared) == nil)
    }
}

struct ExperimentalCoreAvailabilityTests {
    private final class Preference: PExperimentalN64Preference {
        var isEnabled = false
    }

    private struct AllBundled: PLibretroCoreAvailability {
        func isAvailable(_ core: LibretroCore) -> Bool { true }
    }

    @Test func hidesN64UntilTurnedOn() {
        let preference = Preference()
        let availability = ExperimentalCoreAvailability(base: AllBundled(), n64Preference: preference)
        #expect(!availability.isAvailable(.mupen64plusNext))
        preference.isEnabled = true
        #expect(availability.isAvailable(.mupen64plusNext))
    }

    @Test func leavesOtherCoresUntouched() {
        let availability = ExperimentalCoreAvailability(base: AllBundled(), n64Preference: Preference())
        #expect(availability.isAvailable(.ppsspp))
    }
}
