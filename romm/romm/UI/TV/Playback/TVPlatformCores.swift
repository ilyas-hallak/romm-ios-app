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

    func core(forPlatformSlug slug: String?) -> LibretroCore? {
        guard let slug, let core = PlatformSlugToLibretroCore.map(slug), availability.isAvailable(core) else {
            return nil
        }
        return core
    }
}
