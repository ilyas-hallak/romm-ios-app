import GameController
import os
import Testing
@testable import romm

@MainActor
struct StreamPadInputTests {
    private func state(_ pressed: Int..., axes: [Float] = [0, 0, 0, 0]) -> StreamPadState {
        var state = StreamPadState()
        pressed.forEach { state.buttons[$0] = 1 }
        state.axes = axes
        return state
    }

    @Test func stepsThroughAMenu() {
        var reader = StreamPadMenuReader()
        #expect(reader.commands(for: state(13)) == [.down])
        #expect(reader.commands(for: state(13)) == [])
        #expect(reader.commands(for: state(0)) == [.confirm])
        #expect(reader.commands(for: state(1)) == [.back])
        // Down is positive on the wire.
        #expect(reader.commands(for: state(axes: [0, 1, 0, 0])) == [.down])
        #expect(reader.commands(for: state(axes: [0, 0.9, 0, 0])) == [])
        #expect(reader.commands(for: state(axes: [-1, 0, 0, 0])) == [.left])
    }

    @Test func confirmsOnTheRightForANintendoLayout() {
        var reader = StreamPadMenuReader()
        reader.confirmsOnTheRight = true
        #expect(reader.commands(for: state(1)) == [.confirm])
        #expect(reader.commands(for: state(0)) == [.back])
    }

    @Test func whatIsHeldWhenTheMenuOpensIsNoStep() {
        var reader = StreamPadMenuReader()
        reader.begin(with: state(0, axes: [1, 0, 0, 0]))
        #expect(reader.commands(for: state(0, axes: [1, 0, 0, 0])) == [])
        #expect(reader.commands(for: state()) == [])
        #expect(reader.commands(for: state(0)) == [.confirm])
    }

    /// Start and Select also open and close the menu, one of them comes first.
    @Test func startGoesBackOnlyWhenItWasPressedAlone() {
        var reader = StreamPadMenuReader()
        #expect(reader.commands(for: state(9)) == [])
        #expect(reader.commands(for: state()) == [.back])
        #expect(reader.commands(for: state(9)) == [])
        #expect(reader.commands(for: state(8, 9)) == [])
        #expect(reader.commands(for: state()) == [])
        reader.begin(with: state(8, 9))
        #expect(reader.commands(for: state()) == [])
    }

    @Test func shouldersOrSelectAndStartOpenTheMenu() {
        #expect(state(4, 5).isMenuShortcut && state(8, 9).isMenuShortcut)
        #expect(!state(4).isMenuShortcut && !state(8).isMenuShortcut && !state(4, 9).isMenuShortcut)
    }

    /// The press that closed the menu belonged to the menu.
    @Test func theGameSeesAButtonOnlyOnceItIsPressedAgain() {
        let sent = OSAllocatedUnfairLock(initialState: [StreamPadMessage]())
        let input = StreamPadInput()
        input.use(GCController.withExtendedGamepad(), mapping: .init())
        input.connect { message in sent.withLock { $0.append(message) } }
        input.update(state(1))
        input.setInMenu(true)
        input.update(state())
        input.update(state(0))
        input.setInMenu(false)
        input.update(state(0, 12))
        input.update(state())
        input.update(state(0))
        input.disconnect()

        let presses = sent.withLock { $0 }.filter { if case .button = $0 { true } else { false } }
        #expect(presses == [
            .button(1, value: 1), .button(1, value: 0), .button(12, value: 1), .button(12, value: 0), .button(0, value: 1),
        ])
        #expect(sent.withLock { $0.last } == .disconnected)
    }
}
