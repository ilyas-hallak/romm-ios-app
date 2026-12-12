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
        (.resume, .up, .controllerProfile),
        (.controllerProfile, .up, .controllerProfile),
        (.controllerProfile, .down, .resume),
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
}
