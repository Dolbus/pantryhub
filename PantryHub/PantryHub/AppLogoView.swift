import SwiftUI

struct AppLogoView: View {
    var size: CGFloat = 36

    var body: some View {
        Image("AppLogo")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
    }
}

#Preview {
    AppLogoView()
}
