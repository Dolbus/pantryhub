import SwiftUI

struct ProductDetailView: View {
    @State var item: PantryItem
    var startUnitIndex: Int
    var onSave: (PantryItem) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var unitIndex: Int = 0
    @State private var editingExpiry = false
    @State private var dragOffset: CGFloat = 0
    @State private var isDragging = false
    @State private var showAllUnits = false

    private var currentUnit: PantryUnit {
        get { item.units[unitIndex] }
    }

    private var fullness: Double {
        item.units[unitIndex].fullness
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.phBackground.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        unitSelector
                        silhouetteCard
                        metadataCards
                        Spacer().frame(height: 20)
                    }
                    .padding(.horizontal, Theme.padding)
                    .padding(.top, 8)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Color.phTextSecond)
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text(item.name).font(.phHeadline).foregroundStyle(Color.phTextPrimary)
                        Text(item.brand).font(.phCaption).foregroundStyle(Color.phTextSecond)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        onSave(item)
                        dismiss()
                    }
                    .font(.phBodyMed)
                    .foregroundStyle(Color.phGreen)
                }
            }
        }
        .onAppear { unitIndex = min(startUnitIndex, item.units.count - 1) }
    }

    // MARK: - Unit Selector
    @ViewBuilder
    private var unitSelector: some View {
        if item.totalUnits > 1 {
            HStack(spacing: 8) {
                ForEach(Array(item.units.enumerated()), id: \.offset) { idx, unit in
                    Button {
                        withAnimation(.spring(response: 0.3)) { unitIndex = idx }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: unit.isOpened ? "lock.open.fill" : "lock.fill")
                                .font(.system(size: 11))
                            Text("Unit \(idx + 1)")
                                .font(.phCaptionMed)
                            Text("· \(unit.fullness.fullnessBandLabel)")
                                .font(.phMicro)
                                .opacity(0.8)
                        }
                        .foregroundStyle(unitIndex == idx ? .white : Color.phTextSecond)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(unitIndex == idx ? Color.phGreen : Color.phBorder)
                        .cornerRadius(Theme.chipCorner)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Silhouette Card (fullness drag)
    private var silhouetteCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Adjust Fullness")
                .font(.phHeadline)
                .foregroundStyle(Color.phTextPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(alignment: .top, spacing: 18) {
                silhouetteVisualizer
                    .frame(width: 140, height: 240)

                VStack(alignment: .leading, spacing: 14) {
                    // Product name + brand on the right
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name)
                            .font(.phTitle2)
                            .foregroundStyle(Color.phTextPrimary)
                        Text(item.brand)
                            .font(.phCaption)
                            .foregroundStyle(Color.phTextSecond)
                    }
                    .padding(.top, 4)

                    // Fullness hint pill
                    Text(fullnessHint)
                        .font(.phCaption)
                        .foregroundStyle(fullnessHintColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(fullnessHintColor.opacity(0.10))
                        .cornerRadius(8)
                }
            }

            // Opened toggle at bottom left of card
            Toggle(isOn: Binding(
                get: { item.units[unitIndex].isOpened },
                set: { newVal in item.units[unitIndex].isOpened = newVal }
            )) {
                Label("Opened", systemImage: "lock.open")
                    .font(.phCaptionMed)
                    .foregroundStyle(Color.phTextPrimary)
            }
            .tint(Color.phGreen)
        }
        .padding(Theme.padding)
        .phCard()
    }

    // MARK: - Silhouette Visualizer
    private var silhouetteVisualizer: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                // Light background container
                RoundedRectangle(cornerRadius: 20)
                    .fill(item.category.color.opacity(0.06))

                // Outer border
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(item.category.color.opacity(0.25), lineWidth: 2)

                // Liquid fill rising from bottom
                let fillHeight = geo.size.height * fullness
                RoundedRectangle(cornerRadius: 20)
                    .fill(
                        LinearGradient(
                            colors: [
                                item.category.color.opacity(0.55),
                                item.category.color.opacity(0.30)
                            ],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .frame(height: fillHeight)
                    .animation(.spring(response: 0.35), value: fullness)

                // Wave surface at the fill line
                if fullness > 0.02 {
                    WaveShape(phase: 0)
                        .fill(item.category.color.opacity(0.18))
                        .frame(height: 22)
                        .offset(y: -(fillHeight - 11))
                        .animation(.spring(response: 0.35), value: fullness)
                }

                // Band label inside the silhouette — replaces false-precision %
                if fullness >= 0.01 {
                    Text(fullness.fullnessBandLabel)
                        .font(.phTitle)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.3), radius: 2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, max(fillHeight * 0.35, 8))
                        .animation(.spring(response: 0.35), value: fullness)
                }

                // Drag hint arrows (visible when there is fill)
                if fullness > 0.15 {
                    VStack(spacing: 4) {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white.opacity(isDragging ? 0 : 0.6))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white.opacity(isDragging ? 0 : 0.6))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }

                // Zero-state placeholder text
                if fullness < 0.01 {
                    VStack(spacing: 6) {
                        Image(systemName: "hand.draw")
                            .font(.system(size: 24))
                            .foregroundStyle(Color.phTextHint.opacity(0.35))
                        Text("Swipe up & down\nto set how full it is")
                            .font(.phCaption)
                            .foregroundStyle(Color.phTextHint.opacity(0.45))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged { value in
                        isDragging = true
                        let delta = -value.translation.height / geo.size.height
                        let newFullness = max(0, min(1, fullness + delta - dragOffset))
                        item.units[unitIndex].fullness = newFullness
                        dragOffset = delta
                    }
                    .onEnded { _ in
                        isDragging = false
                        dragOffset = 0
                        let haptic = UIImpactFeedbackGenerator(style: .light)
                        haptic.impactOccurred()
                    }
            )
        }
    }


    private var fullnessHint: String {
        switch fullness {
        case 0..<0.1: return "Almost empty"
        case 0.1..<0.3: return "Running low"
        case 0.3..<0.6: return "About half full"
        case 0.6..<0.85: return "Mostly full"
        default: return "Full"
        }
    }

    private var fullnessHintColor: Color {
        switch fullness {
        case 0..<0.1: return .phRed
        case 0.1..<0.3: return .phOrange
        default: return .phGreen
        }
    }

    // MARK: - Metadata Cards
    private var metadataCards: some View {
        VStack(spacing: 12) {
            // Expiry date
            expiryCard
            // Category
            categoryBadgeCard
        }
    }

    private var expiryCard: some View {
        HStack {
            ZStack {
                Circle().fill(Color.phOrangeLight).frame(width: 40, height: 40)
                Image(systemName: "calendar.badge.exclamationmark")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.phOrange)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Expiry Date")
                    .font(.phCaptionMed)
                    .foregroundStyle(Color.phTextSecond)
                if let expiry = item.expiryDate {
                    let days = Calendar.current.dateComponents([.day], from: .now, to: expiry).day ?? 0
                    HStack(spacing: 6) {
                        Text(expiry, style: .date)
                            .font(.phHeadline)
                            .foregroundStyle(Color.phTextPrimary)
                        if days <= 5 {
                            Text(days <= 0 ? "Expired!" : "\(days)d left")
                                .font(.phMicro)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(days <= 2 ? Color.phRed : Color.phOrange)
                                .cornerRadius(6)
                        }
                    }
                } else {
                    Text("Not set")
                        .font(.phHeadline)
                        .foregroundStyle(Color.phTextHint)
                }
            }
            Spacer()
            Button {
                editingExpiry = true
            } label: {
                Text("Edit")
                    .font(.phCaptionMed)
                    .foregroundStyle(Color.phGreen)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.phGreenLight)
                    .cornerRadius(8)
            }
        }
        .padding(Theme.padding)
        .phCard()
        .sheet(isPresented: $editingExpiry) {
            ExpiryDatePicker(date: Binding(
                get: { item.expiryDate ?? .now },
                set: { item.expiryDate = $0 }
            ), isPresented: $editingExpiry)
            .presentationDetents([.height(480), .large])
            .presentationDragIndicator(.visible)
        }
    }

    private var categoryBadgeCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(item.category.color.opacity(0.12)).frame(width: 40, height: 40)
                Image(systemName: item.category.icon)
                    .font(.system(size: 18))
                    .foregroundStyle(item.category.color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Category")
                    .font(.phCaptionMed)
                    .foregroundStyle(Color.phTextSecond)
                Text(item.category.rawValue)
                    .font(.phHeadline)
                    .foregroundStyle(Color.phTextPrimary)
            }
            Spacer()
        }
        .padding(Theme.padding)
        .phCard()
    }
}

// MARK: - Wave Shape
struct WaveShape: Shape {
    var phase: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.midY))
        for x in stride(from: 0, to: rect.width, by: 2) {
            let y = rect.midY + sin((x / rect.width * 2 * .pi) + phase) * 4
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: rect.width, y: rect.maxY))
        path.addLine(to: CGPoint(x: 0, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Expiry Date Picker Sheet
struct ExpiryDatePicker: View {
    @Binding var date: Date
    @Binding var isPresented: Bool

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.phBorder)
                    .frame(width: 40, height: 5)
                    .padding(.top, 12)
                    .padding(.bottom, 16)

                Text("Set Expiry Date")
                    .font(.phTitle2)
                    .foregroundStyle(Color.phTextPrimary)
                    .padding(.bottom, 16)

                DatePicker("Expiry Date", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .tint(Color.phGreen)
                    .padding(.horizontal, Theme.padding)

                Button {
                    isPresented = false
                } label: {
                    Text("Confirm")
                        .font(.phBodyMed)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.phGreen)
                        .cornerRadius(Theme.cornerRadius)
                        .padding(.horizontal, Theme.padding)
                }
                .padding(.top, 20)
                .padding(.bottom, 32)
            }
        }
        .background(Color.phBackground)
    }
}

#Preview {
    ProductDetailView(item: PantryItem.mockItems[0], startUnitIndex: 0, onSave: { _ in })
}
