#if REMOTE_LOGS
import Foundation

/// One log line. Knows nothing about the app's own log types, so that other
/// apps can take this folder over as it is.
nonisolated struct RemoteLogRecord: Sendable, Equatable {
    let time: Date
    let level: String
    let category: String
    let message: String
    let source: String
}

/// What is the same for every line of one app launch.
nonisolated struct RemoteLogContext: Sendable {
    let app: String
    let version: String
    let build: String
    let platform: String
    let deviceModel: String
    let sessionID: String
    let buildType: String

    static func current(app: String, bundle: Bundle = .main) -> RemoteLogContext {
        RemoteLogContext(
            app: app,
            version: bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            build: bundle.infoDictionary?["CFBundleVersion"] as? String ?? "unknown",
            platform: platformName,
            deviceModel: hardwareModel(),
            sessionID: UUID().uuidString,
            buildType: buildTypeName
        )
    }

    private static var platformName: String {
        #if os(tvOS)
        "tvOS"
        #elseif os(macOS)
        "macOS"
        #else
        "iOS"
        #endif
    }

    private static var buildTypeName: String {
        #if DEBUG
        "debug"
        #else
        "test"
        #endif
    }

    /// The model identifier, for example "AppleTV14,1", never the device name,
    /// which often carries the name of its owner.
    private static func hardwareModel() -> String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

nonisolated enum RemoteLogEncoder {
    /// Keeps a single runaway message from filling the batch, the server takes
    /// 10 MB per request.
    static let maxMessageLength = 8_000

    private struct Line: Encodable {
        let time, level, message, category, source: String
        let seq: Int
        let app, version, build, platform, deviceModel, sessionId, buildType: String
    }

    /// One JSON object per line, numbered from `firstSequence` on.
    static func encode(_ records: [RemoteLogRecord], firstSequence: Int, context: RemoteLogContext) -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let timeFormat = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

        var body = Data()
        for (offset, record) in records.enumerated() {
            let line = Line(
                time: record.time.formatted(timeFormat),
                level: record.level,
                message: String(record.message.prefix(maxMessageLength)),
                category: record.category,
                source: record.source,
                seq: firstSequence + offset,
                app: context.app,
                version: context.version,
                build: context.build,
                platform: context.platform,
                deviceModel: context.deviceModel,
                sessionId: context.sessionID,
                buildType: context.buildType
            )
            guard let json = try? encoder.encode(line) else { continue }
            body.append(json)
            body.append(UInt8(ascii: "\n"))
        }
        return body
    }
}
#endif
