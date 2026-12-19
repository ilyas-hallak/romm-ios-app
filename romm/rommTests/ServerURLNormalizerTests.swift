import Testing
@testable import romm

struct ServerURLNormalizerTests {
    @Test func leavesAnAddressWithASchemeUnchanged() {
        #expect(ServerURLNormalizer.normalize("https://romm.example.com") == "https://romm.example.com")
        #expect(ServerURLNormalizer.normalize("http://192.168.1.50:8080") == "http://192.168.1.50:8080")
    }

    @Test func addsHTTPSToABareHost() {
        #expect(ServerURLNormalizer.normalize("romm.example.com") == "https://romm.example.com")
        #expect(ServerURLNormalizer.normalize("192.168.1.50:8080") == "https://192.168.1.50:8080")
    }

    @Test func trimsWhitespaceBeforeChecking() {
        #expect(ServerURLNormalizer.normalize("  romm.example.com  ") == "https://romm.example.com")
    }

    @Test func leavesAnEmptyAddressEmpty() {
        #expect(ServerURLNormalizer.normalize("   ") == "")
    }
}
