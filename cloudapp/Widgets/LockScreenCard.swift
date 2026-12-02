import SwiftUI
import WidgetKit

/// The frosted card behind the rectangular Lock Screen widgets.
///
/// iOS draws every Lock Screen widget in the Lock Screen's own color and doesn't let apps fill
/// them with a color of their own, so the light-blue Home Screen card can't appear here. This
/// uses the same system material as the round Quick Capture button, which turns the widget
/// from loose text into a card that takes the clock's color.
enum LockScreenCardMetrics {
    static let cornerRadius: CGFloat = 16
    /// How far a card's first line may shrink before it's cut off with "…".
    static let headerScale: CGFloat = 0.75
    static let horizontalPadding: CGFloat = 10
    static let verticalPadding: CGFloat = 5
}

extension View {
    func lockScreenCard() -> some View {
        padding(.horizontal, LockScreenCardMetrics.horizontalPadding)
            .padding(.vertical, LockScreenCardMetrics.verticalPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background {
                AccessoryWidgetBackground()
                    .clipShape(RoundedRectangle(cornerRadius: LockScreenCardMetrics.cornerRadius, style: .continuous))
            }
    }
}
