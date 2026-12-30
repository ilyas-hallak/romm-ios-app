import Testing
@testable import romm

@MainActor
struct TVStreamingOfferTests {
    @Test func isTheMainButtonOnlyForGamesTheAppleTVCannotPlay() async {
        let offer = TVStreamingOffer.fake(streaming: ["ps2", "psx"])
        await offer.refresh()
        #expect(offer.placement(platformSlug: "PS2", playsOnThisAppleTV: false) == .mainButton)
        #expect(offer.placement(platformSlug: "psx", playsOnThisAppleTV: true) == .moreMenu)
        #expect(offer.placement(platformSlug: "xbox", playsOnThisAppleTV: false) == nil)
        #expect(offer.placement(platformSlug: nil, playsOnThisAppleTV: false) == nil)
    }

    @Test func offersNothingWhileTurnedOffButCanBeTurnedOn() async {
        let offer = TVStreamingOffer.fake(streaming: ["ps2"], isEnabled: false)
        #expect(!offer.belongsInSettings)
        await offer.refresh()
        #expect(offer.placement(platformSlug: "ps2", playsOnThisAppleTV: false) == nil)
        #expect(offer.belongsInSettings)
        offer.isEnabled = true
        #expect(offer.placement(platformSlug: "ps2", playsOnThisAppleTV: false) == .mainButton)
    }

    @Test func aServerWithoutStreamingShowsNothing() async {
        let offer = TVStreamingOffer.fake(streaming: [], isEnabled: false)
        await offer.refresh()
        #expect(!offer.belongsInSettings)
    }

    @Test func forgetsTheAnswerOnLogOut() async {
        let offer = TVStreamingOffer.fake(streaming: ["ps2"])
        await offer.refresh()
        offer.reset()
        #expect(!offer.streams(platformSlug: "ps2"))
    }

    @Test func streamedPlatformsCountAsPlayable() async {
        struct NoCores: PLibretroCoreAvailability {
            func isAvailable(_ core: LibretroCore) -> Bool { false }
        }
        let offer = TVStreamingOffer.fake(streaming: ["ps2"])
        let platforms = TVPlatformCores(availability: NoCores(), streamingOffer: offer)
        #expect(!platforms.isPlayable("ps2"))
        await offer.refresh()
        #expect(platforms.isPlayable("ps2") && !platforms.isPlayable("gb"))
    }
}
