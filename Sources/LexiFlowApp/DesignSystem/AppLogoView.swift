import SwiftUI
import AppKit

/// 应用 Logo 资源加载（Resources/AppLogo.png 由用户提供的品牌图生成）。
enum AppLogoImage {
    static let shared: NSImage? = {
        if let url = Bundle.main.url(forResource: "AppLogo", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return nil
    }()
}

/// 应用内统一品牌 Logo 视图：真实品牌图 + 圆角裁切；资源缺失时回退旧占位图标。
struct AppLogoView: View {
    var size: CGFloat = 28

    var body: some View {
        Group {
            if let image = AppLogoImage.shared {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .fill(LFColor.brandGradient)
                    Image(systemName: "character.book.closed.fill")
                        .font(.system(size: size * 0.46, weight: .semibold))
                        .foregroundStyle(LFColor.textOnAccent)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .accessibilityHidden(true)
    }
}
