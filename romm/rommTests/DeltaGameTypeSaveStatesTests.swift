import Testing
@testable import romm

struct DeltaGameTypeSaveStatesTests {

    @Test func onlyGenesisRefusesStatesFromOtherEmulators() {
        for type in DeltaGameType.allCases {
            let expected = type != .genesis
            #expect(type.loadsStatesFromOtherEmulators == expected, "\(type) unexpected")
        }
    }
}
