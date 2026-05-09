import SwiftUI

struct ScanResultsView: View {
    @State var results: [ScanResult]
    @Binding var isPresented: Bool
    var onConfirm: ([PantryItem]) -> Void

    @State private var editingResult: ScanResult? = nil
    @State private var filterThreshold: Double = 0.0
    @State private var showFilterSheet = false
    @State private var hasSetInitialSelection = false

    private var filteredResults: [ScanResult] {
        results.filter { $0.confidence >= filterThreshold }
              .sorted { $0.confidence > $1.confidence }
    }

    private var highConfidenceResults: [ScanResult] {
        filteredResults.filter { $0.confidence >= 0.8 }
    }

    private var mediumConfidenceResults: [ScanResult] {
        filteredResults.filter { $0.confidence >= 0.5 && $0.confidence < 0.8 }
    }

    private var lowConfidenceResults: [ScanResult] {
        filteredResults.filter { $0.confidence < 0.5 }
    }

    private var selectedCount: Int {
        filteredResults.filter { $0.isSelected }.count
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.phBackground.ignoresSafeArea()
                VStack(spacing: 0) {
                    selectAllBar
                    resultList
                    confirmBar
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        isPresented = false
                    } label: {
                        Image(systemName: "chevron.left")
                        Text("Retake")
                    }
                    .font(.phCaptionMed)
                    .foregroundStyle(Color.phTextSecond)
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text("We found these items")
                            .font(.phHeadline)
                            .foregroundStyle(Color.phTextPrimary)
                        Text("Review before adding")
                            .font(.phMicro)
                            .foregroundStyle(Color.phTextSecond)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showFilterSheet = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15))
                            .foregroundStyle(Color.phGreen)
                    }
                }
            }
            .sheet(item: $editingResult) { result in
                ProductEditView(result: result, onSave: { updated in
                    if let idx = results.firstIndex(where: { $0.id == updated.id }) {
                        results[idx] = updated
                    }
                })
                .presentationDetents([.medium])
            }
            .sheet(isPresented: $showFilterSheet) {
                ConfidenceFilterSheet(threshold: $filterThreshold, isPresented: $showFilterSheet)
                    .presentationDetents([.height(300)])
            }
            .onAppear {
                if !hasSetInitialSelection {
                    hasSetInitialSelection = true
                    for i in results.indices {
                        results[i].isSelected = results[i].confidence >= 0.8
                    }
                }
            }
        }
    }

    // MARK: - Select All Bar
    private var selectAllBar: some View {
        HStack(spacing: 12) {
            Button {
                let allSelected = filteredResults.allSatisfy { $0.isSelected }
                for i in results.indices {
                    results[i].isSelected = !allSelected
                }
            } label: {
                HStack(spacing: 8) {
                    let allSel = filteredResults.allSatisfy { $0.isSelected }
                    Image(systemName: allSel ? "checkmark.square.fill" : "square")
                        .font(.system(size: 18))
                        .foregroundStyle(allSel ? Color.phGreen : Color.phTextHint)
                    Text("Select All")
                        .font(.phCaptionMed)
                        .foregroundStyle(Color.phTextPrimary)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Text("\(selectedCount) selected")
                .font(.phCaption)
                .foregroundStyle(Color.phTextSecond)
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, 10)
        .background(Color.phBackground)
    }

    // MARK: - Result List (grouped by confidence)
    private var resultList: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 16) {
                if !highConfidenceResults.isEmpty {
                    confidenceSection(header: "High Confidence", results: highConfidenceResults, color: .phGreen)
                }
                if !mediumConfidenceResults.isEmpty {
                    confidenceSection(header: "Medium Confidence", results: mediumConfidenceResults, color: .phOrange)
                }
                if !lowConfidenceResults.isEmpty {
                    confidenceSection(header: "Low Confidence", results: lowConfidenceResults, color: .phRed)
                }
            }
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, 12)
        }
    }

    @ViewBuilder
    private func confidenceSection(header: String, results: [ScanResult], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(header)
                    .font(.phCaptionMed)
                    .foregroundStyle(color)
                Text("(\(results.count) items)")
                    .font(.phMicro)
                    .foregroundStyle(Color.phTextSecond)
            }
            .padding(.horizontal, 4)

            ForEach(Array(results.enumerated()), id: \.element.id) { idx, result in
                scanResultRow(result: result, rank: filteredResults.firstIndex(where: { $0.id == result.id }).map { $0 + 1 } ?? idx + 1)
            }
        }
    }

    @ViewBuilder
    private func scanResultRow(result: ScanResult, rank: Int) -> some View {
        HStack(spacing: 12) {
            // Checkbox
            Button {
                if let idx = results.firstIndex(where: { $0.id == result.id }) {
                    results[idx].isSelected.toggle()
                }
            } label: {
                Image(systemName: result.isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(result.isSelected ? Color.phGreen : Color.phBorder)
            }
            .buttonStyle(.plain)

            // Product package artwork + rank badge
            ZStack(alignment: .bottomTrailing) {
                ProductPackageView(item: result.asDisplayItem, size: 52, showFillOverlay: false)
                Text("#\(rank)")
                    .font(.phMicro)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(result.confidence.confidenceColor)
                    .cornerRadius(4)
                    .offset(x: 4, y: 4)
            }

            // Info
            VStack(alignment: .leading, spacing: 4) {
                Text(result.productName)
                    .font(.phHeadline)
                    .foregroundStyle(Color.phTextPrimary)
                Text(result.brand)
                    .font(.phCaption)
                    .foregroundStyle(Color.phTextSecond)

                // Confidence band — qualitative, not a fake percentage.
                // The grouping section header carries High/Medium/Low; this row
                // shows a colored chip so the row stands on its own.
                HStack(spacing: 6) {
                    Circle()
                        .fill(result.confidence.confidenceColor)
                        .frame(width: 7, height: 7)
                    Text(result.confidence.confidenceBandLabel)
                        .font(.phMicro)
                        .foregroundStyle(Color.phTextSecond)
                    Spacer()
                }

                // Possible-duplicate advisory. Non-destructive: both items
                // remain selectable. The user decides whether to keep both,
                // deselect one, or edit either.
                if let dupeOf = result.potentialDuplicateOfName {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.phOrange)
                        Text("Possible duplicate of \"\(dupeOf)\" — review before adding")
                            .font(.phMicro)
                            .foregroundStyle(Color.phOrange)
                            .lineLimit(2)
                    }
                }
            }

            // Edit button
            Button {
                editingResult = result
            } label: {
                Image(systemName: "pencil.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.phTextHint)
            }
            .buttonStyle(.plain)
        }
        .padding(Theme.smallPad)
        .background(result.isSelected ? Color.phGreenLight : Color.phCard)
        .cornerRadius(Theme.cardCornerRadius)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardCornerRadius)
                .strokeBorder(result.isSelected ? Color.phGreen.opacity(0.3) : Color.clear, lineWidth: 1.5)
        )
    }

    // MARK: - Confirm Bar
    private var confirmBar: some View {
        VStack(spacing: 0) {
            Divider()
            // Honest framing: scan is assisted detection, not full capture.
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.phTextHint)
                Text("Missing something? Add it manually or scan another angle.")
                    .font(.phMicro)
                    .foregroundStyle(Color.phTextHint)
                Spacer()
            }
            .padding(.horizontal, Theme.padding)
            .padding(.top, 10)
            .padding(.bottom, 6)
            HStack(spacing: 12) {
                Button {
                    isPresented = false
                } label: {
                    Text("Discard")
                        .font(.phBodyMed)
                        .foregroundStyle(Color.phTextSecond)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.phBorder.opacity(0.5))
                        .cornerRadius(Theme.cornerRadius)
                }

                Button {
                    let selected = filteredResults.filter { $0.isSelected }
                    let items = selected.map { result in
                        PantryItem(
                            name: result.productName,
                            brand: result.brand,
                            category: result.category,
                            location: result.location,
                            units: [PantryUnit(fullness: result.fullness, isOpened: false)],
                            expiryDate: nil,
                            emojiRepresentation: result.emojiRepresentation,
                            silhouetteSymbol: "cube.fill"
                        )
                    }
                    isPresented = false
                    onConfirm(items)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill")
                        Text("Add \(selectedCount) Item\(selectedCount == 1 ? "" : "s")")
                    }
                    .font(.phBodyMed)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(selectedCount > 0 ? Color.phGreen : Color.phGreenMid)
                    .cornerRadius(Theme.cornerRadius)
                }
                .disabled(selectedCount == 0)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, 14)
            .padding(.bottom, 20)
            .background(Color.phCard)
        }
    }
}

// MARK: - Confidence Filter Sheet
struct ConfidenceFilterSheet: View {
    @Binding var threshold: Double
    @Binding var isPresented: Bool

    var body: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.phBorder)
                .frame(width: 40, height: 5)
                .padding(.top, 12)
                .padding(.bottom, 20)

            Text("Filter by Confidence")
                .font(.phTitle2)
                .foregroundStyle(Color.phTextPrimary)
                .padding(.bottom, 20)

            VStack(spacing: 12) {
                HStack {
                    Text("Minimum confidence:")
                        .font(.phBody)
                        .foregroundStyle(Color.phTextPrimary)
                    Spacer()
                    Text(threshold.confidenceBandLabel)
                        .font(.phHeadline)
                        .foregroundStyle(threshold.confidenceColor)
                }
                Slider(value: $threshold, in: 0...1, step: 0.05)
                    .tint(threshold.confidenceColor)
                HStack {
                    Text("Show all").font(.phMicro).foregroundStyle(Color.phTextHint)
                    Spacer()
                    Text("High only").font(.phMicro).foregroundStyle(Color.phTextHint)
                }
            }
            .padding(.horizontal, Theme.padding)

            Button {
                isPresented = false
            } label: {
                Text("Apply")
                    .font(.phBodyMed)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.phGreen)
                    .cornerRadius(Theme.cornerRadius)
                    .padding(.horizontal, Theme.padding)
            }
            .padding(.top, 20)
            Spacer()
        }
        .background(Color.phBackground)
    }
}

#Preview {
    ScanResultsView(
        results: ScanResult.mockScanResults,
        isPresented: .constant(true),
        onConfirm: { _ in }
    )
}
