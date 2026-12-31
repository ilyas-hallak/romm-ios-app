import Testing
import Foundation
@testable import romm

/// Redaction runs before anything reaches the log store, so these rules decide
/// what ends up in a log the user attaches to a bug report.
struct LogRedactionTests {

    /// The case that motivated the query-string rule: a metadata scraper URL that
    /// carried the user's own account password, short enough to slip past the
    /// "long token" rule and therefore exported in plain text.
    @Test func masksCredentialsInScraperQueryStrings() {
        let message = "Failed to load image from https://example.org/api2/mediaJeu.php"
            + "?devid=someuser&devpassword=xTJwoOFjOQG&softname=romm"
            + "&ssid=account&sspassword=Diggah123&systemeid=57"

        let redacted = LogStore.redact(message)

        #expect(!redacted.contains("xTJwoOFjOQG"))
        #expect(!redacted.contains("Diggah123"))
    }

    /// Short values are the interesting ones; anything over 20 characters was
    /// already covered by the pre-existing token rule.
    @Test(arguments: [
        "https://h/x?password=abc",
        "https://h/x?pass=abc",
        "https://h/x?api_key=abc",
        "https://h/x?apikey=abc",
        "https://h/x?token=abc",
        "https://h/x?secret=abc",
        "https://h/x?auth=abc",
        "https://h/x?sig=abc"
    ])
    func masksShortSensitiveQueryValues(url: String) {
        #expect(!LogStore.redact(url).contains("abc"))
    }

    /// Redacting must not swallow the parameters that make a log useful.
    @Test func keepsHarmlessQueryParameters() {
        let redacted = LogStore.redact("GET https://example.org/api/roms?limit=15&offset=0&order_dir=desc")

        #expect(redacted.contains("limit=15"))
        #expect(redacted.contains("offset=0"))
        #expect(redacted.contains("order_dir=desc"))
    }

    @Test func keepsMaskingBearerTokensAndHosts() {
        let redacted = LogStore.redact("Authorization: Bearer abc123 to https://secret.internal/api/roms")

        #expect(!redacted.contains("abc123"))
        #expect(!redacted.contains("secret.internal"))
        #expect(redacted.contains("/api/roms"))
    }

    /// "hidden" stands for the value that must never leave the device.
    @Test(arguments: [
        "Authorization: Basic hidden==",
        "Authorization: hidden",
        "Cookie: hidden",
        "password: hidden",
        "password=hidden",
        #"{"username":"hidden","password":"hidden"}"#,
        #"{"access_token": "hidden", "token_type": "bearer"}"#,
        "Username: hidden",
        "Input Username: 'hidden'",
        "Username found in setup repository: hidden",
        "user=hidden",
        "/home/hidden/roms",
        "Mail hidden@example.org",
        "https://hidden:hidden@example.org/api",
        "romm://hidden?code=hidden",
        "Error at wss://hidden/ws/socket.io",
        "Server: hidden.example.org:8080",
        "Input URL: 'hidden.example.org'",
        "could not reach hidden.fritz.box:8080",
        "could not reach hidden.home"
    ])
    func masksCredentialsUsersAndServers(message: String) {
        #expect(!LogStore.redact(message).contains("hidden"))
    }

    @Test(arguments: ["192.168.178.42", "10.0.0.1:8080", "fe80::1ff:fe23:4567:890a", "2001:db8:0:1:1:1:1:1"])
    func masksAddresses(address: String) {
        #expect(LogStore.redact("connect to \(address) failed") == "connect to <redacted-host> failed")
    }

    @Test(arguments: [
        "Configuration check - Username: true, Password: false, Server: true, Configured: true",
        "Has username: true",
        "Server version check passed: 5.5.2",
        "pacing: 59.94 runs/s, 60.00 expected, 59.94 video/s, 0 throttled, audio buffered 48 ms, underruns 0",
        "Loaded 12 ROMs at 12:34:56.789",
        "URLError -1004 while loading /api/roms/42",
        "Basic auth is used"
    ])
    func keepsWhatMakesALogUseful(message: String) {
        #expect(LogStore.redact(message) == message)
    }
}
