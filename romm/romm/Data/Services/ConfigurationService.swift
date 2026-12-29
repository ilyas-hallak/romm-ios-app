//
//  ConfigurationService.swift
//  romm
//
//  Created by Ilyas Hallak on 07.08.25.
//

import Foundation

protocol ConfigurationService {
    func saveConfiguration(serverURL: String, username: String, password: String) async throws
    func getConfiguration() -> AppConfiguration?
    func isConfigured() -> Bool
    func clearConfiguration() throws
    func refreshToken() async throws -> Bool
}

struct AppConfiguration {
    let serverURL: String
    let username: String
    let password: String?
    let token: String?
    let refreshToken: String?
}

enum ConfigurationError: LocalizedError {
    case invalidCredentials
    case networkError
    case encodingError
    case invalidURL
    
    var errorDescription: String? {
        switch self {
        case .invalidCredentials:
            return "Invalid credentials - check username and password"
        case .networkError:
            return "Network connection error - check server URL and internet connection"
        case .encodingError:
            return "Data encoding error"
        case .invalidURL:
            return "Invalid server URL - make sure it starts with http:// or https://"
        }
    }
}

class DefaultConfigurationService: ConfigurationService {
    static let shared = DefaultConfigurationService()
    
    private let store: SetupConfigurationStore
    private let logger = Logger.data
    // Not .shared, see URLSessionConfiguration.authenticated.
    private let session = URLSession(configuration: .authenticated)

    init(store: SetupConfigurationStore = SetupConfigurationStore()) {
        self.store = store
    }
    
    func saveConfiguration(serverURL: String, username: String, password: String) async throws {
        logger.info("Save configuration called - this is now handled by SetupRepository")
        logger.debug("Input URL: '\(serverURL)'")
        logger.debug("Input Username: '\(username)'")
        
        // This method is deprecated - configuration is now saved via SetupRepository.saveAndValidateConfiguration
        // Just validate the connection for backward compatibility
        let cleanURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        try await testBasicAuthConnection(serverURL: cleanURL, username: username, password: password)
        
        logger.warning("Configuration validation successful, but data should be saved via SetupRepository")
    }
    
    func getConfiguration() -> AppConfiguration? {
        guard let config = store.load() else {
            logger.debug("No configuration found")
            return nil
        }

        logger.info("Configuration loaded - Server: \(config.serverURL), Username: \(config.username)")
        return AppConfiguration(
            serverURL: config.serverURL,
            username: config.username,
            password: config.password,
            token: config.token,
            refreshToken: config.refreshToken
        )
    }
    
    func isConfigured() -> Bool {
        return getConfiguration() != nil
    }
    
    func clearConfiguration() throws {
        logger.info("Clearing configuration...")
        store.clear()
        logger.info("Configuration cleared")
    }
    
    func refreshToken() async throws -> Bool {
        logger.info("Starting token refresh...")
        
        guard let config = getConfiguration(),
              let refreshToken = config.refreshToken else {
            logger.warning("No refresh token available")
            return false
        }
        
        guard let url = URL(string: "\(config.serverURL)/api/token") else {
            logger.error("Invalid server URL for token refresh")
            return false
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30.0
        
        // Use refresh token to get new access token
        let formParameters = [
            "grant_type=refresh_token",
            "refresh_token=\(refreshToken.addingURLFormValueEncoding())"
        ]
        let formData = formParameters.joined(separator: "&")
        request.httpBody = formData.data(using: .utf8)
        
        logger.debug("Sending refresh token request...")
        
        do {
            let (data, response) = try await session.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse else {
                logger.error("Invalid response type during refresh")
                return false
            }
            
            logger.debug("Refresh response status: \(httpResponse.statusCode)")
            
            if httpResponse.statusCode == 200 {
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let newAccessToken = json["access_token"] as? String else {
                    logger.error("Failed to parse refresh response")
                    return false
                }
                
                let newRefreshToken = json["refresh_token"] as? String
                
                if let stored = store.load() {
                    try store.save(SetupConfiguration(
                        serverURL: stored.serverURL,
                        username: stored.username,
                        password: stored.password,
                        token: newAccessToken,
                        refreshToken: newRefreshToken ?? stored.refreshToken,
                        setupDate: Date(),
                        version: stored.version,
                        allowIncompatibleVersionLogin: stored.allowIncompatibleVersionLogin,
                        alternativeServerURL: stored.alternativeServerURL
                    ))
                }
                
                logger.info("Token refreshed successfully")
                logger.debug("New access token length: \(newAccessToken.count)")
                return true
                
            } else {
                logger.error("Token refresh failed with status: \(httpResponse.statusCode)")
                logger.debug("Response: \(String(data: data, encoding: .utf8) ?? "nil")")
                return false
            }
            
        } catch {
            logger.error("Token refresh error: \(error)")
            return false
        }
    }
    
    // MARK: - Private Methods
    
    private func testBasicAuthConnection(serverURL: String, username: String, password: String) async throws {
        logger.info("Testing Basic Auth connection...")
        logger.debug("Server URL: \(serverURL)")
        logger.debug("Username: \(username)")

        guard let url = URL(string: "\(serverURL)/api/users/me") else {
            logger.error("Invalid URL: \(serverURL)/api/users/me")
            throw ConfigurationError.invalidURL
        }

        logger.debug("Full URL: \(url.absoluteString)")

        // Create Basic Auth header
        let loginString = "\(username):\(password)"
        guard let loginData = loginString.data(using: .utf8) else {
            logger.error("Failed to encode credentials")
            throw ConfigurationError.encodingError
        }
        let base64LoginString = loginData.base64EncodedString()
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Basic \(base64LoginString)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30.0
        
        do {
            logger.debug("Sending Basic Auth test request...")
            let (data, response) = try await session.data(for: request)
            
            logger.debug("Response received")
            logger.debug("Response data size: \(data.count) bytes")
            
            guard let httpResponse = response as? HTTPURLResponse else {
                logger.error("Not an HTTP response")
                throw ConfigurationError.networkError
            }
            
            logger.debug("HTTP Status Code: \(httpResponse.statusCode)")
            
            guard httpResponse.statusCode == 200 else {
                logger.error("Basic Auth test failed with status: \(httpResponse.statusCode)")
                if httpResponse.statusCode == 401 {
                    throw ConfigurationError.invalidCredentials
                } else {
                    throw ConfigurationError.networkError
                }
            }
            
            logger.info("Basic Auth connection test successful")
            
        } catch let error as URLError {
            logger.error("URLError: \(error.localizedDescription)")
            logger.debug("Error code: \(error.code.rawValue)")
            if let failingURL = error.failingURL {
                logger.debug("Failing URL: \(failingURL)")
            }
            throw ConfigurationError.networkError
        } catch let error as ConfigurationError {
            throw error
        } catch {
            logger.error("Unexpected error: \(error)")
            logger.debug("Error type: \(type(of: error))")
            throw ConfigurationError.networkError
        }
    }
}
