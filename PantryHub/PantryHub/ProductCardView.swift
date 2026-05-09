import SwiftUI

struct ProductCardView: View {
    @Environment(PantryStore.self) private var pantryStore
    let item: PantryItem
    var onTap: () -> Void = {}
    var onUnitBadgeTap: (() -> Void)? = nil

    private var daysUntilExpiry: Int? {
        guard let expiry = item.expiryDate else { return nil }
        return Calendar.current.dateComponents([.day], from: .now, to: expiry).day
    }

    private var expiryBadgeColor: Color {
        guard let days = daysUntilExpiry else { return .clear }
        if days <= 2 { return .phRed }
        if days <= 5 { return .phOrange }
        return .clear
    }

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 8) {
                    // Retail-style product package artwork
                    ProductPackageView(item: item, size: 76, showFillOverlay: true, isImageLoading: pantryStore.imageLoadingIds.contains(item.id))

                    // Name
                    Text(item.name)
                        .font(.phCaptionMed)
                        .foregroundStyle(Color.phTextPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)

                    // Fullness indicator
                    HStack(spacing: 4) {
                        Image(systemName: "drop.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(item.category.color)
                        Text(item.primaryUnit.fullness.fullnessBandLabel)
                            .font(.phMicro)
                            .foregroundStyle(Color.phTextSecond)
                    }
                }
                .padding(10)
                .frame(width: Theme.productCardWidth, height: Theme.productCardHeight)
                .phCard()

                // Multi-unit earmark badge
                if item.totalUnits > 1 {
                    Button {
                        onUnitBadgeTap?()
                    } label: {
                        ZStack {
                            // Earmark shape
                            EarmarkShape()
                                .fill(Color.phGreen)
                                .frame(width: 34, height: 28)
                            Text("\(item.totalUnits)x")
                                .font(.phMicro)
                                .foregroundStyle(.white)
                                .offset(x: 3, y: -2)
                        }
                    }
                    .buttonStyle(.plain)
                    .offset(x: 2, y: -2)
                }

                // Expiry warning badge (top-left when multi-unit badge occupies top-right)
                if let days = daysUntilExpiry, days <= 5 {
                    VStack {
                        HStack {
                            HStack(spacing: 2) {
                                Image(systemName: "exclamationmark")
                                    .font(.system(size: 8, weight: .black))
                                Text(days <= 0 ? "Exp!" : "\(days)d")
                                    .font(.phMicro)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(expiryBadgeColor)
                            .cornerRadius(6)
                            if item.totalUnits <= 1 { Spacer() }
                        }
                        Spacer()
                    }
                    .padding(4)
                }
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }
}

// MARK: - Earmark shape (top-right folded corner)
struct EarmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + 6, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

#Preview {
    HStack(spacing: 12) {
        ProductCardView(item: PantryItem.mockItems[0])
        ProductCardView(item: PantryItem.mockItems[1])
        ProductCardView(item: PantryItem.mockItems[3])
    }
    .padding()
    .background(Color.phBackground)
    .environment(PantryStore.preview())
}
