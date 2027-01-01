import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct Shot {
    var image: UIImage?
    var video: Data?
}

/// The system camera. Videos are capped at 15 seconds.
struct CameraView: UIViewControllerRepresentable {
    var video: Bool
    var onShot: (Shot) -> Void
    @Environment(\.dismiss) private var dismiss

    static var available: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.mediaTypes = [video ? UTType.movie.identifier : UTType.image.identifier]
        c.cameraCaptureMode = video ? .video : .photo
        c.videoMaximumDuration = 15
        c.videoQuality = .typeMedium
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_: UIImagePickerController, context _: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraView
        init(_ p: CameraView) { parent = p }
        func imagePickerController(_: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let parent = parent
            if let url = info[.mediaURL] as? URL {
                Task { @MainActor in
                    let data = try? Data(contentsOf: url)
                    parent.onShot(Shot(image: await url.firstFrame(), video: data))
                    try? FileManager.default.removeItem(at: url)
                    parent.dismiss()
                }
            } else {
                parent.onShot(Shot(image: info[.originalImage] as? UIImage))
                parent.dismiss()
            }
        }
        func imagePickerControllerDidCancel(_: UIImagePickerController) { parent.dismiss() }
    }
}

extension URL {
    func firstFrame() async -> UIImage? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: self))
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 1600, height: 1600)
        return (try? await g.image(at: .zero)).map { UIImage(cgImage: $0.image) }
    }
}
