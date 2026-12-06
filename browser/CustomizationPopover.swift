import SwiftUI

struct CustomizationPopover<Selection: View, Content: View>: View {
    var title: String
    var footer: String? = nil
    @ViewBuilder var selection: () -> Selection
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)

                selection()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .padding(16)

            Divider()

            content()

            if let footer {
                Divider()
                Label(footer, systemImage: "hand.draw")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
            }
        }
    }
}

struct CustomizationItemList<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 3, content: content)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

struct CustomizationItemButton: View {
    var title: String
    var icon: String
    var removesItem = false
    var action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 27, height: 27)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))

                Text(title)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 8)

                Image(systemName: removesItem ? "minus.circle" : "plus.circle")
                    .foregroundStyle(removesItem ? Color.red : Color.accentColor)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(minHeight: 42)
            .background(
                Color.primary.opacity(isHovered ? 0.08 : 0),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(removesItem ? "Remove \(title)" : "Add \(title)")
    }
}

struct CustomizationEmptyState: View {
    var title: String
    var icon: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .accessibilityHidden(true)

            Text(title)
                .font(.subheadline)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
    }
}
