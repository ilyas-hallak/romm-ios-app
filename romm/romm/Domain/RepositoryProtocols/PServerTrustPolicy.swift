import Foundation

/// Where the app may talk to a server without a certificate the system trusts.
nonisolated protocol PServerTrustPolicy: Sendable {
    func acceptsSelfSignedCertificate(host: String) -> Bool
    func allowsUnencryptedConnection(host: String) -> Bool
}
