//
//  TVRomMetadataSection.swift
//  romm-tv
//
//  Genres, franchise, game modes, regions, languages, age rating and score,
//  laid out for ten-foot viewing: plain text, nothing focusable, so the
//  remote never has to tab through labels to reach Play.
//

import SwiftUI

struct TVRomMetadataSection: View {
    let rom: Rom
    let details: RomDetails?

    private let columns = [GridItem(.flexible(), spacing: 48), GridItem(.flexible(), spacing: 48)]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let creditsLine {
                Text(creditsLine)
                    .font(RommTypography.body)
                    .foregroundStyle(.secondary)
            }

            if !fields.isEmpty {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                    ForEach(fields) { field in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(field.label)
                                .font(RommTypography.caption)
                                .foregroundStyle(.secondary)
                            Text(field.value)
                                .font(RommTypography.body)
                        }
                    }
                }
                .frame(maxWidth: 900, alignment: .leading)
            }
        }
    }

    private var creditsLine: String? {
        RomMetadataFormatter.creditsLine(
            developer: details?.developer,
            publisher: details?.publisher,
            releaseYear: rom.releaseYear
        )
    }

    private var fields: [RomMetadataFormatter.Field] {
        RomMetadataFormatter.fields(
            genres: details?.genre ?? [],
            franchises: details?.franchises ?? [],
            gameModes: details?.gameModes ?? [],
            regions: rom.regions,
            languages: rom.languages,
            ageRatings: details?.ageRatings ?? [],
            averageRating: details?.averageRating
        )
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
