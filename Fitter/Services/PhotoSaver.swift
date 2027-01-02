import Foundation
import Photos

/// Puts copies in the Photos app. Only asks to add, never to look at your library.
enum PhotoSaver {
    enum Problem: Error { case notAllowed, failed }
    struct Item: Sendable { var date: Date; var image: Data?; var video: Data? }

    /// All or nothing, each with the date it was taken.
    static func save(_ items: [Item]) async throws {
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard access == .authorized || access == .limited else { throw Problem.notAllowed }
        var files: [URL] = []
        defer { for f in files { try? FileManager.default.removeItem(at: f) } }
        var jobs: [(date: Date, type: PHAssetResourceType, url: URL)] = []
        for i in items {
            guard let data = i.video ?? i.image else { continue }
            let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).\(i.video == nil ? "jpg" : suffix(data))")
            files.append(url)
            try data.write(to: url, options: .completeFileProtection)
            jobs.append((i.date, i.video == nil ? .photo : .video, url))
        }
        guard !jobs.isEmpty else { throw Problem.failed }
        let all = jobs
        try await PHPhotoLibrary.shared().performChanges {
            for j in all {
                let r = PHAssetCreationRequest.forAsset()
                r.creationDate = j.date
                r.addResource(with: j.type, fileURL: j.url, options: nil)
            }
        }
    }

    /// The camera makes QuickTime files, the shrunk library videos are mp4. The file says which at byte 8.
    static func suffix(_ video: Data) -> String { video.dropFirst(8).prefix(4).elementsEqual(Data("qt  ".utf8)) ? "mov" : "mp4" }
}
