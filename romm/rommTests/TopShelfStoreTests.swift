import Foundation
import Testing
@testable import romm

struct TopShelfStoreTests {
    private let suiteName = "TopShelfStoreTests-\(UUID().uuidString)"
    private let coversDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)

    private var store: TopShelfStore {
        TopShelfStore(defaults: UserDefaults(suiteName: suiteName)!, coversDirectory: coversDirectory)
    }

    @Test func itemsComeBackInOrder() {
        let items = [TopShelfItem(romId: 2, title: "B"), TopShelfItem(romId: 1, title: "A")]

        store.write(items)

        #expect(store.items() == items)
    }

    @Test func coversOfGamesThatLeftTheRowAreRemoved() throws {
        try store.writeCover(Data([1]), romId: 1)
        try store.writeCover(Data([2]), romId: 2)

        store.write([TopShelfItem(romId: 2, title: "B")])

        #expect(store.cover(romId: 1) == nil)
        #expect(store.cover(romId: 2) != nil)
    }

    @Test func aMissingCoverIsReportedAsNone() {
        #expect(store.cover(romId: 7) == nil)
    }

    @Test func aPlayLinkCarriesTheRomId() {
        let url = TopShelfLink.play(romId: 42)

        #expect(url.absoluteString == "romm://play/42")
        #expect(TopShelfLink.romId(from: url) == 42)
    }

    @Test func otherLinksAreNotPlayLinks() {
        #expect(TopShelfLink.romId(from: URL(string: "romm://pair?code=1")!) == nil)
        #expect(TopShelfLink.romId(from: URL(string: "romm://play/abc")!) == nil)
        #expect(TopShelfLink.romId(from: URL(string: "https://play/1")!) == nil)
    }
}
