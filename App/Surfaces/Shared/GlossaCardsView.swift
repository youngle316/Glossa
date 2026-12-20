import GlossaCore
import SwiftUI

public enum GlossaTimeFormatter {
    /// Formats a past date concisely without ticking seconds (e.g. "Just now", "12 min ago", "1 hr ago").
    public static func compactRelative(from date: Date, now: Date = Date()) -> String {
        let elapsed = max(0, Int(now.timeIntervalSince(date)))
        let minutes = elapsed / 60
        if minutes < 1 {
            return "Just now"
        }
        if minutes < 60 {
            return "\(minutes) min ago"
        }
        let hours = minutes / 60
        if hours < 24 {
            return hours == 1 ? "1 hr ago" : "\(hours) hr ago"
        }
        let days = hours / 24
        if days == 1 {
            return "Yesterday"
        }
        if days < 7 {
            return "\(days)d ago"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }
}

public enum GlossaFeedTab: String, CaseIterable, Identifiable {
    case notes
    case history

    public var id: String { rawValue }
}

/// Clean native-style segmented pill control matching macOS popover aesthetics.
public struct GlossaPillTabBar: View {
    @Binding var selection: GlossaFeedTab
    let notesCount: Int
    let historyCount: Int
    let masteredCount: Int

    public var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                tabButton(tab: .notes, title: "Notes", count: notesCount)
                tabButton(tab: .history, title: "History", count: historyCount)
            }
            .padding(2)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            Spacer()

            if notesCount > 0 {
                HStack(spacing: 4) {
                    Image(systemName: masteredCount == notesCount ? "checkmark.circle.fill" : "checkmark.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(masteredCount == notesCount ? Color.green : Color.secondary)
                    Text("\(masteredCount)/\(notesCount)")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .help("Mastered expressions today")
            }
        }
    }

    private func tabButton(tab: GlossaFeedTab, title: String, count: Int) -> some View {
        let isSelected = selection == tab
        return Button {
            withAnimation(.easeOut(duration: 0.14)) {
                selection = tab
            }
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? .secondary : .tertiary)
                }
            }
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .shadow(color: Color.black.opacity(0.06), radius: 1.5, y: 0.5)
                    }
                }
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Clean native macOS list row for an expression note (no heavy borders or redundant stripes).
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
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 6) {
                Text(item.original)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .strikethrough(true, color: .secondary.opacity(0.5))
                    .lineLimit(1)

                if item.occurrenceCount > 1 {
                    Text("×\(item.occurrenceCount)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 0.5)
                        .background(accent.opacity(0.12), in: Capsule())
                }

                Spacer(minLength: 6)

                HStack(spacing: 4) {
                    Button {
                        triggerCopy()
                    } label: {
                        Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11))
                            .foregroundStyle(didCopy ? .green : .secondary)
                            .frame(width: 22, height: 22)
                            .background(
                                Color.primary.opacity(isHovered || didCopy ? 0.06 : 0),
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .opacity(isHovered || didCopy ? 1.0 : 0.5)
                    .help("Copy idiomatic English")

                    Button {
                        onToggleMastered(item)
                    } label: {
                        Image(systemName: item.status == .mastered ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12.5))
                            .foregroundStyle(item.status == .mastered ? .green : .secondary)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .opacity(item.status == .mastered || isHovered ? 1.0 : 0.45)
                    .help(item.status == .mastered ? "Mark as new" : "Mark as mastered")
                }
            }

            Text(item.improved)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(item.status == .mastered ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
                .onTapGesture {
                    triggerCopy()
                }

            if !item.note.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Circle()
                        .fill(item.status == .mastered ? Color.secondary.opacity(0.35) : accent)
                        .frame(width: 5.5, height: 5.5)
                        .help(item.type.displayBadge)
                    Text(item.note)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? Color.primary.opacity(0.055) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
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

/// Clean native macOS list row for a recent voice utterance.
public struct EditorialUtteranceCard: View {
    let item: UtteranceRecord
    let onCopy: (String) -> Void

    @State private var isHovered = false
    @State private var didCopy = false

    public var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if let appName = item.sourceAppName, !appName.isEmpty {
                    Text(appName)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Text("·")
                    .foregroundStyle(.quaternary)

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
                        .font(.system(size: 11))
                        .foregroundStyle(didCopy ? .green : .secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .opacity(isHovered || didCopy ? 1.0 : 0.45)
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
                Text(item.rawTranscript)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 8)
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.primary.opacity(0.14))
                            .frame(width: 2)
                    }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? Color.primary.opacity(0.055) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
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

/// Crisp native icon-only toolbar button with subtle macOS hover plate.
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
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isActive ? Color.accentColor : (isHovered ? .primary : tint))
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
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

/// Tactile circular icon button for card-level actions (copy, master toggle) with subtle surface,
/// hairline border, hover lift, and crisp hierarchical SF Symbol rendering.
public struct GlossaTactileIconButton: View {
    let systemName: String
    let helpText: String
    var isActive: Bool = false
    var activeColor: Color = .green
    let action: () -> Void

    @State private var isHovered = false

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isActive ? activeColor : (isHovered ? .primary : .secondary))
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(
                            isActive
                                ? activeColor.opacity(0.14)
                                : (isHovered ? Color.primary.opacity(0.08) : Color.primary.opacity(0.035))
                        )
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isActive
                                ? activeColor.opacity(0.32)
                                : Color.primary.opacity(isHovered ? 0.14 : 0.07),
                            lineWidth: 0.75
                        )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(helpText)
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isActive)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

/// Refined monochrome category micro-badge pairing a subtle SF Symbol with neutral tint.
public struct GlossaCategoryBadge: View {
    let type: CorrectionType
    var dimmed: Bool = false

    private var iconName: String {
        switch type {
        case .zhGap: return "character.bubble"
        case .grammar: return "text.badge.checkmark"
        case .phrasing: return "sparkles"
        }
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: iconName)
                .font(.system(size: 9.5, weight: .medium))
            Text(type.displayBadge)
                .font(.system(size: 10, weight: .medium))
        }
        .foregroundStyle(dimmed ? .tertiary : .secondary)
        .padding(.horizontal, 6.5)
        .padding(.vertical, 2)
        .background(Color.primary.opacity(dimmed ? 0.035 : 0.06), in: Capsule())
    }
}
