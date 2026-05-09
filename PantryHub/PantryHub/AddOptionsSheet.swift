import SwiftUI

struct AddOptionsSheet: View {
    @Binding var isPresented: Bool
    var onCamera: () -> Void
    var onUpload: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.phBorder)
                .frame(width: 40, height: 5)
                .padding(.top, 12)
                .padding(.bottom, 20)

            Text("Add Items")
                .font(.phTitle2)
                .foregroundStyle(Color.phTextPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.padding)
                .padding(.bottom, 16)

            VStack(spacing: 12) {
                // Camera — top half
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
                            Text("Take a Photo")
                                .font(.phHeadline)
                                .foregroundStyle(Color.phTextPrimary)
                            Text("Open camera to capture pantry, fridge, or shelves")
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

                // Upload from gallery — bottom half
                Button {
                    isPresented = false
                    onUpload()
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
                            Text("Choose from Gallery")
                                .font(.phHeadline)
                                .foregroundStyle(Color.phTextPrimary)
                            Text("Select images from your photo library")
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

            Spacer().frame(height: 32)
        }
        .background(Color.phBackground)
    }
}

// MARK: - New Folder Alert wrapper
struct NewFolderAlert: ViewModifier {
    @Binding var isPresented: Bool
    var onConfirm: (String) -> Void

    @State private var folderName = ""

    func body(content: Content) -> some View {
        content
            .alert("New Category", isPresented: $isPresented) {
                TextField("e.g. Meal Prep", text: $folderName)
                Button("Create") {
                    guard !folderName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    onConfirm(folderName)
                    folderName = ""
                }
                Button("Cancel", role: .cancel) { folderName = "" }
            } message: {
                Text("Enter a name for your new category folder")
            }
    }
}

extension View {
    func newFolderAlert(isPresented: Binding<Bool>, onConfirm: @escaping (String) -> Void) -> some View {
        modifier(NewFolderAlert(isPresented: isPresented, onConfirm: onConfirm))
    }
}

#Preview {
    Color.phBackground
        .sheet(isPresented: .constant(true)) {
            AddOptionsSheet(
                isPresented: .constant(true),
                onCamera: {},
                onUpload: {}
            )
            .presentationDetents([.height(320)])
        }
}
