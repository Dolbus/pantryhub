import SwiftUI

// MARK: - Main Router View
/// Renders a retail-style product package artwork in SwiftUI for any PantryItem.
/// No external assets needed — all drawn with shapes, gradients and text.
struct ProductPackageView: View {
    let item: PantryItem
    var size: CGFloat = 76
    var showFillOverlay: Bool = true
    var isImageLoading: Bool = false

    var body: some View {
        ZStack {
            packageDesign
            if isImageLoading {
                Color.black.opacity(0.3)
                    .frame(width: size, height: size)
                ProgressView()
                    .tint(.white)
            }
            if showFillOverlay {
                fillOverlay
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.16))
        .shadow(color: Color.black.opacity(0.10), radius: 3, x: 0, y: 2)
    }

    @ViewBuilder
    private var packageDesign: some View {
        if let urlString = item.imageUrl,
           !urlString.contains("picsum.photos"),
           let url = URL(string: urlString) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                case .failure:
                    fallbackPackageDesign
                case .empty:
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                @unknown default:
                    fallbackPackageDesign
                }
            }
            .frame(width: size, height: size)
        } else {
            fallbackPackageDesign
        }
    }

    @ViewBuilder
    private var fallbackPackageDesign: some View {
        let name = item.name.lowercased()
        switch true {
        case name.contains("milk"):
            MilkCartonPackage(size: size)
        case name.contains("yogurt"):
            GreekYogurtPackage(size: size)
        case name.contains("orange juice"):
            TropicanaOJPackage(size: size)
        case name.contains("cheddar") || name.contains("cheese"):
            TillamookCheesePackage(size: size)
        case name.contains("butter"):
            KerrygoldButterPackage(size: size)
        case name.contains("chicken"):
            PerdueChickenPackage(size: size)
        case name.contains("ground beef") || (name.contains("beef") && !name.contains("stew")):
            GroundBeefPackage(size: size)
        case name.contains("salmon"):
            WildSalmonPackage(size: size)
        case name.contains("bread"):
            SourdoughBreadPackage(size: size)
        case name.contains("pasta") || name.contains("leftover"):
            LeftoverContainerPackage(size: size)
        case name.contains("salad dressing") || name.contains("dressing"):
            SaladDressingPackage(size: size)
        case name.contains("condiment") || name.contains("sauce"):
            CondimentPackage(size: size)
        default:
            DefaultProductPackage(item: item, size: size)
        }
    }

    private var fillOverlay: some View {
        GeometryReader { geo in
            let fillHeight = geo.size.height * item.primaryUnit.fullness
            VStack(spacing: 0) {
                Spacer()
                Rectangle()
                    .fill(item.category.color.opacity(0.22))
                    .frame(height: fillHeight)
            }
        }
    }
}

// MARK: - 1. Organic Valley Whole Milk Carton
struct MilkCartonPackage: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            // White carton body
            Rectangle().fill(Color.white)

            VStack(spacing: 0) {
                // Green header band — Organic Valley green
                Rectangle()
                    .fill(Color(hex: "#2D6A27"))
                    .frame(height: size * 0.30)
                    .overlay(
                        VStack(spacing: 1) {
                            Text("ORGANIC")
                                .font(.system(size: size * 0.10, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                                .kerning(0.5)
                            Text("VALLEY")
                                .font(.system(size: size * 0.09, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                                .kerning(1)
                        }
                    )

                Spacer()

                // Product name area
                VStack(spacing: 2) {
                    Text("WHOLE")
                        .font(.system(size: size * 0.12, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color(hex: "#1A4F17"))
                    Text("MILK")
                        .font(.system(size: size * 0.16, weight: .black, design: .rounded))
                        .foregroundStyle(Color(hex: "#1A4F17"))
                }
                .padding(.bottom, size * 0.05)

                // Green grass hills at bottom
                ZStack {
                    HillsShape()
                        .fill(Color(hex: "#5CB85C"))
                        .frame(height: size * 0.18)
                    HillsShape()
                        .fill(Color(hex: "#3A7D44"))
                        .frame(height: size * 0.12)
                        .offset(y: size * 0.04)
                }
                .frame(height: size * 0.18)
                .clipped()
            }

            // Milk drop icon center-left
            Circle()
                .fill(Color(hex: "#E3F2FD").opacity(0.6))
                .frame(width: size * 0.14, height: size * 0.14)
                .offset(x: -(size * 0.22), y: size * 0.05)
        }
    }
}

// MARK: - 2. Chobani Greek Yogurt Cup
struct GreekYogurtPackage: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            // White cup
            Rectangle().fill(Color.white)

            VStack(spacing: 0) {
                // Top lid area — light gray
                Rectangle()
                    .fill(Color(hex: "#F0F0F0"))
                    .frame(height: size * 0.10)

                // Brand name area
                VStack(spacing: 1) {
                    Text("chobani")
                        .font(.system(size: size * 0.165, weight: .black, design: .default))
                        .italic()
                        .foregroundStyle(Color(hex: "#1A1A1A"))
                        .padding(.top, size * 0.06)
                    Text("GREEK YOGURT")
                        .font(.system(size: size * 0.085, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(hex: "#555"))
                        .kerning(0.5)
                }

                Spacer()

                // Strawberry / fruit graphic band
                ZStack {
                    Rectangle()
                        .fill(Color(hex: "#C0392B"))
                        .frame(height: size * 0.22)
                    HStack(spacing: size * 0.05) {
                        ForEach(0..<3, id: \.self) { _ in
                            StrawberryShape()
                                .fill(Color(hex: "#E74C3C"))
                                .frame(width: size * 0.10, height: size * 0.14)
                        }
                    }
                    .opacity(0.5)
                    Text("STRAWBERRY")
                        .font(.system(size: size * 0.09, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .opacity(0.9)
                }
            }
        }
    }
}

// MARK: - 3. Tropicana Orange Juice
struct TropicanaOJPackage: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            // Orange gradient background
            LinearGradient(
                colors: [Color(hex: "#FF8C00"), Color(hex: "#FF6000")],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )

            VStack(spacing: 0) {
                // Top white band
                Rectangle()
                    .fill(.white.opacity(0.15))
                    .frame(height: size * 0.08)

                Spacer()

                // Orange circle illustration
                Circle()
                    .fill(Color(hex: "#FFA500").opacity(0.5))
                    .frame(width: size * 0.45, height: size * 0.45)
                    .overlay(
                        OrangeSliceShape()
                            .stroke(Color.white.opacity(0.6), lineWidth: 1)
                    )

                Spacer()

                // Brand text
                VStack(spacing: 1) {
                    Text("TROPICANA")
                        .font(.system(size: size * 0.13, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.2), radius: 1)
                    Text("100% Orange Juice")
                        .font(.system(size: size * 0.085, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                }
                .padding(.bottom, size * 0.08)
            }
        }
    }
}

// MARK: - 4. Tillamook Cheddar Cheese
struct TillamookCheesePackage: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            // Orange/amber cheese color background
            Rectangle().fill(Color(hex: "#E8771E"))

            VStack(spacing: 0) {
                // Dark navy top band
                Rectangle()
                    .fill(Color(hex: "#1B2A4A"))
                    .frame(height: size * 0.28)
                    .overlay(
                        VStack(spacing: 0) {
                            Text("TILLAMOOK")
                                .font(.system(size: size * 0.12, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                                .kerning(0.5)
                            Text("COUNTY CREAMERY")
                                .font(.system(size: size * 0.065, weight: .medium))
                                .foregroundStyle(Color(hex: "#F4C842"))
                        }
                    )

                // Cheese block illustration
                ZStack {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(hex: "#F5A623"))
                        .frame(width: size * 0.55, height: size * 0.25)
                        .shadow(color: .black.opacity(0.2), radius: 2)
                    // Cheese holes
                    HStack(spacing: size * 0.08) {
                        ForEach(0..<2, id: \.self) { _ in
                            Ellipse()
                                .fill(Color(hex: "#D4880F").opacity(0.5))
                                .frame(width: size * 0.06, height: size * 0.04)
                        }
                    }
                }
                .padding(.top, size * 0.05)

                Spacer()

                // Product label
                VStack(spacing: 1) {
                    Text("MEDIUM")
                        .font(.system(size: size * 0.095, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: "#1B2A4A"))
                    Text("CHEDDAR")
                        .font(.system(size: size * 0.13, weight: .black, design: .rounded))
                        .foregroundStyle(Color(hex: "#1B2A4A"))
                }
                .padding(.bottom, size * 0.08)
            }
        }
    }
}

// MARK: - 5. Kerrygold Butter
struct KerrygoldButterPackage: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            // Gold/foil background
            LinearGradient(
                colors: [Color(hex: "#F5C842"), Color(hex: "#E8A820")],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )

            VStack(spacing: 0) {
                // Top dark green stripe
                Rectangle()
                    .fill(Color(hex: "#1B5E20"))
                    .frame(height: size * 0.15)

                Spacer()

                // Shamrock
                Text("☘️")
                    .font(.system(size: size * 0.22))
                    .shadow(color: .black.opacity(0.1), radius: 1)

                // Brand name
                Text("KERRYGOLD")
                    .font(.system(size: size * 0.125, weight: .black, design: .rounded))
                    .foregroundStyle(Color(hex: "#1B2A0A"))
                    .kerning(0.5)

                Text("Pure Irish Butter")
                    .font(.system(size: size * 0.08, weight: .medium, design: .default))
                    .foregroundStyle(Color(hex: "#2D4A0A"))
                    .italic()

                Spacer()

                // Silver foil bottom stripe
                LinearGradient(
                    colors: [Color(hex: "#C0C0C0"), Color(hex: "#E8E8E8"), Color(hex: "#C0C0C0")],
                    startPoint: .leading, endPoint: .trailing
                )
                .frame(height: size * 0.12)
                .overlay(
                    Text("NET WT. 8 OZ (227g)")
                        .font(.system(size: size * 0.06, weight: .medium))
                        .foregroundStyle(Color(hex: "#555"))
                )
            }
        }
    }
}

// MARK: - 6. Perdue Chicken Breast
struct PerdueChickenPackage: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            // Yellow background
            Rectangle().fill(Color(hex: "#FFD600"))

            VStack(spacing: 0) {
                // Red PERDUE banner
                Rectangle()
                    .fill(Color(hex: "#CC0000"))
                    .frame(height: size * 0.26)
                    .overlay(
                        VStack(spacing: 1) {
                            Text("PERDUE®")
                                .font(.system(size: size * 0.145, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                            Text("FARMS")
                                .font(.system(size: size * 0.08, weight: .bold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    )

                // Chicken tray graphic
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(hex: "#F5F0E8"))
                        .frame(width: size * 0.72, height: size * 0.26)

                    // Chicken breast shape
                    ChickenBreastShape()
                        .fill(Color(hex: "#F5CBA7"))
                        .frame(width: size * 0.50, height: size * 0.20)
                }
                .padding(.top, size * 0.06)

                Spacer()

                VStack(spacing: 1) {
                    Text("BONELESS")
                        .font(.system(size: size * 0.085, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: "#CC0000"))
                    Text("CHICKEN BREAST")
                        .font(.system(size: size * 0.085, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: "#1A1A1A"))
                }
                .padding(.bottom, size * 0.07)
            }
        }
    }
}

// MARK: - 7. Ground Beef Tray (supermarket style)
struct GroundBeefPackage: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            // White styrofoam tray
            Rectangle().fill(Color(hex: "#F8F8F8"))

            VStack(spacing: 0) {
                // Clear film / slightly reflective top
                LinearGradient(
                    colors: [Color.white.opacity(0.6), Color.clear],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                .frame(height: size * 0.15)

                // Red meat texture
                ZStack {
                    Rectangle()
                        .fill(Color(hex: "#C0392B"))
                        .frame(height: size * 0.38)

                    // Meat marbling
                    ForEach(0..<6, id: \.self) { i in
                        Capsule()
                            .fill(Color(hex: "#E8E8E8").opacity(0.25))
                            .frame(width: CGFloat.random(in: size*0.05...size*0.18),
                                   height: size * 0.03)
                            .offset(x: CGFloat(i % 3) * size * 0.15 - size * 0.15,
                                    y: CGFloat(i / 3) * size * 0.06 - size * 0.02)
                    }
                }

                // White label
                Rectangle()
                    .fill(.white)
                    .frame(height: size * 0.35)
                    .overlay(
                        VStack(spacing: 2) {
                            Text("GROUND BEEF")
                                .font(.system(size: size * 0.10, weight: .black, design: .rounded))
                                .foregroundStyle(Color(hex: "#1A1A1A"))
                            Text("80% LEAN · 20% FAT")
                                .font(.system(size: size * 0.075, weight: .medium))
                                .foregroundStyle(Color(hex: "#CC0000"))
                            Text("GRASS FED")
                                .font(.system(size: size * 0.075, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(hex: "#2D6A27"))
                                .padding(.horizontal, 4)
                                .background(Color(hex: "#E8F5E9"))
                                .cornerRadius(3)
                        }
                    )
            }
        }
    }
}

// MARK: - 8. Wild Catch Salmon Fillet
struct WildSalmonPackage: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            // Deep ocean blue background
            LinearGradient(
                colors: [Color(hex: "#0D47A1"), Color(hex: "#1565C0"), Color(hex: "#0277BD")],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )

            VStack(spacing: 0) {
                // Silver metallic band
                LinearGradient(
                    colors: [Color(hex: "#90A4AE"), Color(hex: "#CFD8DC"), Color(hex: "#90A4AE")],
                    startPoint: .leading, endPoint: .trailing
                )
                .frame(height: size * 0.12)

                Spacer()

                // Salmon fish illustration
                SalmonFishShape()
                    .fill(Color(hex: "#FF7043").opacity(0.85))
                    .frame(width: size * 0.60, height: size * 0.25)

                Spacer()

                // Brand text
                VStack(spacing: 1) {
                    Text("WILD")
                        .font(.system(size: size * 0.175, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                    Text("CATCH")
                        .font(.system(size: size * 0.12, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: "#90CAF9"))
                    Text("ATLANTIC SALMON")
                        .font(.system(size: size * 0.07, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .padding(.bottom, size * 0.08)

                // Bottom metallic stripe
                LinearGradient(
                    colors: [Color(hex: "#90A4AE"), Color(hex: "#CFD8DC"), Color(hex: "#90A4AE")],
                    startPoint: .leading, endPoint: .trailing
                )
                .frame(height: size * 0.10)
            }
        }
    }
}

// MARK: - 9. Acme Sourdough Bread Bag
struct SourdoughBreadPackage: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            // Kraft brown bag background
            LinearGradient(
                colors: [Color(hex: "#8D6E48"), Color(hex: "#6D4C28")],
                startPoint: .top, endPoint: .bottom
            )

            // Paper texture lines
            VStack(spacing: size * 0.06) {
                ForEach(0..<8, id: \.self) { _ in
                    Rectangle()
                        .fill(Color.white.opacity(0.04))
                        .frame(height: 1)
                }
            }

            VStack(spacing: 0) {
                // White label area
                RoundedRectangle(cornerRadius: 6)
                    .fill(.white)
                    .frame(width: size * 0.82, height: size * 0.55)
                    .overlay(
                        VStack(spacing: 3) {
                            // Wheat stalk icons
                            HStack(spacing: size * 0.04) {
                                ForEach(0..<3, id: \.self) { _ in
                                    WheatStalkShape()
                                        .fill(Color(hex: "#C9972A"))
                                        .frame(width: size * 0.07, height: size * 0.18)
                                }
                            }
                            Text("ACME")
                                .font(.system(size: size * 0.145, weight: .black, design: .serif))
                                .foregroundStyle(Color(hex: "#5D3A10"))
                            Text("BAKERY")
                                .font(.system(size: size * 0.085, weight: .semibold, design: .serif))
                                .foregroundStyle(Color(hex: "#5D3A10"))
                                .kerning(2)
                            Divider().padding(.horizontal, 6)
                            Text("SOURDOUGH")
                                .font(.system(size: size * 0.085, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(hex: "#8D4E1A"))
                        }
                        .padding(4)
                    )
                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                    .padding(.top, size * 0.08)

                Spacer()

                // Bread loaf silhouette at bottom
                BreadLoafShape()
                    .fill(Color(hex: "#C9972A").opacity(0.7))
                    .frame(width: size * 0.80, height: size * 0.16)
                    .padding(.bottom, size * 0.04)
            }
        }
    }
}

// MARK: - 10. Leftover Container (glass tupperware look)
struct LeftoverContainerPackage: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            // Glass container walls
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(hex: "#F0F0F0").opacity(0.85))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color(hex: "#BDBDBD"), lineWidth: 1.5)
                )

            VStack(spacing: 0) {
                // Blue snap-lock lid
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#1565C0"), Color(hex: "#0D47A1")],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    .frame(height: size * 0.22)
                    .overlay(
                        Text("HOMEMADE")
                            .font(.system(size: size * 0.085, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .kerning(0.5)
                    )

                // Pasta inside the container
                ZStack {
                    Color(hex: "#FFF9C4").opacity(0.8)
                    VStack(spacing: size * 0.025) {
                        ForEach(0..<4, id: \.self) { row in
                            HStack(spacing: size * 0.02) {
                                ForEach(0..<3, id: \.self) { _ in
                                    PastaShape()
                                        .fill(Color(hex: "#F4A460").opacity(0.75))
                                        .frame(width: size * 0.16, height: size * 0.07)
                                }
                            }
                            .offset(x: row % 2 == 0 ? 0 : size * 0.04)
                        }
                    }
                    // Tomato sauce dots
                    ForEach(0..<5, id: \.self) { i in
                        Circle()
                            .fill(Color(hex: "#E74C3C").opacity(0.5))
                            .frame(width: size * 0.06, height: size * 0.06)
                            .offset(
                                x: CGFloat(i % 3) * size * 0.18 - size * 0.18,
                                y: CGFloat(i / 3) * size * 0.12 - size * 0.06
                            )
                    }
                }
                .frame(height: size * 0.65)

                // Bottom container strip
                Rectangle()
                    .fill(Color(hex: "#E0E0E0"))
                    .frame(height: size * 0.10)
            }
        }
    }
}

// MARK: - 11. Salad Dressing Bottle
struct SaladDressingPackage: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            // Green bottle
            LinearGradient(
                colors: [Color(hex: "#43A047"), Color(hex: "#2E7D32")],
                startPoint: .leading, endPoint: .trailing
            )

            VStack(spacing: 0) {
                // Bottle cap
                Rectangle()
                    .fill(Color(hex: "#1B5E20"))
                    .frame(height: size * 0.10)

                Spacer()

                // Label
                RoundedRectangle(cornerRadius: 4)
                    .fill(.white)
                    .frame(width: size * 0.78, height: size * 0.48)
                    .overlay(
                        VStack(spacing: 2) {
                            Text("HIDDEN")
                                .font(.system(size: size * 0.10, weight: .black, design: .rounded))
                                .foregroundStyle(Color(hex: "#1B5E20"))
                            Text("VALLEY")
                                .font(.system(size: size * 0.10, weight: .black, design: .rounded))
                                .foregroundStyle(Color(hex: "#1B5E20"))
                            Divider().padding(.horizontal, 6)
                            Text("RANCH")
                                .font(.system(size: size * 0.085, weight: .bold))
                                .foregroundStyle(Color(hex: "#555"))
                        }
                        .padding(4)
                    )
                    .shadow(color: .black.opacity(0.10), radius: 2)

                Spacer()

                // Bottom
                Rectangle()
                    .fill(Color(hex: "#1B5E20"))
                    .frame(height: size * 0.08)
            }
        }
    }
}

// MARK: - 12. Condiment Bottle
struct CondimentPackage: View {
    var size: CGFloat
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "#E53935"), Color(hex: "#B71C1C")],
                startPoint: .top, endPoint: .bottom
            )

            VStack(spacing: 0) {
                // Cap
                Rectangle()
                    .fill(Color(hex: "#7B1FA2"))
                    .frame(height: size * 0.12)

                Spacer()

                RoundedRectangle(cornerRadius: 4)
                    .fill(.white)
                    .frame(width: size * 0.78, height: size * 0.42)
                    .overlay(
                        VStack(spacing: 2) {
                            Text("HEINZ")
                                .font(.system(size: size * 0.155, weight: .black, design: .rounded))
                                .foregroundStyle(Color(hex: "#003087"))
                            Text("TOMATO")
                                .font(.system(size: size * 0.08, weight: .bold))
                                .foregroundStyle(Color(hex: "#E53935"))
                            Text("KETCHUP")
                                .font(.system(size: size * 0.08, weight: .bold))
                                .foregroundStyle(Color(hex: "#E53935"))
                        }
                        .padding(4)
                    )
                    .shadow(color: .black.opacity(0.10), radius: 2)

                Spacer()

                Rectangle()
                    .fill(Color(hex: "#B71C1C"))
                    .frame(height: size * 0.08)
            }
        }
    }
}

// MARK: - Default fallback package
struct DefaultProductPackage: View {
    let item: PantryItem
    var size: CGFloat
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [item.category.color.opacity(0.8), item.category.color],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )

            VStack(spacing: size * 0.04) {
                Spacer()
                Image(systemName: item.category.icon)
                    .font(.system(size: size * 0.30, weight: .medium))
                    .foregroundStyle(.white)

                Text(item.name)
                    .font(.system(size: size * 0.10, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, size * 0.08)

                Text(item.brand)
                    .font(.system(size: size * 0.08, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .padding(.horizontal, size * 0.06)
                Spacer()
            }
        }
    }
}

// MARK: - Custom Shapes

struct HillsShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.maxY))
        p.addCurve(to: CGPoint(x: rect.width * 0.35, y: rect.minY + 4),
                   control1: CGPoint(x: rect.width * 0.10, y: rect.maxY),
                   control2: CGPoint(x: rect.width * 0.20, y: rect.minY))
        p.addCurve(to: CGPoint(x: rect.width * 0.65, y: rect.minY + 8),
                   control1: CGPoint(x: rect.width * 0.50, y: rect.minY + 12),
                   control2: CGPoint(x: rect.width * 0.55, y: rect.minY + 4))
        p.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY + 2),
                   control1: CGPoint(x: rect.width * 0.78, y: rect.minY + 14),
                   control2: CGPoint(x: rect.width * 0.90, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct StrawberryShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addCurve(to: CGPoint(x: rect.minX, y: rect.height * 0.4),
                   control1: CGPoint(x: rect.minX + 2, y: rect.maxY - 4),
                   control2: CGPoint(x: rect.minX, y: rect.height * 0.7))
        p.addCurve(to: CGPoint(x: rect.midX, y: rect.minY),
                   control1: CGPoint(x: rect.minX, y: rect.height * 0.15),
                   control2: CGPoint(x: rect.midX - 4, y: rect.minY))
        p.addCurve(to: CGPoint(x: rect.maxX, y: rect.height * 0.4),
                   control1: CGPoint(x: rect.midX + 4, y: rect.minY),
                   control2: CGPoint(x: rect.maxX, y: rect.height * 0.15))
        p.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY),
                   control1: CGPoint(x: rect.maxX, y: rect.height * 0.7),
                   control2: CGPoint(x: rect.maxX - 2, y: rect.maxY - 4))
        return p
    }
}

struct OrangeSliceShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addEllipse(in: rect)
        let cx = rect.midX; let cy = rect.midY
        for i in 0..<6 {
            let angle = Double(i) * .pi / 3
            p.move(to: CGPoint(x: cx, y: cy))
            p.addLine(to: CGPoint(
                x: cx + cos(angle) * rect.width / 2,
                y: cy + sin(angle) * rect.height / 2
            ))
        }
        return p
    }
}

struct ChickenBreastShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.width * 0.20, y: rect.maxY))
        p.addCurve(to: CGPoint(x: rect.minX, y: rect.midY),
                   control1: CGPoint(x: rect.minX + 4, y: rect.maxY),
                   control2: CGPoint(x: rect.minX, y: rect.height * 0.75))
        p.addCurve(to: CGPoint(x: rect.width * 0.30, y: rect.minY),
                   control1: CGPoint(x: rect.minX, y: rect.height * 0.20),
                   control2: CGPoint(x: rect.width * 0.15, y: rect.minY))
        p.addCurve(to: CGPoint(x: rect.maxX, y: rect.midY),
                   control1: CGPoint(x: rect.width * 0.60, y: rect.minY),
                   control2: CGPoint(x: rect.maxX, y: rect.height * 0.25))
        p.addCurve(to: CGPoint(x: rect.width * 0.75, y: rect.maxY),
                   control1: CGPoint(x: rect.maxX, y: rect.height * 0.75),
                   control2: CGPoint(x: rect.width * 0.85, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct SalmonFishShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        // Body
        p.move(to: CGPoint(x: rect.width * 0.15, y: rect.midY))
        p.addCurve(to: CGPoint(x: rect.width * 0.85, y: rect.midY),
                   control1: CGPoint(x: rect.width * 0.30, y: rect.minY),
                   control2: CGPoint(x: rect.width * 0.70, y: rect.minY))
        p.addCurve(to: CGPoint(x: rect.width * 0.15, y: rect.midY),
                   control1: CGPoint(x: rect.width * 0.70, y: rect.maxY),
                   control2: CGPoint(x: rect.width * 0.30, y: rect.maxY))
        // Tail
        p.move(to: CGPoint(x: rect.width * 0.85, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + 2))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 2))
        p.closeSubpath()
        return p
    }
}

struct WheatStalkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        let grains = 4
        for i in 0..<grains {
            let y = rect.maxY - rect.height * CGFloat(i + 1) / CGFloat(grains + 1)
            let side: CGFloat = i % 2 == 0 ? 1 : -1
            p.move(to: CGPoint(x: rect.midX, y: y))
            p.addCurve(
                to: CGPoint(x: rect.midX + side * rect.width * 0.45, y: y - rect.height * 0.08),
                control1: CGPoint(x: rect.midX + side * rect.width * 0.2, y: y - rect.height * 0.04),
                control2: CGPoint(x: rect.midX + side * rect.width * 0.40, y: y - rect.height * 0.06)
            )
        }
        return p
    }
}

struct BreadLoafShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + 8, y: rect.maxY))
        p.addCurve(to: CGPoint(x: rect.width * 0.20, y: rect.minY),
                   control1: CGPoint(x: rect.minX + 4, y: rect.midY),
                   control2: CGPoint(x: rect.width * 0.10, y: rect.minY))
        p.addCurve(to: CGPoint(x: rect.width * 0.80, y: rect.minY),
                   control1: CGPoint(x: rect.width * 0.45, y: rect.minY - 4),
                   control2: CGPoint(x: rect.width * 0.55, y: rect.minY - 4))
        p.addCurve(to: CGPoint(x: rect.maxX - 8, y: rect.maxY),
                   control1: CGPoint(x: rect.width * 0.90, y: rect.minY),
                   control2: CGPoint(x: rect.maxX - 4, y: rect.midY))
        p.closeSubpath()
        return p
    }
}

struct PastaShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addRoundedRect(in: rect, cornerSize: CGSize(width: rect.height * 0.4, height: rect.height * 0.4))
        let gap: CGFloat = 2
        p.addRoundedRect(
            in: CGRect(x: gap, y: gap, width: rect.width - gap * 2, height: rect.height - gap * 2),
            cornerSize: CGSize(width: (rect.height - gap * 2) * 0.4, height: (rect.height - gap * 2) * 0.4)
        )
        return p
    }
}

// MARK: - Preview
#Preview {
    LazyVGrid(columns: [
        GridItem(.flexible()),
        GridItem(.flexible()),
        GridItem(.flexible()),
        GridItem(.flexible()),
    ], spacing: 12) {
        ForEach(PantryItem.mockItems) { item in
            VStack(spacing: 4) {
                ProductPackageView(item: item, size: 76, showFillOverlay: false)
                Text(item.name)
                    .font(.system(size: 9))
                    .lineLimit(1)
            }
        }
    }
    .padding()
    .background(Color(hex: "#F7F8FA"))
}
