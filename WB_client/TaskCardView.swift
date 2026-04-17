import SwiftUI

struct TaskCardView: View {
    let task: CourierTask
    let isSelected: Bool
    let isRepeatedDestination: Bool
    let onToggleSelection: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onToggleSelection) {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isSelected ? .green : .secondary)
                    .font(.title3)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 8) {
                    Text(task.srcOffice.addressName)
                        .font(.headline)

                    if isRepeatedDestination {
                        Label("Вкусный", systemImage: "flame.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                }

                Text(
                    "Маршрут: До ПВЗ \(Text(task.distanceToOffice.metersText).fontWeight(.bold)) | До клиента \(Text(task.distanceToClient.metersText).fontWeight(.bold))"
                )
                .font(.subheadline)

                Text("Соседний ПВЗ: \(Text(task.nearestOfficeDistance.metersText).fontWeight(.bold))")
                .font(.subheadline)

                Text("Груз: \(Text("\(task.weightKg, specifier: "%.2f") кг").fontWeight(.bold))")
                .font(.subheadline)

                if let etaText = task.etaText {
                    Text("ETA: \(Text(etaText).fontWeight(.bold))")
                        .font(.subheadline)
                }

                Text("Награда: \(task.preliminaryCostRub, specifier: "%.2f") ₽ (Surge: x\(task.surgeValue, specifier: "%.2f"))")
                    .font(.subheadline)
            }
        }
        .padding(12)
        .background(cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(cardBorderColor, lineWidth: isRepeatedDestination ? 2 : 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.vertical, 4)
    }

    private var cardBackground: some ShapeStyle {
        if isRepeatedDestination {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [Color.orange.opacity(0.18), Color.yellow.opacity(0.08)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }

        return AnyShapeStyle(Color(.secondarySystemBackground))
    }

    private var cardBorderColor: Color {
        isRepeatedDestination ? .orange : Color(.separator)
    }
}
