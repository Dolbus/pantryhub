import SwiftUI

struct HomeView: View {
    @Binding var showSettings: Bool
    @Environment(PantryStore.self) var pantryStore
    @Environment(AuthService.self) private var authService
    @State private var showAddSheet = false
    @State private var imageCaptureInput: ImageCaptureInput? = nil
    @State private var activePicker: PickerKind? = nil
    @State private var pendingPicker: PickerKind? = nil
    @State private var cameraImages: [UIImage] = []
    @State private var galleryImages: [UIImage] = []
    @State private var showNewFolderAlert = false
    @State private var customCategories: [String] = []
    @State private var selectedItem: PantryItem? = nil
    @State private var selectedUnitItem: PantryItem? = nil
    @State private var searchText = ""
    @State private var expandedCategories: Set<String> = []
    @State private var renamingCategory: String? = nil
    @State private var showRenameAlert = false
    @State private var renameText = ""
    @State private var showClearPantryAlert = false
    @State private var cachedCategorisedItems: [(key: String, items: [PantryItem])] = []

    private var filteredItems: [PantryItem] {
        if searchText.isEmpty { return pantryStore.items }
        return pantryStore.items.filter {
            $0.name.localizedCaseInsensitiveContains(searchText) ||
            $0.brand.localizedCaseInsensitiveContains(searchText)
        }
    }

    private func recomputeCategories() {
        var result: [(key: String, items: [PantryItem])] = []
        let filtered = filteredItems
        for cat in ItemCategory.allCases {
            let matching = filtered.filter { $0.category == cat }
            if !matching.isEmpty { result.append((cat.rawValue, matching)) }
        }
        for custom in customCategories {
            result.append((custom, []))
        }
        cachedCategorisedItems = result
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomTrailing) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        settingsAndSearchBar
                        if let syncError = pantryStore.syncError {
                            syncErrorBanner(syncError)
                        }
                        if filteredItems.isEmpty && searchText.isEmpty {
                            emptyState
                        } else {
                            expandCollapseBar
                            categoryList
                        }
                    }
                }
                .background(Color.phWarmCream)

                addButton
                    .padding(.bottom, geometry.safeAreaInsets.bottom)
            }
        }
        .sheet(isPresented: $showAddSheet, onDismiss: {
                if let p = pendingPicker {
                    activePicker = p
                    pendingPicker = nil
                }
            }) {
                AddOptionsSheet(
                    isPresented: $showAddSheet,
                    onCamera: {
                        showAddSheet = false
                        cameraImages = []
                        pendingPicker = .camera
                    },
                    onUpload: {
                        showAddSheet = false
                        galleryImages = []
                        pendingPicker = .gallery
                    }
                )
                .presentationDetents([.height(320)])
                .presentationDragIndicator(.hidden)
            }
            .fullScreenCover(item: $activePicker) { picker in
                Group {
                    switch picker {
                    case .camera:
                        CameraPicker(image: $cameraImages)
                    case .gallery:
                        GalleryPicker(images: $galleryImages)
                    }
                }
                .onDisappear {
                    let hadCameraImages = !cameraImages.isEmpty
                    let hadGalleryImages = !galleryImages.isEmpty
                    let camImages = cameraImages
                    let galImages = galleryImages
                    activePicker = nil
                    cameraImages = []
                    galleryImages = []
                    if hadCameraImages {
                        imageCaptureInput = ImageCaptureInput(source: .camera, images: camImages)
                    } else if hadGalleryImages {
                        imageCaptureInput = ImageCaptureInput(source: .gallery, images: galImages)
                    }
                }
            }
            .fullScreenCover(item: $imageCaptureInput) { input in
                ImageCaptureView(
                    isPresented: Binding(
                        get: { imageCaptureInput != nil },
                        set: { if !$0 { imageCaptureInput = nil } }
                    ),
                    source: input.source,
                    initialImages: input.images,
                    onItemsAdded: { newItems in
                        pantryStore.addItems(newItems)
                    }
                )
            }
            .sheet(item: $selectedItem) { item in
                ProductDetailView(item: item, startUnitIndex: 0, onSave: { updated in
                    pantryStore.updateItem(updated)
                })
            }
            .sheet(item: $selectedUnitItem) { item in
                ProductDetailView(item: item, startUnitIndex: 1, onSave: { updated in
                    pantryStore.updateItem(updated)
                })
            }
            .newFolderAlert(isPresented: $showNewFolderAlert) { name in
                customCategories.append(name)
            }
            .alert("Clear all items?", isPresented: $showClearPantryAlert) {
                Button("Cancel", role: .cancel) { }
                Button("Clear all", role: .destructive) {
                    pantryStore.clearAll()
                }
            } message: {
                Text("This will remove all items from your pantry. This cannot be undone.")
            }
        .onAppear {
            recomputeCategories()
            if !pantryStore.items.isEmpty && expandedCategories.isEmpty {
                let keys = Set(cachedCategorisedItems.map(\.key))
                if !keys.isEmpty { expandedCategories = keys }
            }
        }
        .onChange(of: pantryStore.items.count) { _, _ in
            recomputeCategories()
            if !pantryStore.items.isEmpty {
                expandedCategories = allCategoryKeys
            }
        }
        .onChange(of: searchText) { _, _ in
            recomputeCategories()
        }
    }

    // MARK: - Settings + Search Bar
    private func syncErrorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.phOrange)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text("Pantry changes may not be saved")
                    .font(.phCaptionMed)
                    .foregroundStyle(Color.phTextPrimary)
                Text(message)
                    .font(.phMicro)
                    .foregroundStyle(Color.phTextSecond)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            Button {
                pantryStore.dismissSyncError()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.phTextSecond)
                    .frame(width: 28, height: 28)
                    .background(Color.phBorder.opacity(0.45))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss pantry save warning")
        }
        .padding(12)
        .background(Color.phOrange.opacity(0.12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.phOrange.opacity(0.28), lineWidth: 1)
        )
        .cornerRadius(12)
        .padding(.horizontal, Theme.padding)
        .padding(.bottom, 10)
    }

    private var settingsAndSearchBar: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    showSettings = true
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.phGreen)
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color.phTextHint)
                    .font(.system(size: 14))
                TextField("Search pantry items...", text: $searchText)
                    .font(.phBody)
                    .foregroundStyle(Color.phTextPrimary)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.phTextHint)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.phCard)
            .cornerRadius(Theme.cornerRadius)
        }
        .padding(.horizontal, Theme.padding)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    // MARK: - Floating Add Button
    private var addButton: some View {
        Button {
            showAddSheet = true
        } label: {
            ZStack {
                Circle()
                    .fill(Color.phGreen)
                    .frame(width: 56, height: 56)
                    .shadow(color: Color.phGreen.opacity(0.4), radius: 8, x: 0, y: 4)
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .padding(.trailing, 20)
        .padding(.bottom, 20)
    }

    // MARK: - Expand / Collapse All
    private var allCategoryKeys: Set<String> {
        Set(cachedCategorisedItems.map(\.key))
    }

    private var isAllExpanded: Bool {
        !allCategoryKeys.isEmpty && allCategoryKeys.allSatisfy { expandedCategories.contains($0) }
    }

    private var expandCollapseBar: some View {
        HStack {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    if isAllExpanded {
                        expandedCategories = []
                    } else {
                        expandedCategories = allCategoryKeys
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isAllExpanded ? "chevron.down.circle" : "chevron.right.circle")
                        .font(.system(size: 14))
                    Text(isAllExpanded ? "Collapse All" : "Expand All")
                        .font(.phCaptionMed)
                }
                .foregroundStyle(Color.phGreen)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.padding)
        .padding(.bottom, 8)
    }

    // MARK: - Category List (accordion)
    private var categoryList: some View {
        VStack(spacing: 6) {
            ForEach(cachedCategorisedItems, id: \.key) { section in
                categoryAccordion(title: section.key, sectionItems: section.items)
            }
        }
        .padding(.top, 8)
        .alert("Rename Category", isPresented: $showRenameAlert) {
            TextField("Category name", text: $renameText)
            Button("Save") {
                guard let old = renamingCategory,
                      !renameText.trimmingCharacters(in: .whitespaces).isEmpty,
                      let idx = customCategories.firstIndex(of: old) else { return }
                customCategories[idx] = renameText
                renameText = ""
                renamingCategory = nil
            }
            Button("Cancel", role: .cancel) { renameText = ""; renamingCategory = nil }
        } message: {
            Text("Enter a new name for this category")
        }
    }

    private func isCustomCategory(_ title: String) -> Bool {
        customCategories.contains(title)
    }

    private func isExpanded(_ key: String) -> Bool {
        expandedCategories.contains(key)
    }

    private func toggleExpanded(_ key: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            if expandedCategories.contains(key) {
                expandedCategories.remove(key)
            } else {
                expandedCategories.insert(key)
            }
        }
    }

    @ViewBuilder
    private func categoryAccordion(title: String, sectionItems: [PantryItem]) -> some View {
        let expanded = isExpanded(title)
        let isCustom = isCustomCategory(title)
        let cat = ItemCategory.allCases.first(where: { $0.rawValue == title })

        VStack(spacing: 0) {
            // MARK: Header row
            Button { toggleExpanded(title) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill((cat?.color ?? Color.phGreen).opacity(0.12))
                            .frame(width: 32, height: 32)
                        Image(systemName: cat?.icon ?? "folder.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(cat?.color ?? Color.phGreen)
                    }

                    Text(title)
                        .font(.phHeadline)
                        .foregroundStyle(Color.phTextPrimary)

                    Text("\(sectionItems.count)")
                        .font(.phMicro)
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(cat?.color ?? Color.phGreen)
                        .clipShape(Circle())

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.phTextHint)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .animation(.spring(response: 0.3), value: expanded)
                }
                .padding(.horizontal, Theme.padding)
                .padding(.vertical, 12)
                .background(Color.phCard)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .if(isCustom) { view in
                view.contextMenu {
                    Button {
                        renamingCategory = title
                        renameText = title
                        showRenameAlert = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        withAnimation {
                            customCategories.removeAll { $0 == title }
                        }
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }

            // MARK: Expanded product rows
            if expanded {
                if sectionItems.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle.dashed")
                            .foregroundStyle(Color.phTextHint)
                        Text("No items yet — tap + to add")
                            .font(.phCaption)
                            .foregroundStyle(Color.phTextHint)
                    }
                    .padding(.horizontal, Theme.padding)
                    .padding(.vertical, 12)
                } else {
                    VStack(spacing: 1) {
                        ForEach(sectionItems) { item in
                            productRow(item: item)
                        }
                    }
                }
            }
        }
        .background(Color.phCard)
        .cornerRadius(Theme.cardCornerRadius)
        .shadow(color: Theme.cardShadow, radius: 3, x: 0, y: 1)
        .padding(.horizontal, Theme.padding)
    }

    // MARK: - Product Row (inside accordion)
    @ViewBuilder
    private func productRow(item: PantryItem) -> some View {
        Button {
            selectedItem = item
        } label: {
            HStack(spacing: 12) {
                ProductPackageView(item: item, size: 44, showFillOverlay: false, isImageLoading: pantryStore.imageLoadingIds.contains(item.id))

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name)
                        .font(.phBodyMed)
                        .foregroundStyle(Color.phTextPrimary)
                        .lineLimit(1)

                    Text(item.brand)
                        .font(.phCaption)
                        .foregroundStyle(Color.phTextSecond)
                        .lineLimit(1)

                    // Mini fullness bar
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.phBorder)
                                .frame(height: 5)
                            RoundedRectangle(cornerRadius: 3)
                                .fill(item.category.color)
                                .frame(width: geo.size.width * item.primaryUnit.fullness, height: 5)
                        }
                    }
                    .frame(height: 5)
                    .frame(maxWidth: 100)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    // Multi-unit badge
                    if item.totalUnits > 1 {
                        Text("\(item.totalUnits)x")
                            .font(.phMicro)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.phGreen)
                            .cornerRadius(6)
                    }

                    // Expiry badge
                    if let expiry = item.expiryDate {
                        let days = Calendar.current.dateComponents([.day], from: .now, to: expiry).day ?? 999
                        if days <= 5 {
                            Text(days <= 0 ? "Expired" : "\(days)d left")
                                .font(.phMicro)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(days <= 2 ? Color.phRed : Color.phOrange)
                                .cornerRadius(6)
                        }
                    }

                    Text(item.primaryUnit.fullness.fullnessBandLabel)
                        .font(.phMicro)
                        .foregroundStyle(Color.phTextSecond)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.phTextHint)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, 10)
            .background(Color.phCard)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Empty State
    private var emptyState: some View {
        VStack(spacing: 20) {
            Spacer().frame(height: 40)
            Image(systemName: "tray")
                .font(.system(size: 64))
                .foregroundStyle(Color.phGreenMid)
            Text("Scan your pantry to get started")
                .font(.phTitle2)
                .foregroundStyle(Color.phTextPrimary)
            Text("Tap the + button to add items by taking photos of your fridge, pantry, or shelves.")
                .font(.phBody)
                .foregroundStyle(Color.phTextSecond)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button {
                showAddSheet = true
            } label: {
                Label("Add Items", systemImage: "plus")
                    .font(.phBodyMed)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                    .background(Color.phGreen)
                    .cornerRadius(Theme.cornerRadius)
            }
        }
    }
}


private struct ImageCaptureInput: Identifiable {
    let id = UUID()
    let source: ImageCaptureView.Source
    let images: [UIImage]
}

private enum PickerKind: Identifiable {
    case camera
    case gallery
    var id: Self { self }
}

#Preview {
    HomeView(showSettings: .constant(false))
        .environment(PantryStore.preview())
}
