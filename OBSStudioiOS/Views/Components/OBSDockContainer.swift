import SwiftUI

/// Authentic OBS Studio Yami dock panel with header strip, dark inner well, and optional bottom toolbar.
struct OBSDockContainer<Content: View, Footer: View>: View {
    let title: String
    let content: Content
    let footer: Footer

    init(
        title: String,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        self.title = title
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        VStack(spacing: 0) {
            // OBS Dock Title Bar
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(OBSYami.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(OBSYami.bgDockHeader)
            .overlay(
                Rectangle()
                    .frame(height: 1)
                    .foregroundColor(OBSYami.border),
                alignment: .bottom
            )

            // Dock Body
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(OBSYami.bgBase)

            // Optional Bottom Toolbar
            footer
        }
        .background(OBSYami.bgBase)
        .overlay(
            RoundedRectangle(cornerRadius: OBSYami.radiusMedium)
                .stroke(OBSYami.border, lineWidth: 1)
        )
        .cornerRadius(OBSYami.radiusMedium)
    }
}

extension OBSDockContainer where Footer == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
        self.footer = EmptyView()
    }
}
