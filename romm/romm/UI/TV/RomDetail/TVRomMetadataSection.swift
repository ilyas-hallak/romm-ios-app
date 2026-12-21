//
//  TVRomMetadataSection.swift
//  romm-tv
//
//  The Overview tab's metadata grid: developer/publisher, franchise, game
//  modes, regions, languages, age rating and score, laid out for ten-foot
//  viewing: plain text, nothing focusable, so the remote never has to tab
//  through labels to reach Play. Genres already show as hero chips, so they
//  are left out here.
//

import SwiftUI

struct TVRomMetadataSection: View {
    let rom: Rom
    let details: RomDetails?

    var body: some View {
        if !fields.isEmpty {
            // `Grid`, not `LazyVGrid`: a `LazyVGrid` cell centers vertically
            // against the row's tallest cell no matter its own frame, so a
            // two-line value next to a one-line one throws off the next
            // row's label. `GridRow(alignment: .top)` aligns the row itself.
            Grid(alignment: .leading, horizontalSpacing: RommSpacing.cardSpacing, verticalSpacing: RommSpacing.contentSpacing) {
                ForEach(fieldRows.indices, id: \.self) { rowIndex in
                    GridRow(alignment: .top) {
                        ForEach(fieldRows[rowIndex]) { field in
                            VStack(alignment: .leading, spacing: RommSpacing.tightSpacing) {
                                Text(field.label)
                                    .font(RommTypography.caption)
                                    .textCase(.uppercase)
                                    .foregroundStyle(.secondary)
                                Text(field.value)
                                    .font(RommTypography.body)
                            }
                        }
                        if fieldRows[rowIndex].count == 1 {
                            Color.clear
                        }
                    }
                }
            }
            .frame(maxWidth: 900, alignment: .leading)
        }
    }

    private var fieldRows: [[RomMetadataFormatter.Field]] {
        stride(from: 0, to: fields.count, by: 2).map { Array(fields[$0..<min($0 + 2, fields.count)]) }
    }

    private var fields: [RomMetadataFormatter.Field] {
        var fields: [RomMetadataFormatter.Field] = []
        if let developerPublisher = RomMetadataFormatter.creditsLine(
            developer: details?.developer, publisher: details?.publisher, releaseYear: nil
        ) {
            fields.append(.init(id: "developerPublisher", label: "Developer/Publisher", value: developerPublisher))
        }
        fields += RomMetadataFormatter.fields(
            genres: [],
            franchises: details?.franchises ?? [],
            gameModes: details?.gameModes ?? [],
            regions: rom.regions,
            languages: rom.languages,
            ageRatings: details?.ageRatings ?? [],
            averageRating: details?.averageRating
        )
        return fields
    }
}

#Preview("Full metadata") {
    TVRomMetadataSection(
        rom: Rom(
            id: 1,
            name: "Tekken 5",
            platformId: 1,
            releaseYear: 2005,
            languages: ["English", "Japanese", "German", "French", "Italian"],
            regions: ["US", "EU", "JP"]
        ),
        details: RomDetails(
            id: 1,
            name: "Tekken 5",
            platformId: 1,
            genre: ["Fighting", "Action"],
            developer: "Namco",
            publisher: "Namco",
            franchises: ["Tekken"],
            companies: ["Namco"],
            gameModes: ["Single Player", "Multiplayer"],
            ageRatings: ["PEGI 16", "ESRB T"],
            averageRating: 85.0,
            platformDisplayName: "PlayStation 2"
        )
    )
    .padding(60)
    .background(RommColors.background)
}

#Preview("Minimal metadata") {
    TVRomMetadataSection(
        rom: Rom(id: 2, name: "Unknown Game", platformId: 1),
        details: nil
    )
    .padding(60)
    .background(RommColors.background)
}
