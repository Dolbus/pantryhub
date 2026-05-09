import SwiftUI

struct ProductEditView: View {
    @State var result: ScanResult
    var onSave: (ScanResult) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var productName: String = ""
    @State private var brand: String = ""
    @State private var fullness: Double = 1.0
    @State private var selectedCategory: ItemCategory = .dairy
    @FocusState private var focusedField: Field?

    enum Field { case name, brand }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.phBackground.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        productHeader
                        formCard
                        fullnessSection
                        categorySection
                        Spacer().frame(height: 20)
                    }
                    .padding(.horizontal, Theme.padding)
                    .padding(.top, 12)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Color.phTextSecond)
                }
                ToolbarItem(placement: .principal) {
                    Text("Edit Product")
                        .font(.phHeadline)
                        .foregroundStyle(Color.phTextPrimary)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        var updated = result
                        updated.productName = productName
                        updated.brand = brand
                        updated.fullness = fullness
                        updated.category = selectedCategory
                        onSave(updated)
                        dismiss()
                    }
                    .font(.phBodyMed)
                    .foregroundStyle(Color.phGreen)
                    .disabled(productName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .onAppear {
            productName = result.productName
            brand = result.brand
            fullness = result.fullness
            selectedCategory = result.category
        }
    }

    // MARK: - Product Header
    private var productHeader: some View {
        VStack(spacing: 12) {
            ProductPackageView(item: result.asDisplayItem, size: 90, showFillOverlay: false)
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)

            HStack(spacing: 6) {
                Circle()
                    .fill(result.confidence.confidenceColor)
                    .frame(width: 8, height: 8)
                Text(result.confidence.confidenceBandLabel)
                    .font(.phCaption)
                    .foregroundStyle(Color.phTextSecond)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .phCard()
    }

    // MARK: - Form Fields
    private var formCard: some View {
        VStack(spacing: 0) {
            fieldRow(icon: "tag.fill", iconColor: Color.phBlue,
                     label: "Product Name") {
                TextField("e.g. Whole Milk", text: $productName)
                    .font(.phBody)
                    .foregroundStyle(Color.phTextPrimary)
                    .focused($focusedField, equals: .name)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .brand }
            }
            Divider().padding(.leading, 56)
            fieldRow(icon: "building.2.fill", iconColor: Color.phOrange,
                     label: "Brand") {
                TextField("e.g. Organic Valley", text: $brand)
                    .font(.phBody)
                    .foregroundStyle(Color.phTextPrimary)
                    .focused($focusedField, equals: .brand)
                    .submitLabel(.done)
                    .onSubmit { focusedField = nil }
            }
        }
        .phCard()
    }

    @ViewBuilder
    private func fieldRow<Content: View>(
        icon: String,
        iconColor: Color,
        label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(iconColor.opacity(0.10))
                    .frame(width: 34, height: 34)
                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundStyle(iconColor)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.phMicro)
                    .foregroundStyle(Color.phTextSecond)
                content()
            }
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, 12)
    }

    // MARK: - Fullness Section
    private var fullnessSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Initial Fullness", systemImage: "drop.fill")
                    .font(.phHeadline)
                    .foregroundStyle(Color.phTextPrimary)
                Spacer()
                Text(fullness.fullnessBandLabel)
                    .font(.phHeadline)
                    .foregroundStyle(fullness.confidenceColor)
            }

            // Visual fullness bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.phBorder)
                        .frame(height: 20)
                    RoundedRectangle(cornerRadius: 10)
                        .fill(
                            LinearGradient(
                                colors: [fullness.confidenceColor, fullness.confidenceColor.opacity(0.6)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: geo.size.width * fullness, height: 20)
                        .animation(.spring(response: 0.3), value: fullness)
                }
            }
            .frame(height: 20)

            Slider(value: $fullness, in: 0...1, step: 0.05)
                .tint(fullness.confidenceColor)

            HStack {
                Text("Empty").font(.phMicro).foregroundStyle(Color.phTextHint)
                Spacer()
                Text("Full").font(.phMicro).foregroundStyle(Color.phTextHint)
            }
        }
        .padding(Theme.padding)
        .phCard()
    }

    // MARK: - Category Section
    private var categorySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Category")
                .font(.phHeadline)
                .foregroundStyle(Color.phTextPrimary)

            LazyVGrid(columns: Array(repeating: .init(.flexible()), count: 4), spacing: 10) {
                ForEach(ItemCategory.supabaseSafeCases) { cat in
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            selectedCategory = cat
                        }
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                Circle()
                                    .fill(selectedCategory == cat ? cat.color : cat.color.opacity(0.10))
                                    .frame(width: 42, height: 42)
                                Image(systemName: cat.icon)
                                    .font(.system(size: 16))
                                    .foregroundStyle(selectedCategory == cat ? .white : cat.color)
                            }
                            Text(cat.rawValue)
                                .font(.phMicro)
                                .foregroundStyle(selectedCategory == cat ? cat.color : Color.phTextSecond)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(Theme.padding)
        .phCard()
    }
}

#Preview {
    ProductEditView(result: ScanResult.mockScanResults[0], onSave: { _ in })
}
