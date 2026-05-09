//
//  ImageCaptureView.swift
//  PantryHub
//
//  Simple camera or gallery flow — no onboarding. Camera opens camera; Gallery opens photo library only.
//

import SwiftUI
import PhotosUI

struct ImageCaptureView: View {
    @Binding var isPresented: Bool
    var source: Source
    var initialImages: [UIImage]? = nil
    var onItemsAdded: ([PantryItem]) -> Void

    enum Source {
        case camera
        case gallery
    }

    @State private var capturedImages: [UIImage] = []
    @State private var loadedGalleryImages: [UIImage] = []
    @State private var showGalleryPicker = false
    @State private var isAnalyzing = false
    @State private var analyzeError: String?
    @State private var showAnalyzeError = false
    @State private var navigateToResults = false
    @State private var allScanResults: [ScanResult] = []
    @State private var showCamera = false
    @State private var hasInitializedFromParent = false

    var body: some View {
        ZStack {
            Color.phBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        if source == .camera {
                            if capturedImages.isEmpty {
                                cameraSection
                            } else {
                                Button {
                                    showCamera = true
                                } label: {
                                    Label("Add Another Photo", systemImage: "plus.circle.fill")
                                        .font(.phCaptionMed)
                                        .foregroundStyle(Color.phGreen)
                                }
                            }
                        } else {
                            if loadedGalleryImages.isEmpty {
                                gallerySection
                            } else {
                                Button {
                                    showGalleryPicker = true
                                } label: {
                                    Label("Add More from Gallery", systemImage: "plus.circle.fill")
                                        .font(.phCaptionMed)
                                        .foregroundStyle(Color.phGreen)
                                }
                            }
                        }
                        if !allImages.isEmpty {
                            imagePreviewsSection
                            analyzeButton
                        }
                    }
                    .padding(Theme.padding)
                    .padding(.bottom, 40)
                }
            }
            .disabled(isAnalyzing)

            if isAnalyzing {
                Color.black.opacity(0.4)
                    .ignoresSafeArea()
                VStack(spacing: 16) {
                    ProgressView()
                        .scaleEffect(1.5)
                        .tint(.white)
                    Text("Analyzing photos...")
                        .font(.phBodyMed)
                        .foregroundStyle(.white)
                }
            }
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker(image: $capturedImages)
        }
        .sheet(isPresented: $showGalleryPicker) {
            GalleryPicker(images: $loadedGalleryImages)
        }
        .alert("Scan Error", isPresented: $showAnalyzeError) {
            Button("Try Again") { analyzeError = nil; showAnalyzeError = false }
        } message: {
            if let err = analyzeError {
                Text(err)
            }
        }
        .fullScreenCover(isPresented: $navigateToResults) {
            ScanResultsView(
                results: allScanResults,
                isPresented: $navigateToResults,
                onConfirm: { items in
                    isPresented = false
                    onItemsAdded(items)
                }
            )
        }
        .onAppear {
            if let initial = initialImages, !initial.isEmpty {
                hasInitializedFromParent = true
                if source == .camera {
                    capturedImages = initial
                    showCamera = false
                } else {
                    loadedGalleryImages = initial
                    showCamera = false
                    showGalleryPicker = false
                }
            } else if !hasInitializedFromParent {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    guard !hasInitializedFromParent,
                          capturedImages.isEmpty,
                          loadedGalleryImages.isEmpty else { return }
                    if source == .camera {
                        showCamera = true
                    } else {
                        showGalleryPicker = true
                    }
                }
            }
        }
    }

    private var allImages: [UIImage] {
        source == .camera ? capturedImages : loadedGalleryImages
    }

    // MARK: - Header
    private var headerBar: some View {
        HStack {
            Button {
                isPresented = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.phTextPrimary)
                    .frame(width: 36, height: 36)
                    .background(Color.phCard)
                    .clipShape(Circle())
            }
            Spacer()
            Text(source == .camera ? "Take Photos" : "Choose from Gallery")
                .font(.phHeadline)
                .foregroundStyle(Color.phTextPrimary)
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, 14)
    }

    // MARK: - Camera Section
    private var cameraSection: some View {
        VStack(spacing: 16) {
            Button {
                showCamera = true
            } label: {
                VStack(spacing: 12) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(Color.phGreen)
                    Text("Open Camera")
                        .font(.phHeadline)
                        .foregroundStyle(Color.phTextPrimary)
                    Text("Take a photo of your pantry items")
                        .font(.phCaption)
                        .foregroundStyle(Color.phTextSecond)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .background(Color.phGreenLight.opacity(0.5))
                .cornerRadius(Theme.cornerRadius)
            }
            .buttonStyle(.plain)

            if !capturedImages.isEmpty {
                Button {
                    showCamera = true
                } label: {
                    Label("Add Another Photo", systemImage: "plus.circle.fill")
                        .font(.phCaptionMed)
                        .foregroundStyle(Color.phGreen)
                }
            }
        }
    }

    // MARK: - Gallery Section (opens photo library only, not camera)
    private var gallerySection: some View {
        Button {
            showGalleryPicker = true
        } label: {
            VStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 48))
                    .foregroundStyle(Color.phGreen)
                Text("Choose from Gallery")
                    .font(.phHeadline)
                    .foregroundStyle(Color.phTextPrimary)
                Text("Select images from your photo library")
                    .font(.phCaption)
                    .foregroundStyle(Color.phTextSecond)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
            .background(Color.phGreenLight.opacity(0.5))
            .cornerRadius(Theme.cornerRadius)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Image Previews
    private var imagePreviewsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(allImages.count) photo\(allImages.count == 1 ? "" : "s") selected")
                .font(.phCaptionMed)
                .foregroundStyle(Color.phTextSecond)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Array(allImages.enumerated()), id: \.offset) { _, img in
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 72, height: 72)
                            .clipped()
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(Color.phBorder, lineWidth: 1)
                            )
                    }
                }
            }
        }
    }

    // MARK: - Analyze Button
    private var analyzeButton: some View {
        Button {
            Task { await analyze() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 18))
                Text("Analyze Photos")
                    .font(.phBodyMed)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.phGreen)
            .cornerRadius(Theme.cornerRadius)
        }
        .disabled(isAnalyzing || allImages.isEmpty)
    }

    private func analyze() async {
        guard !allImages.isEmpty else { return }
        isAnalyzing = true
        analyzeError = nil
        defer { isAnalyzing = false }

        let imageData = allImages.compactMap { $0.jpegData(compressionQuality: 0.8) }

        guard !imageData.isEmpty else {
            analyzeError = "Could not process images."
            showAnalyzeError = true
            return
        }

        do {
            let results = try await VisionService.analyzeImages(images: imageData, zone: .unassigned)
            await MainActor.run {
                allScanResults = results
                navigateToResults = true
            }
        } catch let visionError as VisionError {
            await MainActor.run {
                analyzeError = visionError.localizedDescription
                showAnalyzeError = true
            }
        } catch {
            await MainActor.run {
                analyzeError = "Something went wrong. Please try again."
                showAnalyzeError = true
            }
        }
    }
}

// MARK: - Camera Picker (UIImagePickerController wrapper)
struct CameraPicker: UIViewControllerRepresentable {
    @Binding var image: [UIImage]
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker

        init(_ parent: CameraPicker) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.image = parent.image + [img]
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Gallery Picker (PHPickerViewController — photo library only, no camera)
struct GalleryPicker: UIViewControllerRepresentable {
    @Binding var images: [UIImage]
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
        Coordinator(self, dismiss: dismiss)
    }

    class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: GalleryPicker
        let dismiss: DismissAction

        init(_ parent: GalleryPicker, dismiss: DismissAction) {
            self.parent = parent
            self.dismiss = dismiss
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard !results.isEmpty else {
                dismiss()
                return
            }

            let group = DispatchGroup()
            var loadedImages = [UIImage?](repeating: nil, count: results.count)

            for (index, result) in results.enumerated() {
                group.enter()
                result.itemProvider.loadObject(ofClass: UIImage.self) { object, _ in
                    if let img = object as? UIImage {
                        loadedImages[index] = img
                    }
                    group.leave()
                }
            }

            group.notify(queue: .main) {
                self.parent.images = loadedImages.compactMap { $0 }
                self.dismiss()
            }
        }
    }
}

#Preview {
    ImageCaptureView(isPresented: .constant(true), source: .gallery, onItemsAdded: { _ in })
}
