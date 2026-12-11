//
//  ContentProvider.swift
//  romm-tv-topshelf
//
//  Shows the app's Continue Playing row in the Top Shelf. Selecting or
//  playing an item opens the app and starts that game.
//

import TVServices

final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent() async -> (any TVTopShelfContent)? {
        guard let store = TopShelfStore() else { return nil }
        let items = store.items().map { makeItem($0, cover: store.cover(romId: $0.romId)) }
        guard !items.isEmpty else { return nil }

        let section = TVTopShelfItemCollection(items: items)
        section.title = "Continue Playing"
        return TVTopShelfSectionedContent(sections: [section])
    }

    private func makeItem(_ item: TopShelfItem, cover: URL?) -> TVTopShelfSectionedItem {
        let shelfItem = TVTopShelfSectionedItem(identifier: String(item.romId))
        shelfItem.title = item.title
        shelfItem.imageShape = .poster
        shelfItem.setImageURL(cover, for: [.screenScale1x, .screenScale2x])
        let action = TVTopShelfAction(url: TopShelfLink.play(romId: item.romId))
        shelfItem.displayAction = action
        shelfItem.playAction = action
        return shelfItem
    }
}
