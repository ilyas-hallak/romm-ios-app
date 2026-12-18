//
//  RomMetadataFormatterTests.swift
//  rommTests
//

import Testing
@testable import romm

struct RomMetadataFormatterTests {

    @Test func creditsLineJoinsDeveloperPublisherAndYear() {
        let line = RomMetadataFormatter.creditsLine(developer: "Nintendo", publisher: "Nintendo EPD", releaseYear: 2017)
        #expect(line == "Nintendo · Nintendo EPD · 2017")
    }

    @Test func creditsLineDropsAPublisherThatRepeatsTheDeveloper() {
        let line = RomMetadataFormatter.creditsLine(developer: "Nintendo", publisher: "Nintendo", releaseYear: nil)
        #expect(line == "Nintendo")
    }

    @Test func creditsLineSkipsMissingFields() {
        let line = RomMetadataFormatter.creditsLine(developer: nil, publisher: nil, releaseYear: 2017)
        #expect(line == "2017")
    }

    @Test func creditsLineIsNilWhenNothingIsKnown() {
        let line = RomMetadataFormatter.creditsLine(developer: nil, publisher: nil, releaseYear: nil)
        #expect(line == nil)
    }

    @Test func fieldsOmitEmptyLists() {
        let fields = RomMetadataFormatter.fields(
            genres: ["Platformer"],
            franchises: [],
            gameModes: [],
            regions: [],
            languages: [],
            ageRatings: [],
            averageRating: nil
        )
        #expect(fields.map(\.id) == ["genres"])
    }

    @Test func fieldsJoinValuesUpToTheLimit() {
        let fields = RomMetadataFormatter.fields(
            genres: ["Platformer", "Adventure"],
            franchises: [],
            gameModes: [],
            regions: [],
            languages: [],
            ageRatings: [],
            averageRating: nil
        )
        #expect(fields.first?.value == "Platformer, Adventure")
    }

    @Test func fieldsCollapseExtraValuesIntoACount() {
        let fields = RomMetadataFormatter.fields(
            genres: [],
            franchises: [],
            gameModes: [],
            regions: ["US", "EU", "JP", "AU", "BR"],
            languages: [],
            ageRatings: [],
            averageRating: nil
        )
        #expect(fields.first?.value == "US, EU, JP +2")
    }

    @Test func fieldsFormatTheAverageRating() {
        let fields = RomMetadataFormatter.fields(
            genres: [],
            franchises: [],
            gameModes: [],
            regions: [],
            languages: [],
            ageRatings: [],
            averageRating: 87.5
        )
        #expect(fields.first?.value == "87.5 / 100")
    }

    @Test func fieldsAreEmptyWhenNothingIsKnown() {
        let fields = RomMetadataFormatter.fields(
            genres: [],
            franchises: [],
            gameModes: [],
            regions: [],
            languages: [],
            ageRatings: [],
            averageRating: nil
        )
        #expect(fields.isEmpty)
    }

    @Test func ratingBadgeTextRoundsToAWholeNumber() {
        #expect(RomMetadataFormatter.ratingBadgeText(93.6) == "★ 94")
    }

    @Test func eyebrowLineJoinsPlatformYearAndSize() {
        let line = RomMetadataFormatter.eyebrowLine(platformDisplayName: "PlayStation 2", releaseYear: 2005, sizeBytes: 700_000_000)
        #expect(line == "PlayStation 2 · 2005 · 700 MB")
    }

    @Test func eyebrowLineSkipsMissingFields() {
        let line = RomMetadataFormatter.eyebrowLine(platformDisplayName: "PlayStation 2", releaseYear: nil, sizeBytes: nil)
        #expect(line == "PlayStation 2")
    }

    @Test func eyebrowLineIsNilWhenNothingIsKnown() {
        let line = RomMetadataFormatter.eyebrowLine(platformDisplayName: nil, releaseYear: nil, sizeBytes: nil)
        #expect(line == nil)
    }
}
