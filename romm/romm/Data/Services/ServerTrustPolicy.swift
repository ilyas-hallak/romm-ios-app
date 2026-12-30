import Foundation

/// Home servers rarely have a certificate the system trusts. That is fine on
/// addresses the internet cannot reach, everywhere else the normal rules apply.
nonisolated struct ServerTrustPolicy: PServerTrustPolicy {
    func acceptsSelfSignedCertificate(host: String) -> Bool { Self.isPrivate(host) }

    func allowsUnencryptedConnection(host: String) -> Bool { Self.isPrivate(host) }

    /// A host name is never private, only the address it leads to could be.
    static func isPrivate(_ host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host == "localhost" || host == "::1" { return true }
        if host.contains(":") { return isPrivateIPv6(host) }
        return ipv4Octets(host).map(isPrivateIPv4) ?? false
    }

    /// Link-local (fe80::/10) and unique local (fc00::/7).
    private static func isPrivateIPv6(_ host: String) -> Bool {
        guard let first = host.split(separator: ":", omittingEmptySubsequences: false).first,
              let group = UInt16(first, radix: 16) else { return false }
        return group & 0xFFC0 == 0xFE80 || group & 0xFE00 == 0xFC00
    }

    /// Nil unless every part is a plain number, so `10.0.0.1.example.com` is no
    /// address. Neither is `010.0.0.1`, which some resolvers read as octal.
    private static func ipv4Octets(_ host: String) -> [UInt8]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let octets = parts.compactMap { part in UInt8(part).flatMap { String($0) == part ? $0 : nil } }
        return parts.count == 4 && octets.count == 4 ? octets : nil
    }

    private static func isPrivateIPv4(_ octets: [UInt8]) -> Bool {
        switch (octets[0], octets[1]) {
        case (10, _), (127, _), (192, 168), (172, 16...31): true
        // Shared address space, Tailscale hands these out.
        case (100, 64...127): true
        default: false
        }
    }
}
