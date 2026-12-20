import GlossaCore
import SwiftUI

public enum GlossaFeedTab: String, CaseIterable, Identifiable {
    case notes
    case history

    public var id: String { rawValue }
}

/// Soft native pill segmented control without harsh solid-blue backgrounds.
public struct GlossaPillTabBar: View {
    @Binding var selection: GlossaFeedTab
    let notesCount: Int
    let historyCount: Int
    let masteredCount: Int

    public var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                tabButton(
                    tab: .notes,
                    icon: "bookmark.fill",
                    title: "Notes",
                    count: notesCount
                )
                tabButton(
                    tab: .history,
                    icon: "clock",
                    title: "History",
                    count: historyCount
                )
            }
            .padding(2.5)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            Spacer()

            if notesCount > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(masteredCount == notesCount ? Color.green : Color.secondary.opacity(0.65))
                    Text("\(masteredCount)/\(notesCount)")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .help("Mastered today")
            }
        }
    }

    private func tabButton(tab: GlossaFeedTab, icon: String, title: String, count: Int) -> some View {
        let isSelected = selection == tab
        return Button {
            withAnimation(.easeOut(duration: 0.15)) {
                selection = tab
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 0.5)
                        .background(
                            Color.primary.opacity(isSelected ? 0.08 : 0.05),
                            in: Capsule()
                        )
                }
            }
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .shadow(color: Color.black.opacity(0.08), radius: 2, y: 1)
                    }
                }
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Editorial marginalia card: color-coded left rule, focal idiomatic English, subtle original & Chinese note.
public struct EditorialExpressionCard: View {
    let item: ExpressionRecord
    let onCopy: (String) -> Void
    let onToggleMastered: (ExpressionRecord) -> Void

    @State private var isHovered = false
    @State private var didCopy = false

    private var accent: Color {
        GlossaTheme.accentColor(for: item.type)
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(item.status == .mastered ? Color.secondary.opacity(0.3) : accent)
                .frame(width: 3)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 5) {
                // Top row: stumbled original + type dot + repeat badge + actions
                HStack(alignment: .center, spacing: 6) {
                    Text(item.original)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .strikethrough(true, color: .secondary.opacity(0.55))
                        .lineLimit(1)

                    if item.occurrenceCount > 1 {
                        Text("×\(item.occurrenceCount)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(accent.opacity(0.14), in: Capsule())
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 6) {
                        Button {
                            triggerCopy()
                        } label: {
                            Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(didCopy ? .green : .secondary)
                                .frame(width: 20, height: 20)
                                .background(
                                    Color.primary.opacity(isHovered || didCopy ? 0.06 : 0),
                                    in: RoundedRectangle(cornerRadius: 5)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("Copy idiomatic English")

                        Button {
                            onToggleMastered(item)
                        } label: {
                            Image(systemName: item.status == .mastered ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(item.status == .mastered ? .green : .secondary.opacity(0.75))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                        .help(item.status == .mastered ? "Mark as new" : "Mark as mastered")
                    }
                }

                // Primary hero line: idiomatic English expression
                Text(item.improved)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(item.status == .mastered ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .onTapGesture {
                        triggerCopy()
                    }

                // Bottom coaching line: category dot + Chinese note
                if !item.note.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Circle()
                            .fill(accent)
                            .frame(width: 5, height: 5)
                            .help(item.type.displayBadge)
                        Text(item.note)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHovered ? GlossaTheme.surfaceHoverFill : GlossaTheme.surfaceFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(GlossaTheme.hairline, lineWidth: 0.6)
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private func triggerCopy() {
        onCopy(item.improved)
        didCopy = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            didCopy = false
        }
    }
}

/// Editorial utterance history card showing clean English output + quoted raw mixed transcript.
public struct EditorialUtteranceCard: View {
    let item: UtteranceRecord
    let onCopy: (String) -> Void

    @State private var isHovered = false
    @State private var didCopy = false

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let appName = item.sourceAppName, !appName.isEmpty {
                    Text(appName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }

                Text(item.createdAt, style: .time)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Text("· \(item.latencyMs)ms")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)

                Spacer()

                Button {
                    triggerCopy()
                } label: {
                    Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(didCopy ? .green : .secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("Copy refined text")
            }

            Text(item.finalText)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .onTapGesture {
                    triggerCopy()
                }

            if !item.rawTranscript.isEmpty && item.rawTranscript != item.finalText {
                HStack(alignment: .top, spacing: 6) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.primary.opacity(0.16))
                        .frame(width: 2)
                    Text(item.rawTranscript)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 1)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHovered ? GlossaTheme.surfaceHoverFill : GlossaTheme.surfaceFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(GlossaTheme.hairline, lineWidth: 0.6)
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private func triggerCopy() {
        onCopy(item.finalText)
        didCopy = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            didCopy = false
        }
    }
}

/// Crisp icon-only toolbar button with subtle hover plate.
public struct GlossaIconButton: View {
    let systemName: String
    let helpText: String
    var isActive: Bool = false
    var tint: Color = .secondary
    let action: () -> Void

    @State private var isHovered = false

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isActive ? Color.accentColor : (isHovered ? .primary : tint))
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(
                            isActive
                                ? Color.accentColor.opacity(0.14)
                                : (isHovered ? Color.primary.opacity(0.08) : Color.clear)
                        )
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
