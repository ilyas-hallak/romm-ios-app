import Foundation

/// The files a ROM is made of, as the queue needs them before it can start a
/// single transfer.
///
/// Its own seam because this is the one thing the queue has to ask the server
/// for, while everything else it does is local. A fake in its place lets the
/// whole queue be driven without a network.
protocol PROMFileListProvider {
    func files(for rom: Rom) async throws -> [RomFileInfo]
}

/// Works the file list out from the server ROM details, the ROM's own file
/// first. Falls back to a name taken from the ROM when the details list no files.
final class ROMDetailsFileListProvider: PROMFileListProvider {

    private let apiClient: PRommAPIClient

    init(apiClient: PRommAPIClient) {
        self.apiClient = apiClient
    }

    func files(for rom: Rom) async throws -> [RomFileInfo] {
        let details = try await apiClient.getRomDetails(id: rom.id)
        let files = listedFiles(of: details)
        guard files.isEmpty else { return files }
        return [namedFile(of: details) ?? fallbackFile(for: rom)]
    }

    /// `fsName` is not added on its own: for a game in a folder it names the
    /// folder, which is not a file that could be downloaded.
    private func listedFiles(of details: DetailedRomSchema) -> [RomFileInfo] {
        let files = details.files.filter { !$0.fileName.isEmpty }
        let ownFile = files.filter { $0.fileName == details.fsName }
        let otherFiles = files.filter { $0.fileName != details.fsName }
        return (ownFile + otherFiles).map(RomFileInfo.init(from:))
    }

    private func namedFile(of details: DetailedRomSchema) -> RomFileInfo? {
        guard !details.fsName.isEmpty else { return nil }
        return RomFileInfo(
            id: details.fsName,
            fileName: details.fsName,
            fileSizeBytes: Int64(details.fsSizeBytes),
            fileExtension: (details.fsName as NSString).pathExtension
        )
    }

    /// Stands in when the details carry no usable file at all.
    private func fallbackFile(for rom: Rom) -> RomFileInfo {
        let name = rom.fileName ?? "\(rom.name).rom"
        return RomFileInfo(
            id: name,
            fileName: name,
            fileSizeBytes: Int64(rom.sizeBytes ?? 0),
            fileExtension: (name as NSString).pathExtension
        )
    }
}
