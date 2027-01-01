import Foundation
import Testing
@testable import romm

struct LibretroCoreLogTests {

    private func line(_ text: String, _ level: CoreLogLine.Level = .info) throws -> CoreLogLine {
        try #require(CoreLogLine(level: level, text: text))
    }

    // MARK: - Text

    @Test(arguments: [
        ("Loaded /var/mobile/Containers/Data/game.cue.", "Loaded <file>.cue."),
        ("Loaded '/Users/someone/My Games/Some Game (Europe).cue'", "Loaded '<file>.cue'"),
        ("/Users/someone/Bob's Games/Bob's Game.cue: I/O error", "<file>.cue: I/O error"),
        ("Loaded /var/x/Saga Vol.2 Final Chapter.cue", "Loaded <file>.cue"),
        ("Loaded /var/x/Rock 'n' Roll Racing.sfc", "Loaded <file>.sfc"),
        ("Loaded '/var/x/Rock 'n' Roll.7z', 3.5 MB", "Loaded '<file>.7z', 3.5 MB"),
        ("open file:///var/mobile/x.sbi", "open file:<file>.sbi"),
        ("path=/Users/someone/x.bin", "path=<file>.bin"),
        ("two /Users/someone/a.cue /Users/someone/b.bin", "two <file>.bin"),
        ("missing /Users/someone/system", "missing system"),
        ("Error loading pcsx_rearmed_libretro_tvos", "Error loading pcsx_rearmed_libretro_tvos"),
        ("read/write error, 3 / 4 done", "read/write error, 3 / 4 done"),
        ("game crash @80012345, ra=80054321", "game crash @80012345, ra=80054321"),
    ])
    func removesFoldersAndFileNames(raw: String, expected: String) throws {
        #expect(CoreLogLine.shorteningPaths(in: raw) == expected)
    }

    @Test func ignoresEmptyLines() {
        #expect(CoreLogLine(level: .info, text: " \n") == nil)
    }

    @Test(arguments: [
        "LibCrypt game detected with missing SBI/subchannel",
        "LibCrypt detected, possible key=1234",
        "game crash @80012345, ra=80054321",
    ])
    func raisesMessagesThatExplainAFreeze(text: String) throws {
        #expect(CoreLogLine.level(reported: 1, message: text) == .error)
        #expect(CoreLogLine.level(reported: 1, message: "Loaded memory card") == .info)
    }

    @Test func fileErrorsDoNotNameTheGame() {
        let url = URL(fileURLWithPath: "/missing/Some Game (Europe).srm")
        let error = #expect(throws: (any Error).self) { try Data().write(to: url) }
        #expect(error?.emulatorLogText.contains("Some Game") == false)
        #expect(error?.emulatorLogText.contains(NSCocoaErrorDomain) == true)
    }

    // MARK: - Limit

    @Test func countsRepeatedLinesInsteadOfLoggingThem() throws {
        var limiter = CoreLogLimiter()
        let warning = try line("bad sector", .warning)

        #expect(limiter.accept(warning, at: 0) == [warning])
        #expect(limiter.accept(warning, at: 1).isEmpty)
        #expect(limiter.accept(warning, at: 2).isEmpty)

        let next = try line("next")
        #expect(limiter.accept(next, at: 3) == [try line("repeated 2 times: bad sector", .warning), next])
    }

    @Test func reportsALineThatNeverStopsOncePerWindow() throws {
        var limiter = CoreLogLimiter()
        let crash = try line("game crash")
        let logged = (0..<1800).reduce(into: [CoreLogLine]()) { result, frame in
            result += limiter.accept(crash, at: Double(frame) / 60)
        }

        #expect(logged == [crash, try line("repeated 599 times: game crash"), try line("repeated 600 times: game crash")])
    }

    @Test func keepsRoomForErrorsWhenInfoLinesFlood() throws {
        var limiter = CoreLogLimiter()
        var logged = 0
        for number in 0..<100 {
            logged += limiter.accept(try line("info \(number)"), at: 0).count
        }
        #expect(logged == CoreLogLimiter.maxLines(for: .info))

        let error = try line("read failed", .error)
        #expect(limiter.accept(error, at: 1) == [error])
        #expect(limiter.summary() == [try line("80 more lines left out")])
    }

    @Test func keepsRoomForErrorsWhenWarningsFlood() throws {
        var limiter = CoreLogLimiter()
        for number in 0..<100 {
            _ = limiter.accept(try line("warning \(number)", .warning), at: 0)
        }
        let error = try line("read failed", .error)
        #expect(limiter.accept(error, at: 1) == [error])
        #expect(limiter.summary() == [try line("70 more lines left out", .warning)])
    }

    @Test func staysWithinTheLimitForOneGame() throws {
        var limiter = CoreLogLimiter()
        var logged = 0
        for number in 0..<10_000 {
            logged += limiter.accept(try line("info \(number)"), at: Double(number)).count
        }
        #expect(logged <= CoreLogLimiter.maxLinesPerGame(for: .info) + 1)

        // Late in a long game, the reason for a freeze still has to get through.
        let error = try line("read failed", .error)
        let crash = try line("game crash @80012345, ra=80054321", .error)
        #expect(limiter.accept(error, at: 10_001) == [error])
        #expect(limiter.accept(crash, at: 10_002) == [crash])
    }

    @Test func errorsAreLimitedPerGameToo() throws {
        var limiter = CoreLogLimiter()
        var logged = 0
        for number in 0..<10_000 {
            logged += limiter.accept(try line("error \(number)", .error), at: Double(number)).count
        }
        #expect(logged <= CoreLogLimiter.maxLinesPerGame(for: .error) + 1)
    }

    @Test func startsOverInTheNextWindow() throws {
        var limiter = CoreLogLimiter()
        for number in 0..<CoreLogLimiter.maxLines(for: .info) {
            _ = limiter.accept(try line("info \(number)"), at: 0)
        }
        #expect(limiter.accept(try line("late"), at: 1).isEmpty)

        let next = try line("next")
        #expect(limiter.accept(next, at: CoreLogLimiter.window) == [try line("1 more lines left out"), next])
    }

    @Test func summaryIsReportedOnlyOnce() throws {
        var limiter = CoreLogLimiter()
        let info = try line("same")
        _ = limiter.accept(info, at: 0)
        _ = limiter.accept(info, at: 0)

        #expect(limiter.summary().count == 1)
        #expect(limiter.summary().isEmpty)
    }
}
