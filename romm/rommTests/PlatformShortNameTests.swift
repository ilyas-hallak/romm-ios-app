import Testing
@testable import romm

struct PlatformShortNameTests {

    @Test(arguments: [
        ("snes", "SNES"),
        ("gba", "GBA"),
        ("psx", "PS1"),
        ("nes", "NES"),
        ("n64", "N64"),
        ("gb", "GB"),
        ("gbc", "GBC"),
        ("genesis", "MD"),
        ("tg16", "PCE"),
        ("psp", "PSP"),
        ("ngp", "NGP"),
        ("ws", "WS"),
        ("atari2600", "2600"),
        ("atari7800", "7800"),
        ("lynx", "Lynx")
    ])
    func knownSlugResolvesToItsShortName(slug: String, expected: String) {
        #expect(PlatformShortName.shortName(forSlug: slug, fallback: "fallback") == expected)
    }

    @Test func caseAndWhitespaceAreNormalized() {
        #expect(PlatformShortName.shortName(forSlug: "  SNES ", fallback: "fallback") == "SNES")
    }

    @Test func unknownSlugFallsBackToTheGivenName() {
        #expect(PlatformShortName.shortName(forSlug: "totally-unknown-platform", fallback: "My Platform") == "My Platform")
    }

    @Test func aliasSlugsShareTheSameShortName() {
        #expect(PlatformShortName.shortName(forSlug: "playstation", fallback: "fallback") == "PS1")
        #expect(PlatformShortName.shortName(forSlug: "megadrive", fallback: "fallback") == "MD")
        #expect(PlatformShortName.shortName(forSlug: "turbografx-16", fallback: "fallback") == "PCE")
    }
}
