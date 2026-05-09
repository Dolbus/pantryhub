import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Rounded corners helper

struct RoundedCornersShape: Shape {
    var radius: CGFloat
    var corners: UIRectCorner
    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: radius, height: radius)
        )
        return Path(path.cgPath)
    }
}

// MARK: - Recipe Attachment Options Sheet

struct RecipeAddOptionsSheet: View {
    @Binding var isPresented: Bool
    var onCamera: () -> Void
    var onGallery: () -> Void
    var onFiles: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.phBorder)
                .frame(width: 40, height: 5)
                .padding(.top, 12)
                .padding(.bottom, 20)

            Text("Attach Image")
                .font(.phTitle2)
                .foregroundStyle(Color.phTextPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.padding)
                .padding(.bottom, 16)

            VStack(spacing: 12) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button {
                        isPresented = false
                        onCamera()
                    } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Color.phBlueLight)
                                    .frame(width: 44, height: 44)
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 20, weight: .medium))
                                    .foregroundStyle(Color.phBlue)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Camera")
                                    .font(.phHeadline)
                                    .foregroundStyle(Color.phTextPrimary)
                                Text("Capture any products or ingredients")
                                    .font(.phCaption)
                                    .foregroundStyle(Color.phTextSecond)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.phTextHint)
                        }
                        .padding(Theme.padding)
                        .background(Color.phCard)
                        .cornerRadius(Theme.cornerRadius)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    isPresented = false
                    onGallery()
                } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.phGreenLight)
                                .frame(width: 44, height: 44)
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(Color.phGreen)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Gallery")
                                .font(.phHeadline)
                                .foregroundStyle(Color.phTextPrimary)
                            Text("Choose saved images from your photo library")
                                .font(.phCaption)
                                .foregroundStyle(Color.phTextSecond)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.phTextHint)
                    }
                    .padding(Theme.padding)
                    .background(Color.phCard)
                    .cornerRadius(Theme.cornerRadius)
                }
                .buttonStyle(.plain)

                Button {
                    isPresented = false
                    onFiles()
                } label: {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.phFileOrangeLight)
                                .frame(width: 44, height: 44)
                            Image(systemName: "folder.fill")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(Color.phFileOrange)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Files")
                                .font(.phHeadline)
                                .foregroundStyle(Color.phTextPrimary)
                            Text("Upload an image from your Files")
                                .font(.phCaption)
                                .foregroundStyle(Color.phTextSecond)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.phTextHint)
                    }
                    .padding(Theme.padding)
                    .background(Color.phCard)
                    .cornerRadius(Theme.cornerRadius)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, Theme.padding)

            Button {
                isPresented = false
            } label: {
                Text("Cancel")
                    .font(.phBodyMed)
                    .foregroundStyle(Color.phTextPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Color.phCard)
                    .cornerRadius(Theme.cornerRadius)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 12)

            Spacer().frame(height: 24)
        }
        .background(Color.phBackground)
    }
}

// MARK: - Recipe File Picker (UIDocumentPickerViewController)

struct RecipeFilePicker: UIViewControllerRepresentable {
    var onImagesPicked: ([UIImage]) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType] = [.png, .jpeg, .heic, .heif, .image]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onImagesPicked: onImagesPicked, dismiss: dismiss)
    }

    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onImagesPicked: ([UIImage]) -> Void
        let dismiss: DismissAction

        init(onImagesPicked: @escaping ([UIImage]) -> Void, dismiss: DismissAction) {
            self.onImagesPicked = onImagesPicked
            self.dismiss = dismiss
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            let images = urls.compactMap { url -> UIImage? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return UIImage(data: data)
            }
            if !images.isEmpty { onImagesPicked(images) }
            dismiss()
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            dismiss()
        }
    }
}
