//
//  RecipeAttachmentPicker.swift
//  PantryHub
//
//  Sheet for selecting images to attach to recipe queries.
//

import SwiftUI
import PhotosUI

struct RecipeAttachmentPicker: View {
    var onImagesSelected: ([UIImage]) -> Void
    var onCancel: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        RecipeAttachmentPickerRepresentable(
            onImagesSelected: { images in
                onImagesSelected(images)
                dismiss()
            },
            onCancel: {
                onCancel()
                dismiss()
            }
        )
    }
}

// Wrapper that presents PHPicker
private struct RecipeAttachmentPickerRepresentable: UIViewControllerRepresentable {
    var onImagesSelected: ([UIImage]) -> Void
    var onCancel: () -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.selectionLimit = 10
        config.filter = .images
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onImagesSelected: onImagesSelected, onCancel: onCancel, dismiss: dismiss)
    }

    class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onImagesSelected: ([UIImage]) -> Void
        let onCancel: () -> Void
        let dismiss: DismissAction

        init(onImagesSelected: @escaping ([UIImage]) -> Void, onCancel: @escaping () -> Void, dismiss: DismissAction) {
            self.onImagesSelected = onImagesSelected
            self.onCancel = onCancel
            self.dismiss = dismiss
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard !results.isEmpty else {
                onCancel()
                return
            }
            let group = DispatchGroup()
            var loadedImages = [UIImage?](repeating: nil, count: results.count)
            for (index, result) in results.enumerated() {
                group.enter()
                result.itemProvider.loadObject(ofClass: UIImage.self) { object, _ in
                    if let img = object as? UIImage { loadedImages[index] = img }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                self.onImagesSelected(loadedImages.compactMap { $0 })
            }
        }
    }
}
