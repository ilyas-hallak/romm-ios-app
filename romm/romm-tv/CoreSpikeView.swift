#if DEBUG
import SwiftUI
import UIKit

/// Debug proof that a libretro core loads and draws on tvOS. Not the TV player.
///
/// Plays the first file in `<storage>/CoreSpike/`. Without a BIOS in
/// `LibretroSystem/` PCSX ReARMed falls back to its HLE BIOS.
struct CoreSpikeView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> CoreSpikeViewController {
        CoreSpikeViewController()
    }

    func updateUIViewController(_ controller: CoreSpikeViewController, context: Context) {}
}

final class CoreSpikeViewController: UIViewController {
    private let core = LibretroCore.pcsxRearmed
    private let frontend = LibretroFrontend.shared
    private let videoView = LibretroVideoView()
    private let statusLabel = UILabel()
    private var statusTimer: Timer?
    private var lastFrameCount: UInt64 = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        videoView.frame = view.bounds
        videoView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(videoView)

        statusLabel.textColor = .white
        statusLabel.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        statusLabel.font = .monospacedSystemFont(ofSize: 24, weight: .regular)
        statusLabel.numberOfLines = 0
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 60),
            statusLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 40),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        statusTimer?.invalidate()
        frontend.stop()
        frontend.videoSink = nil
    }

    private func start() {
        let storage = DefaultFileSystemService.documentsDirectory()
        let spikeDirectory = storage.appendingPathComponent("CoreSpike", isDirectory: true)
        try? FileManager.default.createDirectory(at: spikeDirectory, withIntermediateDirectories: true)

        guard let corePath = locateCore() else {
            return report("Core \(core.dylibName) not found in Frameworks")
        }
        guard let game = firstFile(in: spikeDirectory) else {
            return report("No game in \(spikeDirectory.path)")
        }

        frontend.videoSink = videoView
        do {
            try frontend.load(
                core: core,
                corePath: corePath,
                gamePath: game.path,
                systemDir: storage.appendingPathComponent("LibretroSystem").path,
                saveDir: storage.appendingPathComponent("LibretroSaves").path,
                sramURL: spikeDirectory.appendingPathComponent("spike.srm"),
                portDevice: LibretroABI.DEVICE_JOYPAD
            )
        } catch {
            return report("Load failed: \(error)")
        }
        frontend.startRunLoop()
        report("Running \(game.lastPathComponent)")

        statusTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reportFrameRate() }
        }
    }

    private func reportFrameRate() {
        let frames = frontend.frameCount
        report("\(frames - lastFrameCount) fps, \(frames) frames")
        lastFrameCount = frames
    }

    private func locateCore() -> String? {
        let name = core.dylibName
        guard let url = Bundle.main.privateFrameworksURL?
            .appendingPathComponent("\(name).framework/\(name)") else { return nil }
        return FileManager.default.fileExists(atPath: url.path) ? url.path : nil
    }

    private func firstFile(in directory: URL) -> URL? {
        let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )
        return files?.filter { $0.pathExtension != "srm" }.sorted { $0.path < $1.path }.first
    }

    private func report(_ message: String) {
        print("[CoreSpike] \(message)")
        statusLabel.text = message
    }
}
#endif
