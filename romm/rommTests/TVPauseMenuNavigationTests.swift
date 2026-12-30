import Testing
@testable import romm

struct TVPauseMenuNavigationTests {
    // MARK: - Grid

    @Test(arguments: [
        (TVQuickMenuTile.resume, EmulatorMenuCommand.right, TVQuickMenuTile.saveState),
        (.saveState, .right, .loadState),
        (.loadState, .right, .undo),
        (.undo, .right, .undo),
        (.undo, .left, .loadState),
        (.loadState, .left, .saveState),
        (.saveState, .left, .resume),
        (.resume, .left, .resume),
        (.fastForward, .right, .settings),
        (.settings, .right, .restart),
        (.restart, .right, .quit),
        (.quit, .right, .quit),
        (.quit, .left, .restart),
        (.restart, .left, .settings),
        (.settings, .left, .fastForward),
        (.fastForward, .left, .fastForward),
        (.resume, .down, .fastForward),
        (.saveState, .down, .settings),
        (.loadState, .down, .restart),
        (.undo, .down, .quit),
        (.fastForward, .up, .resume),
        (.settings, .up, .saveState),
        (.restart, .up, .loadState),
        (.quit, .up, .undo),
        (.resume, .up, .resume),
        (.fastForward, .down, .fastForward),
    ])
    func movesAcrossTheGridAndClampsAtTheEdges(from: TVQuickMenuTile, command: EmulatorMenuCommand, expected: TVQuickMenuTile) {
        #expect(TVPauseMenuNavigation.moveGrid(from: from, by: command) == expected)
    }

    @Test(arguments: [EmulatorMenuCommand.confirm, .back])
    func leavesGridFocusToTheCallerForNonMovementCommands(command: EmulatorMenuCommand) {
        #expect(TVPauseMenuNavigation.moveGrid(from: .resume, by: command) == nil)
    }

    /// Undo and Restart can each be disabled; both are tested together and
    /// alone, so a move skips one, the other, both, or neither.
    @Test(arguments: [
        Set<TVQuickMenuTile>(),
        [.undo],
        [.restart],
        [.undo, .restart],
    ])
    func skipsDisabledTilesInTheGrid(unavailable: Set<TVQuickMenuTile>) {
        let isAvailable = { (tile: TVQuickMenuTile) in !unavailable.contains(tile) }

        // Left to right along row 0, landing only on available tiles.
        var rightward: [TVQuickMenuTile] = [.resume]
        while let next = TVPauseMenuNavigation.moveGrid(from: rightward.last!, by: .right, isAvailable: isAvailable),
              next != rightward.last {
            rightward.append(next)
        }
        #expect(rightward == [TVQuickMenuTile.resume, .saveState, .loadState, .undo].filter(isAvailable))

        // Down only ever looks at the same column: with just two rows,
        // there's nothing further to skip to, so a disabled tile directly
        // below blocks the move and focus stays put.
        #expect(TVPauseMenuNavigation.moveGrid(from: .undo, by: .down, isAvailable: isAvailable) == .quit)
        if unavailable.contains(.restart) {
            #expect(TVPauseMenuNavigation.moveGrid(from: .loadState, by: .down, isAvailable: isAvailable) == .loadState)
        } else {
            #expect(TVPauseMenuNavigation.moveGrid(from: .loadState, by: .down, isAvailable: isAvailable) == .restart)
        }
    }

    @Test(arguments: [
        (TVQuickMenuTile.fastForward, EmulatorMenuCommand.down, TVQuickMenuTile.manual),
        (.quit, .down, .manual),
        (.manual, .up, .fastForward),
        (.manual, .left, .manual),
        (.manual, .down, .manual),
    ])
    func reachesTheRowBelowTheGrid(from: TVQuickMenuTile, command: EmulatorMenuCommand, expected: TVQuickMenuTile) {
        let rows = TVQuickMenuTile.rows(extras: [.manual])
        #expect(TVPauseMenuNavigation.moveGrid(from: from, by: command, rows: rows) == expected)
    }

    @Test func twoTilesBelowTheGridShareItsWidth() {
        let rows = TVQuickMenuTile.rows(extras: [.manual, .disc])
        #expect(TVPauseMenuNavigation.moveGrid(from: .settings, by: .down, rows: rows) == .manual)
        #expect(TVPauseMenuNavigation.moveGrid(from: .restart, by: .down, rows: rows) == .disc)
        #expect(TVPauseMenuNavigation.moveGrid(from: .disc, by: .up, rows: rows) == .restart)
        #expect(TVPauseMenuNavigation.moveGrid(from: .manual, by: .right, rows: rows) == .disc)
    }

    @Test func theDiscListEndsAtTheCloseButton() {
        #expect(TVPauseMenuNavigation.moveDiscOverlay(from: .disc(1), by: .down, discs: [1, 3]) == .disc(3))
        #expect(TVPauseMenuNavigation.moveDiscOverlay(from: .disc(3), by: .down, discs: [1, 3]) == .close)
        #expect(TVPauseMenuNavigation.moveDiscOverlay(from: .close, by: .confirm, discs: [1, 3]) == nil)
    }

    // MARK: - Save State / Load State overlay

    @Test(arguments: [
        (TVStateOverlayItem.slot, EmulatorMenuCommand.down, true, TVStateOverlayItem.confirm),
        (.slot, .down, false, .cancel),
        (.confirm, .up, true, .slot),
        (.cancel, .up, true, .slot),
        (.confirm, .right, true, .cancel),
        (.cancel, .left, true, .confirm),
    ])
    func movesInsideTheStateOverlay(
        from: TVStateOverlayItem,
        command: EmulatorMenuCommand,
        confirmAvailable: Bool,
        expected: TVStateOverlayItem
    ) {
        #expect(TVPauseMenuNavigation.moveStateOverlay(from: from, by: command, isConfirmAvailable: confirmAvailable) == expected)
    }

    @Test
    func skipsConfirmInTheStateOverlayWhenTheSlotIsEmpty() {
        #expect(TVPauseMenuNavigation.moveStateOverlay(from: .cancel, by: .left, isConfirmAvailable: false) == nil)
    }

    @Test(arguments: [EmulatorMenuCommand.left, .right, .confirm, .back])
    func leavesTheSlotCarouselToTheCallerForEverythingButDown(command: EmulatorMenuCommand) {
        guard command != .down else { return }
        #expect(TVPauseMenuNavigation.moveStateOverlay(from: .slot, by: command, isConfirmAvailable: true) == nil)
    }

    // MARK: - Settings overlay

    @Test(arguments: [
        (TVSettingsOverlayItem.controllerProfile, EmulatorMenuCommand.down, TVSettingsOverlayItem.swapFaceButtons),
        (.swapFaceButtons, .down, .selectButton),
        (.selectButton, .down, .speedHotkeys),
        (.speedHotkeys, .down, .ps1Resolution),
        (.ps1Resolution, .down, .picture),
        (.picture, .down, .dualShockAnalog),
        (.dualShockAnalog, .down, .controlsHint),
        (.controlsHint, .down, .palFrameRateHint),
        (.palFrameRateHint, .down, .close),
        (.close, .down, .close),
        (.close, .up, .palFrameRateHint),
        (.palFrameRateHint, .up, .controlsHint),
        (.controlsHint, .up, .dualShockAnalog),
        (.dualShockAnalog, .up, .picture),
        (.picture, .up, .ps1Resolution),
        (.ps1Resolution, .up, .speedHotkeys),
        (.speedHotkeys, .up, .selectButton),
        (.selectButton, .up, .swapFaceButtons),
        (.swapFaceButtons, .up, .controllerProfile),
        (.controllerProfile, .up, .controllerProfile),
    ])
    func movesBetweenSettingsRows(from: TVSettingsOverlayItem, command: EmulatorMenuCommand, expected: TVSettingsOverlayItem) {
        #expect(TVPauseMenuNavigation.moveSettingsOverlay(from: from, by: command) == expected)
    }

    /// Every combination of the toggles: the controller pair, speed hotkeys, PS1
    /// resolution, the DualShock analog switch and the PAL hint.
    static let hiddenSettingsCombinations: [Set<TVSettingsOverlayItem>] = {
        let optional: [[TVSettingsOverlayItem]] = [
            [.controllerProfile, .swapFaceButtons], [.selectButton], [.speedHotkeys], [.ps1Resolution], [.picture], [.dualShockAnalog],
            [.controlsHint], [.palFrameRateHint],
        ]
        return (0..<(1 << optional.count)).map { mask in
            Set(optional.indices.filter { mask & (1 << $0) != 0 }.flatMap { optional[$0] })
        }
    }()

    @Test(arguments: hiddenSettingsCombinations)
    func walksDownToCloseAndBackUpOverEveryVisibleSettingsRow(hidden: Set<TVSettingsOverlayItem>) {
        let isAvailable = { (item: TVSettingsOverlayItem) in !hidden.contains(item) }
        // Close is never hidden, so it is always the last visible row.
        let expected = TVSettingsOverlayItem.order.filter(isAvailable)

        var down: [TVSettingsOverlayItem] = [expected.first!]
        while let next = TVPauseMenuNavigation.moveSettingsOverlay(from: down.last!, by: .down, isAvailable: isAvailable),
              next != down.last {
            down.append(next)
        }
        #expect(down == expected)

        var up: [TVSettingsOverlayItem] = [.close]
        while let next = TVPauseMenuNavigation.moveSettingsOverlay(from: up.last!, by: .up, isAvailable: isAvailable),
              next != up.last {
            up.append(next)
        }
        #expect(up == expected.reversed())
    }

    // MARK: - Restart / Quit confirmation

    @Test(arguments: [
        (TVConfirmOverlayItem.cancel, EmulatorMenuCommand.down, TVConfirmOverlayItem.accept),
        (.accept, .down, .accept),
        (.accept, .up, .cancel),
        (.cancel, .up, .cancel),
    ])
    func keepsFocusInsideTheConfirmation(from: TVConfirmOverlayItem, command: EmulatorMenuCommand, expected: TVConfirmOverlayItem) {
        #expect(TVPauseMenuNavigation.moveConfirmOverlay(from: from, by: command) == expected)
    }

    @Test(arguments: [EmulatorMenuCommand.left, .right, .confirm, .back])
    func leavesConfirmationFocusToTheCallerForNonMovementCommands(command: EmulatorMenuCommand) {
        #expect(TVPauseMenuNavigation.moveConfirmOverlay(from: .cancel, by: command) == nil)
    }
}
