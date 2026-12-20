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
    let onPinPanel: () -> Void
    let onDismiss: () -> Void

    @State private var copiedID: String?

    public var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                GlossaBrandMark(size: 16)
                Text("Glossa")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                if model.totalSavedCount > model.expressions.count {
                    Text("+\(model.totalSavedCount - model.expressions.count)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }

                Spacer()

                GlossaIconButton(systemName: "pin", helpText: "Pin floating panel to top") {
                    onPinPanel()
                }
                .scaleEffect(0.88)

                GlossaIconButton(systemName: "xmark", helpText: "Dismiss") {
                    onDismiss()
                }
                .scaleEffect(0.88)
            }

            ForEach(model.expressions) { item in
                let accent = GlossaTheme.accentColor(for: item.type)
                HStack(alignment: .top, spacing: 9) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(accent)
                        .frame(width: 2.5)
                        .padding(.vertical, 2)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .center, spacing: 5) {
                            Text(item.original)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .strikethrough(true, color: .secondary.opacity(0.55))
                                .lineLimit(1)

                            if item.occurrenceCount > 1 {
                                Text("×\(item.occurrenceCount)")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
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
                            Text(item.note)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(width: 336, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.regularMaterial)
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.92))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.16), radius: 14, y: 5)
        .onHover { hovering in
            onHoverChanged(hovering)
        }
    }
}
