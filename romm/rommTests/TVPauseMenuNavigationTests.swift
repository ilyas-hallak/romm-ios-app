import Testing
@testable import romm

struct TVPauseMenuNavigationTests {
    @Test(arguments: [
        (TVPauseMenuItem.resume, EmulatorMenuCommand.down, TVPauseMenuItem.save),
        (.save, .down, .load),
        (.load, .down, .quit),
        (.quit, .down, .quit),
        (.quit, .up, .load),
        (.load, .up, .save),
        (.save, .up, .resume),
        (.resume, .up, .resume),
    ])
    func movesBetweenRowsAndClampsAtTheEnds(from: TVPauseMenuItem, command: EmulatorMenuCommand, expected: TVPauseMenuItem) {
        #expect(TVPauseMenuNavigation.move(from: from, by: command) == expected)
    }

    @Test(arguments: [EmulatorMenuCommand.left, .right, .confirm, .back])
    func leavesFocusToTheCallerForNonMovementCommands(command: EmulatorMenuCommand) {
        #expect(TVPauseMenuNavigation.move(from: .save, by: command) == nil)
    }

    @Test(arguments: [
        (TVPauseMenuItem.cancelQuit, EmulatorMenuCommand.down, TVPauseMenuItem.confirmQuit),
        (.confirmQuit, .down, .confirmQuit),
        (.confirmQuit, .up, .cancelQuit),
        (.cancelQuit, .up, .cancelQuit),
    ])
    func keepsFocusInsideTheQuitConfirmation(from: TVPauseMenuItem, command: EmulatorMenuCommand, expected: TVPauseMenuItem) {
        #expect(TVPauseMenuNavigation.move(from: from, by: command) == expected)
    }
}
