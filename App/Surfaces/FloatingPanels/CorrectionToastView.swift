import GlossaCore
import SwiftUI

@MainActor
public final class CorrectionToastModel: ObservableObject {
    @Published public var expressions: [ExpressionRecord] = []
    @Published public var totalSavedCount: Int = 0
}

public struct CorrectionToastView: View {
    @ObservedObject var model: CorrectionToastModel

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("Glossa Note")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if model.totalSavedCount > model.expressions.count {
                    Text("+\(model.totalSavedCount - model.expressions.count) saved")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }

            ForEach(model.expressions) { item in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.original)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .strikethrough(true, color: .secondary.opacity(0.6))
                            .lineLimit(1)

                        Image(systemName: "arrow.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)

                        Text(item.improved)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)

                        Spacer(minLength: 4)

                        if item.occurrenceCount > 1 {
                            Text("×\(item.occurrenceCount)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.orange.opacity(0.14), in: Capsule())
                        }
                    }

                    HStack(spacing: 6) {
                        Text(item.type.displayBadge)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(badgeColor(for: item.type))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(badgeColor(for: item.type).opacity(0.12), in: Capsule())

                        if !item.note.isEmpty {
                            Text(item.note)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }

                if item.id != model.expressions.last?.id {
                    Divider()
                        .opacity(0.5)
                }
            }
        }
        .padding(14)
        .frame(width: 324, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
    }

    private func badgeColor(for type: CorrectionType) -> Color {
        switch type {
        case .zhGap: return .blue
        case .grammar: return .orange
        case .phrasing: return .green
        }
    }
}
