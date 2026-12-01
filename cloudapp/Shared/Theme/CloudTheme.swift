import SwiftUI

enum CloudTheme {
    // MARK: - Colors

    // The Mac panels are always light. On iPhone the surface, text and border colors
    // switch with the system's light or dark appearance.
    static let primaryBlue = Color(red: 0.31, green: 0.76, blue: 0.97)       // #4FC3F7
    static let accentBlue = adaptive(light: 0x0288D1, dark: 0x4FB6F0)
    static let deepBlue = Color(red: 0.10, green: 0.14, blue: 0.49)          // #1A237E
    static let inkDark = adaptive(light: 0x121826, dark: 0xEEF3FA)
    static let skyBackground = adaptive(light: 0xE0F0FF, dark: 0x0B1220)
    static let cloudWhite = adaptive(light: 0xF8FAFF, dark: 0x172033)
    static let surfaceBlue = adaptive(light: 0xEDF5FF, dark: 0x1C2740)
    static let borderBlue = adaptive(light: 0xC7E1F7, dark: 0x2F4163)
    static let mutedText = adaptive(light: 0x4D5C75, dark: 0xA3B3CB)
    static let checkGreen = Color(red: 0.30, green: 0.78, blue: 0.55)        // #4DC78C
    static let dangerRed = adaptive(light: 0xED5C5C, dark: 0xFF7B7B)

    /// A color that follows the system appearance on iPhone and stays light on the Mac.
    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        #if canImport(UIKit)
        return Color(UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
        #else
        return Color(
            red: Double((light >> 16) & 0xFF) / 255,
            green: Double((light >> 8) & 0xFF) / 255,
            blue: Double(light & 0xFF) / 255
        )
        #endif
    }

    // MARK: - Text Colors

    static let textPrimary = inkDark
    static let textSecondary = mutedText
    static let textOnAccent = Color.white

    // MARK: - Gradient

    static let gradient = LinearGradient(
        colors: [primaryBlue, accentBlue],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let subtleGradient = LinearGradient(
        colors: [skyBackground, cloudWhite],
        startPoint: .top,
        endPoint: .bottom
    )

    // MARK: - Dimensions

    static let panelWidth: CGFloat = 700
    static let panelHeight: CGFloat = 400
    static let cornerRadius: CGFloat = 16
    static let smallCorner: CGFloat = 10
    static let spacing: CGFloat = 12
    static let padding: CGFloat = 16

    // MARK: - Shadows

    static let panelShadow = Color.black.opacity(0.15)
    static let cardShadow = Color(red: 0.31, green: 0.76, blue: 0.97).opacity(0.15)

    // MARK: - Animation

    static let springAnimation = Animation.spring(response: 0.35, dampingFraction: 0.82)
    static let quickAnimation = Animation.easeOut(duration: 0.2)
}

// MARK: - View Modifiers

struct CloudCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(CloudTheme.cloudWhite)
            .clipShape(RoundedRectangle(cornerRadius: CloudTheme.smallCorner))
            .shadow(color: CloudTheme.cardShadow, radius: 4, x: 0, y: 2)
    }
}

extension View {
    func cloudCard() -> some View {
        modifier(CloudCardModifier())
    }
}

#if canImport(UIKit)
import UIKit

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}
#endif
