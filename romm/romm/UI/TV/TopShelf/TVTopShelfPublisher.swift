//
//  TVTopShelfPublisher.swift
//  romm-tv
//
//  Hands the Continue Playing row to the Top Shelf extension: the items go
//  to the App Group, the covers are taken from the image cache the Home row
//  already filled, then the system is told to reload the shelf.
//

import Foundation
import Kingfisher
import TVServices
import UIKit

@MainActor
final class TVTopShelfPublisher: TVContinuePlayingPublishing {
    private let store: TopShelfStore?
    private var publishTask: Task<Void, Never>?

    init(store: TopShelfStore? = TopShelfStore()) {
        self.store = store
    }

    func publish(_ entries: [ContinuePlayingEntry]) {
        guard let store else { return }
        publishTask?.cancel()
        publishTask = Task {
            var addedCover = false
            for entry in entries where store.cover(romId: entry.id) == nil {
                addedCover = await saveCover(of: entry.rom, to: store) || addedCover
                if Task.isCancelled { return }
            }
            let roms = entries.map(\.rom)
            let items = roms.map { TopShelfItem(romId: $0.id, title: $0.title(among: roms)) }
            guard addedCover || items != store.items() else { return }
            store.write(items)
            TVTopShelfContentProvider.topShelfContentDidChange()
        }
    }

    private func saveCover(of rom: DownloadedROM, to store: TopShelfStore) async -> Bool {
        // The server can also report `file://` covers that never load.
        guard let url = rom.urlCover.flatMap(URL.init), url.scheme?.hasPrefix("http") == true,
              let image = try? await KingfisherManager.shared.retrieveImage(with: url).image,
              let data = image.jpegData(compressionQuality: 0.85)
        else { return false }
        return (try? store.writeCover(data, romId: rom.id)) != nil
    }
}
