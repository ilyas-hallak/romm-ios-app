import Testing
@testable import romm

struct TVPauseMenuNavigationTests {
    @Test(arguments: [
        (TVPauseMenuItem.resume, EmulatorMenuCommand.down, TVPauseMenuItem.fastForward),
        (.fastForward, .down, .slot),
        (.slot, .down, .save),
        (.save, .down, .load),
        (.load, .down, .undoSave),
        (.undoSave, .down, .undoLoad),
        (.undoLoad, .down, .reset),
        (.reset, .down, .quit),
        (.quit, .down, .quit),
        (.quit, .up, .reset),
        (.reset, .up, .undoLoad),
        (.undoLoad, .up, .undoSave),
        (.undoSave, .up, .load),
        (.load, .up, .save),
        (.save, .up, .slot),
        (.slot, .up, .fastForward),
        (.fastForward, .up, .resume),
        (.resume, .up, .palFrameRateHint),
        (.palFrameRateHint, .up, .ps1Resolution),
        (.ps1Resolution, .up, .swapFaceButtons),
        (.swapFaceButtons, .up, .controllerProfile),
        (.controllerProfile, .up, .controllerProfile),
        (.controllerProfile, .down, .swapFaceButtons),
        (.swapFaceButtons, .down, .ps1Resolution),
        (.ps1Resolution, .down, .palFrameRateHint),
        (.palFrameRateHint, .down, .resume),
    ])
    func movesBetweenRowsAndClampsAtTheEnds(from: TVPauseMenuItem, command: EmulatorMenuCommand, expected: TVPauseMenuItem) {
        #expect(TVPauseMenuNavigation.move(from: from, by: command) == expected)
    }

    @Test(arguments: [EmulatorMenuCommand.left, .right, .confirm, .back])
    func leavesFocusToTheCallerForNonMovementCommands(command: EmulatorMenuCommand) {
        #expect(TVPauseMenuNavigation.move(from: .save, by: command) == nil)
    }

    @Test(arguments: [
        (TVPauseMenuItem.cancelConfirmation, EmulatorMenuCommand.down, TVPauseMenuItem.acceptConfirmation),
        (.acceptConfirmation, .down, .acceptConfirmation),
        (.acceptConfirmation, .up, .cancelConfirmation),
        (.cancelConfirmation, .up, .cancelConfirmation),
    ])
    func keepsFocusInsideTheConfirmation(from: TVPauseMenuItem, command: EmulatorMenuCommand, expected: TVPauseMenuItem) {
        #expect(TVPauseMenuNavigation.move(from: from, by: command) == expected)
    }

    /// Every combination of the rows that can be missing: the two controller
    /// rows without a preference, Load without a state, the undos without
    /// data and Restart on a core without reset.
    static let unavailableCombinations: [Set<TVPauseMenuItem>] = {
        let optional: [[TVPauseMenuItem]] = [
            [.controllerProfile, .swapFaceButtons], [.ps1Resolution], [.palFrameRateHint], [.load], [.undoSave], [.undoLoad], [.reset],
        ]
        return (0..<(1 << optional.count)).map { mask in
            Set(optional.indices.filter { mask & (1 << $0) != 0 }.flatMap { optional[$0] })
        }
    }()

    @Test(arguments: unavailableCombinations)
    func walksDownToQuitAndBackUpOverEveryAvailableRow(unavailable: Set<TVPauseMenuItem>) {
        let isAvailable = { (item: TVPauseMenuItem) in !unavailable.contains(item) }
        let expected = TVPauseMenuItem.menu.filter(isAvailable)

        var down: [TVPauseMenuItem] = [.resume]
        while let next = TVPauseMenuNavigation.move(from: down.last!, by: .down, isAvailable: isAvailable),
              next != down.last {
            down.append(next)
        }
        #expect(down == Array(expected.drop { $0 != .resume }))

        var up: [TVPauseMenuItem] = [.quit]
        while let next = TVPauseMenuNavigation.move(from: up.last!, by: .up, isAvailable: isAvailable),
              next != up.last {
            up.append(next)
        }
        #expect(up == expected.reversed())
    }
}
