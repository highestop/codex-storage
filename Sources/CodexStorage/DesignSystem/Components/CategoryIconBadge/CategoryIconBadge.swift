import SwiftUI

/// System Settings–inspired rounded square category icon badge with a vibrant system-colored
/// squircle and crisp white SF Symbol, tying each category directly to its `StorageBar` segment.
struct CategoryIconBadge: View {
    let visual: CategoryVisual
    var isMuted: Bool = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: StorageTheme.Radius.iconBadge, style: .continuous)
                .fill(
                    isMuted
                        ? AnyShapeStyle(Color.secondary.opacity(0.18))
                        : AnyShapeStyle(visual.color.gradient)
                )
            Image(systemName: visual.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isMuted ? Color.secondary : Color.white)
        }
        .frame(width: 22, height: 22)
        .shadow(color: isMuted ? .clear : visual.color.opacity(0.22), radius: 2, y: 1)
        .accessibilityHidden(true)
    }
}
