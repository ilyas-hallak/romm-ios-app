import Foundation
import Testing

struct AppTransportSecurityTests {

    /// iOS ignores `NSAllowsArbitraryLoads` as soon as one of the narrower keys
    /// is present. Plain http then only works for `.local` names and private
    /// addresses, not for home servers behind another domain or a VPN.
    @Test func plainHttpIsAllowedForEveryServerAddress() throws {
        let settings = try #require(
            Bundle.main.object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Any]
        )

        #expect(settings["NSAllowsArbitraryLoads"] as? Bool == true)
        for key in ["NSAllowsLocalNetworking", "NSAllowsArbitraryLoadsInWebContent", "NSAllowsArbitraryLoadsForMedia"] {
            #expect(settings[key] == nil, "\(key) switches NSAllowsArbitraryLoads off")
        }
    }
}
