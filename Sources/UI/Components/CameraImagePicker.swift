import SwiftUI
import UIKit

/// Swift 6 `@MainActor` wrapper around `UIImagePickerController` for tire condition photography.
/// Uses `.camera` on physical devices when available and falls back to `.photoLibrary` on Simulator.
@MainActor
struct CameraImagePicker: UIViewControllerRepresentable {
    let onCapture: @MainActor (Data) -> Void
    let onCancel: @MainActor () -> Void

    /// Creates a camera image picker delivering JPEG `Data` or cancellation on `@MainActor`.
    init(
        onCapture: @escaping @MainActor (Data) -> Void,
        onCancel: @escaping @MainActor () -> Void = {}
    ) {
        self.onCapture = onCapture
        self.onCancel = onCancel
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {
        context.coordinator.onCapture = onCapture
        context.coordinator.onCancel = onCancel
    }

    /// `@MainActor` delegate bridging `UIImagePickerController` callbacks into SwiftUI closures.
    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        var onCapture: @MainActor (Data) -> Void
        var onCancel: @MainActor () -> Void

        init(
            onCapture: @escaping @MainActor (Data) -> Void,
            onCancel: @escaping @MainActor () -> Void
        ) {
            self.onCapture = onCapture
            self.onCancel = onCancel
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage,
               let data = image.jpegData(compressionQuality: 0.9) {
                onCapture(data)
            } else {
                onCancel()
            }
            picker.dismiss(animated: true)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCancel()
            picker.dismiss(animated: true)
        }
    }
}
