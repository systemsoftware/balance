import SwiftUI
struct ToolbarDivider: View {
    var body: some View {
        VStack {
            Capsule()
                .fill(.primary)
                .frame(width: 1, height: 22)
                .padding(.horizontal, 3)
        }
    }
}
