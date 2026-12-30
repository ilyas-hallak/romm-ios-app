import Testing
@testable import romm

struct ControlsHintTests {
    private let dualSense = ConnectedPad(layout: .playStation, hasStickClicks: true, hasTouchpad: true)

    private func makeHint(
        pad: ConnectedPad,
        profile: ControllerProfile = .automatic,
        chosenSelect: SelectButton? = nil,
        speedHotkeys: SpeedHotkeys = .selectTriggers,
        canRewind: Bool = true
    ) -> ControlsHint {
        ControlsHint(
            pad: pad, profile: profile, chosenSelect: chosenSelect, speedHotkeys: speedHotkeys,
            canRewind: canRewind, symbols: [.select: "capsule.portrait", .l1: "l1.rectangle.roundedbottom"]
        )
    }

    private func buttons(_ title: String, in hint: ControlsHint) -> [ControlsHint.Button]? {
        hint.rows.first { $0.title == title }?.buttons
    }

    @Test func showsTheButtonsInUse() {
        let triggers = makeHint(pad: dualSense)
        #expect(buttons("Rewind", in: triggers) == [.select, .l2])
        #expect(buttons("Fast Forward", in: triggers) == [.select, .r2])

        let sticks = makeHint(pad: dualSense, speedHotkeys: .thumbsticks)
        #expect(buttons("Rewind", in: sticks) == [.l3])
        #expect(buttons("Fast Forward", in: sticks) == [.r3])
    }

    @Test func leavesOutRewindWhereTheGameHasNone() {
        #expect(buttons("Rewind", in: makeHint(pad: dualSense, canRewind: false)) == nil)
    }

    @Test func leavesOutTheSpeedOfAStream() {
        let hint = ControlsHint(pad: dualSense, profile: .automatic, chosenSelect: nil, speedHotkeys: nil, canRewind: false)
        #expect(hint.rows.map(\.title) == ["Select", "Menu"])
    }

    @Test func namesTheTriggersOnAPadWithoutStickClicks() {
        let pad = ConnectedPad(layout: .nintendo, hasStickClicks: false, hasTouchpad: false)
        #expect(buttons("Rewind", in: makeHint(pad: pad, speedHotkeys: .thumbsticks)) == [.select, .l2])
    }

    @Test func namesButtonsAfterTheProfileButSelectAfterThePad() {
        let automatic = makeHint(pad: dualSense)
        #expect(automatic.label(for: .l1) == "L1")
        #expect(automatic.symbols[.l1] != nil)

        let forced = makeHint(pad: dualSense, profile: .xbox)
        #expect(forced.label(for: .l1) == "LB")
        #expect(forced.label(for: .select) == "Touchpad")
        // The pad's own L1 symbol next to "LB" would contradict it.
        #expect(forced.symbols.isEmpty)
    }

    @Test func showsASymbolForSelectOnlyWhenItIsAButton() {
        #expect(makeHint(pad: dualSense).symbols[.select] == nil)
        let share = makeHint(pad: dualSense, chosenSelect: .standard)
        #expect(share.label(for: .select) == "Share")
        #expect(share.symbols[.select] != nil)
    }
}
