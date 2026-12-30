import Foundation

enum TVStreamMenuTile: Hashable {
    case resume, settings, analog, quit

    var title: String {
        switch self {
        case .resume: "Resume"
        case .settings: "Settings"
        case .analog: "Analog Button"
        case .quit: "Save and Quit"
        }
    }

    var symbolName: String {
        switch self {
        case .resume: "play.fill"
        case .settings: "gearshape.fill"
        case .analog: "gamecontroller.fill"
        case .quit: "xmark.circle.fill"
        }
    }
}

enum TVStreamSetting: Hashable {
    case quality, frameRate, selectButton, controlsHint, statistics
}

/// Everything that can hold the focus over a stream.
enum TVStreamFocus: Hashable {
    case choice(TVStreamDialog.Choice)
    case tile(TVStreamMenuTile)
    case setting(TVStreamSetting)
    case closeSettings

    /// The item a pad moves to. `nil` when the command does not move there.
    static func next(after current: TVStreamFocus, by command: EmulatorMenuCommand, in items: [TVStreamFocus]) -> TVStreamFocus? {
        guard let index = items.firstIndex(of: current) else { return items.first }
        let isRow = if case .tile = current { true } else { false }
        switch command {
        case .left where isRow, .up where !isRow: return items[max(index - 1, 0)]
        case .right where isRow, .down where !isRow: return items[min(index + 1, items.count - 1)]
        default: return nil
        }
    }
}

extension StreamQuality {
    var title: String {
        switch self {
        case .standard: "Standard (540p)"
        case .high: "High (720p)"
        case .fullHD: "Full HD (1080p)"
        }
    }

    /// Wraps around, for a left/right stepper.
    func stepped(by delta: Int) -> StreamQuality {
        let all = Self.allCases
        let index = all.firstIndex(of: self)! + delta
        return all[(index % all.count + all.count) % all.count]
    }
}
