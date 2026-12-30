import Foundation

/// Turns what a pad does into menu steps while a menu covers the stream.
struct StreamPadMenuReader {
    var confirmsOnTheRight = false
    private var previous = StreamPadState.neutral
    private var stickX = EmulatorMenuStickAxis(negative: .left, positive: .right)
    private var stickY = EmulatorMenuStickAxis(negative: .up, positive: .down)

    /// Buttons that are held when the menu opens are no steps yet.
    mutating func begin(with state: StreamPadState) {
        previous = state
        stickX.reset()
        stickY.reset()
        _ = stickX.update(state.axes[0])
        _ = stickY.update(state.axes[1])
    }

    mutating func commands(for state: StreamPadState) -> [EmulatorMenuCommand] {
        defer { previous = state }
        let (confirm, back) = confirmsOnTheRight ? (1, 0) : (0, 1)
        let steps: [(button: Int, command: EmulatorMenuCommand)] = [
            (12, .up), (13, .down), (14, .left), (15, .right), (confirm, .confirm), (back, .back), (9, .back),
        ]
        return steps.filter { state.buttons[$0.button] > 0 && previous.buttons[$0.button] == 0 }.map(\.command)
            + [stickX.update(state.axes[0]), stickY.update(state.axes[1])].compactMap { $0 }
    }
}
