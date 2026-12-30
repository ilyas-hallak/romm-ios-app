import Foundation
import Testing
@testable import romm

struct ServerTrustPolicyTests {
    private let policy = ServerTrustPolicy()

    @Test(arguments: [
        "localhost", "127.0.0.1", "10.0.0.1", "10.255.255.255", "172.16.0.1", "172.31.255.255",
        "192.168.0.1", "100.64.0.1", "100.127.255.255", "::1", "[::1]", "fe80::1", "FE80::1", "febf::1", "fc00::1", "fd12:3456::1",
    ])
    func trustsPrivateAddresses(host: String) {
        #expect(policy.acceptsSelfSignedCertificate(host: host))
        #expect(policy.allowsUnencryptedConnection(host: host))
    }

    @Test(arguments: [
        "romm.example", "8.8.8.8", "11.0.0.1", "172.15.0.1", "172.32.0.1", "192.169.0.1",
        "100.63.255.255", "100.128.0.1", "2001:db8::1", "fec0::1", "fe80.example", "",
    ])
    func checksPublicAddresses(host: String) {
        #expect(!policy.acceptsSelfSignedCertificate(host: host))
        #expect(!policy.allowsUnencryptedConnection(host: host))
    }

    /// Anyone can register such a name and point it anywhere.
    @Test(arguments: ["10.0.0.1.example.com", "192.168.0.1.example", "10.0.0", "10..0.0.1", "10.0.0.256", "010.0.0.1", "+10.0.0.1"])
    func isNotFooledByNamesThatLookLikeAddresses(host: String) {
        #expect(!policy.acceptsSelfSignedCertificate(host: host))
    }

    @MainActor
    @Test(arguments: [
        ("10.0.0.1", NSURLAuthenticationMethodServerTrust, URLSession.AuthChallengeDisposition.useCredential),
        ("romm.example", NSURLAuthenticationMethodServerTrust, .performDefaultHandling),
        ("10.0.0.1", NSURLAuthenticationMethodHTTPBasic, .performDefaultHandling),
    ])
    func theSessionDelegateFollowsThePolicy(
        host: String, method: String, expected: URLSession.AuthChallengeDisposition
    ) {
        let space = URLProtectionSpace(host: host, port: 443, protocol: "https", realm: nil, authenticationMethod: method)
        let challenge = URLAuthenticationChallenge(
            protectionSpace: space, proposedCredential: nil, previousFailureCount: 0,
            failureResponse: nil, error: nil, sender: ChallengeSender()
        )
        var disposition: URLSession.AuthChallengeDisposition?
        PrivateNetworkURLSessionDelegate().urlSession(.shared, didReceive: challenge) { answer, _ in disposition = answer }
        #expect(disposition == expected)
    }
}

private final class ChallengeSender: NSObject, URLAuthenticationChallengeSender {
    func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
    func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
    func cancel(_ challenge: URLAuthenticationChallenge) {}
}
