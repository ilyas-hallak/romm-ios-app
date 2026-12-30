import Testing
@testable import romm

struct StateCoreScopeTests {
    private let deltaCore = StateCoreScope.deltaCore
    private let tvGambatte = StateCoreScope(emulatorTag: "libretro-gambatte_libretro_tvos", fileNameQualifier: "gambatte")
    private let iPhonePCSX = StateCoreScope(emulatorTag: "libretro-pcsx_rearmed_libretro_ios", fileNameQualifier: nil)

    @Test func appCoreDropsThePlatformSuffix() {
        #expect(StateCoreScope.appCore(ofTag: "libretro-pcsx_rearmed_libretro_ios") == "pcsx_rearmed")
        #expect(StateCoreScope.appCore(ofTag: "libretro-pcsx_rearmed_libretro_tvos") == "pcsx_rearmed")
        #expect(StateCoreScope.appCore(ofTag: "delta-ios") == "delta-ios")
    }

    @Test func appCoreIsNilForNoTagOrAnotherClientsTag() {
        #expect(StateCoreScope.appCore(ofTag: nil) == nil)
        #expect(StateCoreScope.appCore(ofTag: "gambatte") == nil)
        #expect(StateCoreScope.appCore(ofTag: "libretro-") == nil)
    }

    @Test func aCoreNeverAcceptsAnotherOfTheAppsCores() {
        #expect(!tvGambatte.accepts(stateTaggedWith: "delta-ios"))
        #expect(!deltaCore.accepts(stateTaggedWith: "libretro-gambatte_libretro_tvos"))
        #expect(!deltaCore.accepts(stateTaggedWith: "libretro-mgba_libretro_tvos"))
    }

    @Test func theSameCoreIsAcceptedAcrossDevices() {
        #expect(iPhonePCSX.accepts(stateTaggedWith: "libretro-pcsx_rearmed_libretro_tvos"))
        #expect(deltaCore.accepts(stateTaggedWith: "delta-ios"))
    }

    @Test func untaggedAndForeignStatesAreAcceptedAsBefore() {
        #expect(tvGambatte.accepts(stateTaggedWith: nil))
        #expect(deltaCore.accepts(stateTaggedWith: "mgba"))
    }

    @Test func statesOfAStreamedGameAreNotAccepted() {
        #expect(!iPhonePCSX.accepts(stateTaggedWith: "duckstation"))
        #expect(!iPhonePCSX.accepts(stateTaggedWith: "PCSX2"))
        #expect(iPhonePCSX.accepts(stateTaggedWith: "pcsx_rearmed"))
    }

    @Test func fileNameCarriesTheQualifier() {
        #expect(deltaCore.fileName(slot: 3) == "slot3.state")
        #expect(tvGambatte.fileName(slot: 3) == "slot3.gambatte.state")
    }

    @Test func theIPhoneKeepsItsTagsAndFileNames() {
        #expect(StateCoreScope.forPlatform(slug: "gba") == .deltaCore)
        #expect(StateCoreScope.forPlatform(slug: "psx") == iPhonePCSX)
        #expect(StateCoreScope.libretro(.pcsxRearmed) == iPhonePCSX)
        #expect(StateCoreScope.forPlatform(slug: "unknown-platform") == nil)
        #expect(StateCoreScope.forPlatform(slug: nil) == nil)
    }

    @Test func aQualifiedFileNameStillParsesToItsSlot() {
        #expect(StateSlots.slot(fromFileName: "slot7.pcsx_rearmed.state") == 7)
        #expect(StateSlots.slot(fromFileName: "slot7.state") == 7)
    }

    /// Only a platform the iPhone also plays through the same libretro core
    /// shares its states with the Apple TV.
    @Test func onlyTheSameLibretroCoreSharesStatesWithTheIPhone() {
        #expect(StateCoreScope.iPhoneSharesStates(platformSlug: "psx", with: .pcsxRearmed))
        #expect(StateCoreScope.iPhoneSharesStates(platformSlug: "gamegear", with: .genesisPlusGX))
        #expect(!StateCoreScope.iPhoneSharesStates(platformSlug: "genesis", with: .genesisPlusGX))
        #expect(!StateCoreScope.iPhoneSharesStates(platformSlug: "gba", with: .mgba))
        #expect(!StateCoreScope.iPhoneSharesStates(platformSlug: "lynx", with: .handy))
        #expect(!StateCoreScope.iPhoneSharesStates(platformSlug: nil, with: .pcsxRearmed))
    }
}
