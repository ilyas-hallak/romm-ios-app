//
//  PrivateNetworkURLSessionDelegate.swift
//  romm
//
//  Created by Ilyas Hallak on 13.12.25.
//

import Foundation
import os

/// URLSessionDelegate that accepts self-signed certificates where
/// `ServerTrustPolicy` allows it, so on private addresses only.
/// Public servers still require valid HTTPS certificates.
class PrivateNetworkURLSessionDelegate: NSObject, URLSessionDelegate {

    private let logger = Logger.network
    private let trustPolicy: PServerTrustPolicy = ServerTrustPolicy()

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let host = challenge.protectionSpace.host

        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust else {
            logger.debug("🔐 Non-ServerTrust challenge for \(host) - using default handling")
            completionHandler(.performDefaultHandling, nil)
            return
        }

        guard trustPolicy.acceptsSelfSignedCertificate(host: host) else {
            logger.info("🔒 Public server \(host) - using default HTTPS validation")
            completionHandler(.performDefaultHandling, nil)
            return
        }

        logger.info("🔓 Private address \(host) - accepting ServerTrust")
        completionHandler(.useCredential, challenge.protectionSpace.serverTrust.map(URLCredential.init(trust:)))
    }
}
