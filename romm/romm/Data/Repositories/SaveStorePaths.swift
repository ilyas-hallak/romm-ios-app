import Foundation

enum SaveStorePaths {
    static func defaultRootDirectory() -> URL {
        let docs = try! FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        )
        return docs.appendingPathComponent("Saves", isDirectory: true)
    }

    static func romDir(root: URL, key: ServerDataKey) -> URL {
        root.appendingPathComponent(key.path, isDirectory: true)
    }

    static func statesDir(root: URL, key: ServerDataKey) -> URL {
        romDir(root: root, key: key).appendingPathComponent("states", isDirectory: true)
    }

    static func backupsDir(root: URL, key: ServerDataKey) -> URL {
        romDir(root: root, key: key).appendingPathComponent("backups", isDirectory: true)
    }

    static func batteryURL(root: URL, key: ServerDataKey) -> URL {
        romDir(root: root, key: key).appendingPathComponent("battery.sav")
    }

    static func confirmedBatteryURL(root: URL, key: ServerDataKey) -> URL {
        romDir(root: root, key: key).appendingPathComponent("battery.confirmed")
    }

    static func undecidedBatteryURL(root: URL, key: ServerDataKey) -> URL {
        romDir(root: root, key: key).appendingPathComponent("battery.undecided")
    }

    static func chosenBatteryURL(root: URL, key: ServerDataKey) -> URL {
        romDir(root: root, key: key).appendingPathComponent("battery.chosen")
    }

    static func stateURL(root: URL, key: ServerDataKey, slot: Int) -> URL {
        statesDir(root: root, key: key).appendingPathComponent("\(slot).dltastate")
    }

    static func thumbURL(root: URL, key: ServerDataKey, slot: Int) -> URL {
        statesDir(root: root, key: key).appendingPathComponent("\(slot).png")
    }

    static func stateBaselineURL(root: URL, key: ServerDataKey, slot: Int) -> URL {
        statesDir(root: root, key: key).appendingPathComponent("\(slot).baseline.json")
    }

    static func foreignMarkerURL(root: URL, key: ServerDataKey, slot: Int) -> URL {
        statesDir(root: root, key: key).appendingPathComponent("\(slot).foreign")
    }

    static func undoSaveStateURL(root: URL, key: ServerDataKey, slot: Int) -> URL {
        statesDir(root: root, key: key).appendingPathComponent("\(slot).dltastate.undo")
    }

    static func undoSaveThumbURL(root: URL, key: ServerDataKey, slot: Int) -> URL {
        statesDir(root: root, key: key).appendingPathComponent("\(slot).png.undo")
    }

    static func undoSaveForeignMarkerURL(root: URL, key: ServerDataKey, slot: Int) -> URL {
        statesDir(root: root, key: key).appendingPathComponent("\(slot).foreign.undo")
    }

    static func undoLoadStateURL(root: URL, key: ServerDataKey) -> URL {
        statesDir(root: root, key: key).appendingPathComponent("undo-load.dltastate")
    }

    static func undoLoadThumbURL(root: URL, key: ServerDataKey) -> URL {
        statesDir(root: root, key: key).appendingPathComponent("undo-load.png")
    }

    static let stateFileExtension = "dltastate"
}
