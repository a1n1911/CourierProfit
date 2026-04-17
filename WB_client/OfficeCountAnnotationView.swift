import SwiftUI

struct OfficeCountAnnotationView: View {
    let title: String
    let taskCount: Int
    var badgeColor: Color = .blue

    var body: some View {
        VStack(spacing: 4) {
            Text(taskCount.formatted())
                .font(.caption2)
                .fontWeight(.bold)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(badgeColor)
                .foregroundStyle(.white)
                .clipShape(Capsule())

            if !title.isEmpty {
                Text(title)
                    .font(.caption2)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(.thinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }
}
