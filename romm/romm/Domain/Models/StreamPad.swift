import Foundation

/// One moment of a controller in the browser's standard layout, which is what
/// the server expects. It shows games an Xbox 360 pad, whatever is connected.
nonisolated struct StreamPadState: Equatable, Sendable {
    /// A, B, X, Y, LB, RB, LT, RT, Back, Start, L3, R3, up, down, left, right, Guide.
    var buttons = [Float](repeating: 0, count: 17)
    /// Left x, left y, right x, right y. Down is positive.
    var axes = [Float](repeating: 0, count: 4)

    static let neutral = StreamPadState()

    /// Everything that has to be sent to get from `previous` to this state.
    func messages(since previous: StreamPadState) -> [StreamPadMessage] {
        let changedButtons = buttons.indices.filter { buttons[$0] != previous.buttons[$0] }
            .map { StreamPadMessage.button($0, value: buttons[$0]) }
        let changedAxes = axes.indices.filter { axes[$0] != previous.axes[$0] }
            .map { StreamPadMessage.axis($0, value: axes[$0]) }
        return changedButtons + changedAxes
    }
}

nonisolated enum StreamPadMessage: Equatable, Sendable {
    case connected(name: String)
    case disconnected
    case button(Int, value: Float)
    case axis(Int, value: Float)
    /// Without one every two seconds the server lets go of all held buttons.
    case heartbeat
}
