//
//  TVServerCapabilityMessage.swift
//  romm
//
//  Turns a heartbeat capability check into the message shown on the tvOS
//  sign-in screen, so pairing and the username/password fallback report the
//  same server problems (unreachable, Cloudflare, too old, login disabled)
//  the same way instead of surfacing whatever error the auth request itself
//  happened to raise.
//

import Foundation

enum TVServerCapabilityMessage {
    /// `nil` when `method` can go ahead against this server.
    static func blockingMessage(for capabilities: HeartbeatRepository.AuthCapabilities, method: AuthMethod) -> String? {
        if capabilities.unreachable {
            return "Server is unreachable. Check the address and try again."
        }
        if capabilities.cloudflareBlocked {
            return "Server is protected by Cloudflare and can't be reached directly."
        }
        switch method {
        case .deviceFlow:
            guard !capabilities.deviceFlow else { return nil }
            return "This server doesn't support pairing (RomM 5.0 or newer is needed). "
                + "Use \"Other sign-in options\" below to sign in with a username and password."
        case .classic:
            guard !capabilities.classic else { return nil }
            return "Username and password sign-in is disabled on this server."
        case .clientToken:
            return nil
        }
    }
}
