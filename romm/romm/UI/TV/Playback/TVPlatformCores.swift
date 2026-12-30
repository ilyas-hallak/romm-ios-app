//
//  TVPlatformCores.swift
//  romm
//
//  The core the Apple TV plays a platform with, only when it actually ships
//  in this build: the platform map also names iOS-only cores like Flycast.
//

import Foundation

struct TVPlatformCores {
    let availability: PLibretroCoreAvailability
    var streamingOffer: TVStreamingOffer? = nil

    func core(forPlatformSlug slug: String?) -> LibretroCore? {
        guard let slug, let core = PlatformSlugToLibretroCore.map(slug), availability.isAvailable(core) else {
            return nil
        }
        return core
    }

    /// Plays here, or comes as a stream from the server.
    func isPlayable(_ slug: String?) -> Bool {
        core(forPlatformSlug: slug) != nil || streamingOffer?.streams(platformSlug: slug) == true
    }

    /// Ask `isPlayable` again afterwards. Only waits for the server when streaming is on.
    func refreshStreaming() async {
        guard let streamingOffer, streamingOffer.isEnabled else { return }
        await streamingOffer.refresh()
    }
}
