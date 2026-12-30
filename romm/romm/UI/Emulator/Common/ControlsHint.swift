import GameController
import SwiftUI

/// Which buttons do what in a running game, named the way the pad prints them.
struct ControlsHint: Equatable {
    nonisolated enum Button: Hashable {
        case select, l1, r1, l2, r2, l3, r3
    }

    struct Row: Equatable, Identifiable {
        let title: String
        let buttons: [Button]
        var isHeld = false

        var id: String { title }
    }

    let rows: [Row]
    let layout: ControllerLayout
    let selectLabel: String
    let symbols: [Button: String]

    /// - Parameters:
    ///   - speedHotkeys: Nil for a stream, which can neither rewind nor go faster.
    ///   - symbols: What the system draws for the buttons of `pad`.
    init(
        pad: ConnectedPad,
        profile: ControllerProfile,
        chosenSelect: SelectButton?,
        speedHotkeys: SpeedHotkeys?,
        canRewind: Bool,
        symbols: [Button: String] = [:]
    ) {
        let selectButton = SelectButton.resolved(chosen: chosenSelect, hasTouchpad: pad.hasTouchpad)
        layout = profile.layout(detected: pad.layout)
        selectLabel = selectButton.label(hasTouchpad: pad.hasTouchpad)
        rows = Self.rows(speedHotkeys: speedHotkeys?.supported(hasStickClicks: pad.hasStickClicks), canRewind: canRewind)
        // With another profile picked, the symbols of the pad would contradict the names.
        var symbols = layout == pad.layout ? symbols : [:]
        // A symbol does not say that the touchpad has to be clicked.
        if selectButton == .touchpad { symbols[.select] = nil }
        self.symbols = symbols
    }

    private static func rows(speedHotkeys: SpeedHotkeys?, canRewind: Bool) -> [Row] {
        var rows = [Row(title: "Select", buttons: [.select]), Row(title: "Menu", buttons: [.l1, .r1])]
        guard let speedHotkeys else { return rows }
        let usesSticks = speedHotkeys == .thumbsticks
        if canRewind {
            rows.append(Row(title: "Rewind", buttons: usesSticks ? [.l3] : [.select, .l2], isHeld: true))
        }
        rows.append(Row(title: "Fast Forward", buttons: usesSticks ? [.r3] : [.select, .r2], isHeld: true))
        return rows
    }

    func label(for button: Button) -> String {
        switch button {
        case .select: selectLabel
        case .l1: layout.l1Label
        case .r1: layout.r1Label
        case .l2: layout.l2Label
        case .r2: layout.r2Label
        case .l3: layout.l3Label
        case .r3: layout.r3Label
        }
    }
}

extension ControlsHint {
    init(
        controller: GCController,
        profile: ControllerProfile,
        chosenSelect: SelectButton?,
        speedHotkeys: SpeedHotkeys?,
        canRewind: Bool
    ) {
        let pad = controller.extendedGamepad
        let elements: [Button: GCControllerElement?] = [
            // The symbols of the shoulder buttons only repeat the label.
            .select: pad?.buttonOptions,
            .l3: pad?.leftThumbstickButton, .r3: pad?.rightThumbstickButton,
        ]
        self.init(
            pad: ConnectedPad(controller),
            profile: profile,
            chosenSelect: chosenSelect,
            speedHotkeys: speedHotkeys,
            canRewind: canRewind,
            symbols: elements.compactMapValues { $0?.sfSymbolsName }
        )
    }
}

/// Shows the hint for a moment when the game starts and when another pad
/// connects. Takes no input.
struct ControlsHintOverlay: View {
    /// Behind the menu the hint waits, and starts over when it was cut short.
    let isGameVisible: Bool
    /// Read every time, so it always shows what is set right now.
    let makeHint: () -> ControlsHint?

    private struct Trigger: Equatable {
        let isGameVisible: Bool
        let connections: Int
    }

    @State private var connections = 0
    /// The `connections` whose hint had its full time on screen.
    @State private var finished: Int?
    @State private var hint: ControlsHint?

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            if let hint { ControlsHintView(hint: hint).transition(.opacity) }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.25), value: hint)
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { notification in
            // The Siri Remote connects too, every time it wakes up.
            guard (notification.object as? GCController)?.extendedGamepad != nil else { return }
            connections += 1
        }
        .task(id: Trigger(isGameVisible: isGameVisible, connections: connections)) {
            hint = isGameVisible && finished != connections ? makeHint() : nil
            guard hint != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            hint = nil
            finished = connections
        }
    }
}

private struct ControlsHintView: View {
    let hint: ControlsHint

    var body: some View {
        HStack(spacing: 40) {
            ForEach(hint.rows) { row in
                HStack(spacing: 10) {
                    ForEach(Array(row.buttons.enumerated()), id: \.offset) { index, button in
                        if index > 0 { Text("+").foregroundStyle(.white.opacity(0.6)) }
                        buttonLabel(button)
                    }
                    Text(row.isHeld ? "\(row.title) (hold)" : row.title)
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
        }
        .font(RommTypography.caption)
        .foregroundStyle(.white)
        .lineLimit(1)
        .padding(.vertical, 16)
        .padding(.horizontal, 32)
        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: RommRadii.field))
        .padding(.bottom, 60)
    }

    private func buttonLabel(_ button: ControlsHint.Button) -> some View {
        HStack(spacing: 6) {
            if let symbol = hint.symbols[button] { Image(systemName: symbol) }
            Text(hint.label(for: button)).fontWeight(.semibold)
        }
    }
}
