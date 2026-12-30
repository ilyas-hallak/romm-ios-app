//
//  RomVariant.swift
//  romm
//
//  One of several files of the same game: a disc, a region, a revision. The
//  server lists each as a ROM of its own, so every variant has its own id for
//  download, saves and states.
//

import Foundation

struct RomVariant: Identifiable, Equatable {
    let rom: Rom
    /// What tells this variant apart from the others in the same list.
    let label: String

    var id: Int { rom.id }
    var isOnServer: Bool { rom.isPlayable }

    /// Text files that only point at the real disc images.
    private static let sheetExtensions: Set<String> = ["m3u", "cue", "gdi", "toc", "ccd"]

    /// The variants worth offering, in file name order. The server also groups
    /// saves, states and disc sheets with their game, those are left out.
    /// - Parameter playableExtensions: What the platform's core can load, `nil`
    ///   when there is no core to ask.
    static func list(from roms: [Rom], playableExtensions: Set<String>?) -> [RomVariant] {
        let loadable = roms.filter { rom in
            guard let playableExtensions, let fileExtension = rom.fileName?.romFileExtension else { return true }
            return playableExtensions.contains(fileExtension)
        }
        let games = loadable.filter { !sheetExtensions.contains($0.fileName?.romFileExtension ?? "") }
        let offered = (games.isEmpty ? loadable : games)
            .sorted { $0.variantFileName.localizedStandardCompare($1.variantFileName) == .orderedAscending }
        let labels = RomVariantLabel.labels(forFileNames: offered.map(\.variantFileName))
        return zip(offered, labels).map { RomVariant(rom: $0, label: $1) }
    }
}

/// Finds the shortest texts that still tell a group of ROM files apart.
enum RomVariantLabel {
    static func labels(forFileNames fileNames: [String]) -> [String] {
        let stems = fileNames.map(\.romFileStem)
        return distinctTags(ofStems: stems) ?? (areDistinct(stems) ? stems : fileNames)
    }

    /// "Game · Disc 1", or just the name when the label adds nothing to it.
    static func title(name: String, label: String) -> String {
        label.caseInsensitiveCompare(name) == .orderedSame ? name : "\(name) · \(label)"
    }

    /// "Game (Europe) (Disc 1)" becomes "Europe, Disc 1", but only when every
    /// file belongs to the same title and the tags differ.
    private static func distinctTags(ofStems stems: [String]) -> [String]? {
        let parts = stems.map(split)
        guard Set(parts.map { $0.title.lowercased() }).count == 1 else { return nil }
        let labels = parts.map { $0.tags.isEmpty ? $0.title : $0.tags.joined(separator: ", ") }
        return areDistinct(labels) ? labels : nil
    }

    private static func split(_ stem: String) -> (title: String, tags: [String]) {
        guard let tagStart = stem.firstIndex(where: { "([".contains($0) }) else { return (stem, []) }
        let title = stem[..<tagStart].trimmingCharacters(in: .whitespaces)
        let tags = stem[tagStart...]
            .components(separatedBy: CharacterSet(charactersIn: "()[]"))
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -_")) }
            .filter { !$0.isEmpty }
        return (title, tags)
    }

    private static func areDistinct(_ labels: [String]) -> Bool {
        Set(labels.map { $0.lowercased() }).count == labels.count
    }
}

extension DownloadedROM {
    /// The name, with the variant added when another ROM in `roms` has the same one.
    func title(among roms: [DownloadedROM]) -> String {
        let sameName = roms.filter { $0.name == name && $0.platformSlug == platformSlug }
        guard sameName.count > 1, let index = sameName.firstIndex(where: { $0.id == id }) else { return name }
        let labels = RomVariantLabel.labels(forFileNames: sameName.map { $0.files.first?.fileName ?? $0.name })
        return RomVariantLabel.title(name: name, label: labels[index])
    }
}

private extension Rom {
    var variantFileName: String {
        guard let fileName, !fileName.isEmpty else { return name }
        return fileName
    }
}

private extension String {
    /// `nil` for folders. Their names can contain a dot too, as in "Game (v1.0)".
    var romFileExtension: String? {
        let pathExtension = (self as NSString).pathExtension
        guard !pathExtension.isEmpty, pathExtension.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return pathExtension.lowercased()
    }

    var romFileStem: String {
        romFileExtension == nil ? self : (self as NSString).deletingPathExtension
    }
}
