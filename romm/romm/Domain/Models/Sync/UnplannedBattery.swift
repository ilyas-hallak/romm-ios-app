import Foundation

/// What may happen to a battery save when RomM made no plan for it: before
/// 4.9.0 it cannot, and a newer one can fail to. The counterpart of
/// `BatteryConflict`, decided from the two saves themselves.
enum UnplannedBattery: Equatable {
    case identical
    /// Uploading the save here loses nothing on the server.
    case keepLocal
    /// Taking the server's save loses nothing here.
    case takeServer
    case ask

    /// `confirmedHash` is the save both sides had last.
    init(local: Data?, server: Data, confirmedHash: String?, serverIsNewer: Bool) {
        guard !BatterySaveBlank.isBlank(server) else {
            self = .keepLocal
            return
        }
        guard let local, !BatterySaveBlank.isBlank(local) else {
            self = .takeServer
            return
        }
        if local == server {
            self = .identical
        } else if confirmedHash == SaveContentHash.of(server) {
            self = .keepLocal
        } else if confirmedHash == SaveContentHash.of(local), serverIsNewer {
            self = .takeServer
        } else {
            self = .ask
        }
    }
}

extension Array where Element == SaveSchema {
    /// The newest save whose file the server still has.
    var newestAvailable: SaveSchema? {
        filter { !$0.missingFromFs }.max { $0.updatedAt < $1.updatedAt }
    }
}
