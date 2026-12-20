import GlossaCore
import SwiftUI

@MainActor
public final class CorrectionToastModel: ObservableObject {
    @Published public var expressions: [ExpressionRecord] = []
    @Published public var totalSavedCount: Int = 0
}

public struct CorrectionToastView: View {
    @ObservedObject var model: CorrectionToastModel
    let onHoverChanged: (Bool) -> Void
    let onCopy: (String) -> Void
    let onOpenMainWindow: () -> Void
    let onDismiss: () -> Void

    @State private var copiedID: String?

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                GlossaBrandMark(size: 17)
                Text("Glossa")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                if model.totalSavedCount > model.expressions.count {
                    Text("+\(model.totalSavedCount - model.expressions.count)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }

                Spacer()

                GlossaIconButton(systemName: "arrow.up.forward.square", helpText: "Open in Glossa") {
                    onOpenMainWindow()
                }
                .scaleEffect(0.88)

                GlossaIconButton(systemName: "xmark", helpText: "Dismiss") {
                    onDismiss()
                }
                .scaleEffect(0.88)
            }

            ForEach(Array(model.expressions.enumerated()), id: \.element.id) { index, item in
                let accent = GlossaTheme.accentColor(for: item.type)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .center, spacing: 5) {
                        Text(item.original)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .strikethrough(true, color: .secondary.opacity(0.5))
                            .lineLimit(1)

                        if item.occurrenceCount > 1 {
                            Text("×\(item.occurrenceCount)")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(accent)
                        }

                        Spacer(minLength: 4)

                        Button {
                            onCopy(item.improved)
                            copiedID = item.id
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 1_000_000_000)
                                if copiedID == item.id { copiedID = nil }
                            }
                        } label: {
                            Image(systemName: copiedID == item.id ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10.5))
                                .foregroundStyle(copiedID == item.id ? .green : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Copy expression")
                    }

                    Text(item.improved)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    if !item.note.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Circle()
                                .fill(accent)
                                .frame(width: 5, height: 5)
                            Text(item.note)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if index < model.expressions.count - 1 {
                    Divider()
                        .opacity(0.45)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 336, alignment: .leading)
        .onHover { hovering in
            onHoverChanged(hovering)
        }
    }
}
