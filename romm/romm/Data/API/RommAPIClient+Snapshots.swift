//
//  RommAPIClient+Snapshots.swift
//  romm
//
//  Snapshot-sync API (RomM 5.5+): channels and snapshot pushes. See #226.
//

import Foundation

// MARK: - Snapshots API
extension RommAPIClient {

    func getSaveChannels(romFileIds: [Int], deviceId: String?) async throws -> [ChannelSchema] {
        var params: [(String, String?)] = romFileIds.map { ("rom_file_id", String($0)) }
        params.append(("device_id", deviceId))
        let path = withQuery("api/channels", params)
        return try await get(path, responseType: [ChannelSchema].self)
    }

    func pushSnapshot(
        manifest: SnapshotManifest,
        parts: [SnapshotStatePart],
        deviceId: String?
    ) async throws -> SnapshotPushResult {
        let path = withQuery("api/snapshots", [("device_id", deviceId)])
        let boundary = "RommSnapshotsBoundary\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"

        let manifestData = try JSONEncoder().encode(manifest)
        guard let manifestString = String(data: manifestData, encoding: .utf8) else {
            throw APIClientError.decodingError(URLError(.cannotDecodeContentData))
        }

        var formData = Data()
        formData.appendFormField(boundary: boundary, name: "manifest", value: manifestString)
        for part in parts {
            formData.appendFileField(
                boundary: boundary,
                name: "state:\(part.core):\(part.slot)",
                fileName: "\(part.slot).state",
                mimeType: "application/octet-stream",
                data: part.data
            )
            if let screenshot = part.screenshot {
                formData.appendFileField(
                    boundary: boundary,
                    name: "state:\(part.core):\(part.slot):screenshot",
                    fileName: "\(part.slot).png",
                    mimeType: "image/png",
                    data: screenshot
                )
            }
        }
        formData.append("--\(boundary)--\r\n".data(using: .utf8)!)

        do {
            let data = try await multipartRequest(
                path: path,
                method: .post,
                boundary: boundary,
                formData: formData,
                additionalHeaders: nil
            )
            do {
                return .stored(try JSONDecoder().decode(SnapshotSchema.self, from: data))
            } catch {
                throw APIClientError.decodingError(error)
            }
        } catch APIClientError.conflict(let body) {
            guard let result = Self.pushResult(forConflictBody: body) else {
                // Not a branch conflict (e.g. `{"hardcore_downgrade": true}`),
                // so the caller needs to see the original error.
                throw APIClientError.conflict(body)
            }
            return result
        }
    }

    /// Maps a 409 response body to the branch it describes, or nil when the
    /// body isn't a branch conflict at all (e.g. a hardcore-downgrade refusal).
    static func pushResult(forConflictBody body: String) -> SnapshotPushResult? {
        guard let data = body.data(using: .utf8),
              let conflict = try? JSONDecoder().decode(SnapshotConflictSchema.self, from: data) else {
            return nil
        }
        return .branched(current: conflict.current, branch: conflict.branch)
    }
}
