import Testing
@testable import romm

@MainActor
struct LibretroFrontendAudioTests {

    /// Closing the menu resumes the audio even when the game never loaded.
    @Test func resumingWithoutALoadedGameLeavesTheEngineOff() {
        let frontend = LibretroFrontend.shared

        frontend.resumeAudio()

        #expect(!frontend.audioEngine.isRunning)
    }
}
