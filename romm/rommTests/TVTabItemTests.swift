//
//  TVTabItemTests.swift
//  rommTests
//
//  Covers TVTabItem.stepped(by:): steps left/right through the bar and
//  stays put at either end instead of wrapping around.
//

import Testing
@testable import romm

struct TVTabItemTests {

    @Test func stepsForwardThroughEachTab() {
        #expect(TVTabItem.home.stepped(by: 1) == .platforms)
        #expect(TVTabItem.platforms.stepped(by: 1) == .downloads)
        #expect(TVTabItem.downloads.stepped(by: 1) == .settings)
        #expect(TVTabItem.settings.stepped(by: 1) == .search)
    }

    @Test func stepsBackwardThroughEachTab() {
        #expect(TVTabItem.search.stepped(by: -1) == .settings)
        #expect(TVTabItem.settings.stepped(by: -1) == .downloads)
        #expect(TVTabItem.downloads.stepped(by: -1) == .platforms)
        #expect(TVTabItem.platforms.stepped(by: -1) == .home)
    }

    @Test func staysPutPastEitherEnd() {
        #expect(TVTabItem.home.stepped(by: -1) == .home)
        #expect(TVTabItem.search.stepped(by: 1) == .search)
    }
}
