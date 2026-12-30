import Foundation

/// A card over the stream: what is going on, or what went wrong, and what the
/// player can do about it.
struct TVStreamDialog: Equatable {
    enum Choice: Hashable {
        case continuePlaying
        /// Ends the running game and starts this one.
        case replaceRunning
        /// Ends the running game, nothing starts.
        case endRunning
        case leaveRunning
        case keepMemoryCard
        case startFresh
        /// Starts all over.
        case tryAgain, streamAgain
        /// The session still runs, only the picture is gone.
        case reconnect, playHere
        case releaseAgain
        case cancel
        case saveAndQuit
        case close
    }

    let title: String
    var message: String?
    /// Shows a spinner, the app is working on it.
    var isBusy = false
    var choices: [Choice] = [.close]
    /// The game that `continuePlaying` and its siblings are about.
    var running: RunningStream?

    func label(for choice: Choice) -> String {
        switch choice {
        case .continuePlaying: "Continue Playing"
        case .replaceRunning: "Save It and Start This Game"
        case .endRunning: "Save and End It"
        case .keepMemoryCard: "Keep the Memory Card"
        case .startFresh: "Start Fresh"
        case .tryAgain, .reconnect, .releaseAgain: "Try Again"
        case .streamAgain: "Stream Again"
        case .playHere: "Play Here"
        case .cancel: "Cancel"
        case .saveAndQuit: "Save and Quit"
        case .leaveRunning: "Leave It Running"
        case .close where choices.contains(.endRunning): "Leave It Running"
        case .close where choices.contains(.continuePlaying) || choices.contains(.startFresh): "Cancel"
        case .close: "Close"
        }
    }

    func isDestructive(_ choice: Choice) -> Bool { choice == .startFresh }
}

// MARK: - Progress

extension TVStreamDialog {
    static let reserving = working("Reserving the Server")
    static let savingPreviousGame = working(
        "Saving the Previous Game",
        "The server is still saving the game before this one. Yours starts right after, this can take a minute."
    )
    static let starting = working("Starting the Game")
    static let unpacking = working("Unpacking the Game", "Large games can take a few minutes.")
    static let connecting = working("Connecting")
    static let reconnecting = working("Reconnecting", leaving: .saveAndQuit)
    static let changingFrameRate = working("Changing the Frame Rate", leaving: .saveAndQuit)
    static let closing = TVStreamDialog(title: "Saving and Closing", isBusy: true, choices: [])
    static let closingSlowly = TVStreamDialog(
        title: "Saving and Closing",
        message: "The server takes long to answer. You can close this, the app keeps trying.",
        isBusy: true
    )

    private static func working(_ title: String, _ message: String? = nil, leaving choice: Choice = .cancel) -> TVStreamDialog {
        TVStreamDialog(title: title, message: message, isBusy: true, choices: [choice])
    }
}

// MARK: - Problems

extension TVStreamDialog {
    static let leftApp = TVStreamDialog(
        title: "Game Saved",
        message: "You left the app, so the server saved the game and closed it.",
        choices: [.streamAgain, .close]
    )

    static func ended(reason: String?) -> TVStreamDialog {
        TVStreamDialog(
            title: "The Server Ended the Game",
            message: reason.map { "The server's admin wrote: \($0)" },
            choices: [.streamAgain, .close]
        )
    }

    /// Turned up while leaving. It can be the game just left or an older one.
    static func stillRunning(_ running: RunningStream) -> TVStreamDialog {
        TVStreamDialog(
            title: "A Game Is Still Running",
            message: "\(name(of: running)) is still running on the server.",
            choices: [.endRunning, .close],
            running: running
        )
    }

    static func failed(_ error: StreamingError) -> TVStreamDialog {
        let message = error.localizedDescription
        switch error {
        case .alreadyPlaying(let running):
            return TVStreamDialog(
                title: "A Game Is Still Running",
                message: "\(name(of: running)) is still running on the server.",
                choices: [.continuePlaying, .replaceRunning, .close],
                running: running
            )
        case .memoryCardFound(let card?):
            return TVStreamDialog(
                title: "Memory Card Found",
                message: "The server still holds a memory card with \(contents(of: card)). "
                    + "Keep it as yours, or erase it and start with an empty one?",
                choices: [.keepMemoryCard, .startFresh, .close]
            )
        case .memoryCardFound(nil):
            return TVStreamDialog(
                title: "Memory Card Found",
                message: "The server still holds a memory card, but cannot read it. Starting fresh erases it.",
                choices: [.close, .startFresh]
            )
        case .savingPreviousGame:
            return TVStreamDialog(
                title: "Still Saving",
                message: "The server is still saving the previous game. Nothing is lost, try again in a few minutes.",
                choices: [.tryAgain, .close]
            )
        case .busy, .holderUnknown:
            return TVStreamDialog(title: "The Server Is Busy", message: message, choices: [.tryAgain, .close])
        case .launchFailed, .launchTimedOut, .unreachable:
            return TVStreamDialog(title: "Can't Start the Stream", message: message, choices: [.tryAgain, .close])
        case .streamingServerUnreachable:
            return TVStreamDialog(title: "Streaming Server Not Reachable", message: message, choices: [.tryAgain, .cancel])
        case .notAllowed, .notStreamable, .invalidRoomAddress:
            return TVStreamDialog(title: "Can't Start the Stream", message: message)
        case .notReleased:
            return TVStreamDialog(title: "Can't End the Game", message: message, choices: [.releaseAgain, .close])
        }
    }

    /// - Parameter wasConnected: Whether this stream ever worked.
    static func closed(_ closure: StreamClosure, wasConnected: Bool) -> TVStreamDialog {
        switch closure {
        case .endedByServer:
            TVStreamDialog(
                title: "Playing Somewhere Else",
                message: "The game was opened on another device.",
                choices: [.playHere, .leaveRunning, .saveAndQuit]
            )
        case .noPicture:
            TVStreamDialog(
                title: "No Picture",
                message: "The server sends no picture this app can show. Trying again can help.",
                choices: [.reconnect, .saveAndQuit]
            )
        case .localNetworkDenied:
            TVStreamDialog(
                title: "No Access to the Local Network",
                message: "Allow this app in Settings \u{2192} Privacy & Security \u{2192} Local Network, then try again.",
                choices: [.reconnect, .saveAndQuit]
            )
        case .untrustedCertificate:
            TVStreamDialog(
                title: "Can't Trust the Stream",
                message: "Put the streaming container behind a reverse proxy with a valid certificate. "
                    + "Inside your home network it also works without one."
            )
        case .unencrypted:
            TVStreamDialog(
                title: "The Stream Is Not Encrypted",
                message: "That is only allowed in your home network. Use an https address for the streaming container."
            )
        case .rejected:
            TVStreamDialog(
                title: "The Stream Was Refused",
                message: "The server no longer accepts this session.",
                choices: [.tryAgain, .close]
            )
        case .connectionLost, .requested:
            TVStreamDialog(
                title: wasConnected ? "Connection Lost" : "Can't Open the Stream",
                message: wasConnected
                    ? "The stream did not come back. The server saves the game."
                    : "The game runs on the server, but its stream does not answer. Check the address of the streaming container.",
                choices: [.tryAgain, .close]
            )
        }
    }

    private static func name(of running: RunningStream) -> String { running.romName ?? "A game" }

    private static func contents(of card: FoundMemoryCard) -> String {
        let files = card.fileCount == 1 ? "1 file" : "\(card.fileCount) files"
        let size = Int64(card.totalBytes).formatted(.byteCount(style: .file).locale(Locale(identifier: "en_US")))
        return "\(files), \(size)"
    }
}
