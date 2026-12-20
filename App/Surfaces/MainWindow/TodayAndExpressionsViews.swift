import GlossaCore
import SwiftUI

private enum ReviewFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case toReview = "To Review"
    case mastered = "Mastered"

    var id: String { rawValue }
}

private enum ExpressionSortOrder: String, CaseIterable, Identifiable {
    case recent = "Most Recent"
    case frequent = "Most Frequent"

    var id: String { rawValue }
}

// MARK: - Today Detail View

public struct TodayDetailView: View {
    @ObservedObject var coordinator: GlossaCoordinator
    let selectedExpressionID: String?
    let onSelectExpression: (ExpressionRecord) -> Void

    @State private var filter: ReviewFilter = .all

    private var filteredExpressions: [ExpressionRecord] {
        switch filter {
        case .all:
            return coordinator.todayExpressions
        case .toReview:
            return coordinator.todayExpressions.filter { $0.status == .new }
        case .mastered:
            return coordinator.todayExpressions.filter { $0.status == .mastered }
        }
    }

    private var unmasteredCount: Int {
        coordinator.todayExpressions.filter { $0.status == .new }.count
    }

    private var headlineText: String {
        if coordinator.todayExpressions.isEmpty {
            return "Ready to speak."
        }
        if unmasteredCount == 0 {
            return "All caught up."
        }
        return unmasteredCount == 1 ? "1 note to review." : "\(unmasteredCount) notes to review."
    }

    private var formattedTodayEyebrow: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE, MMMM d"
        return formatter.string(from: Date()).uppercased()
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Editorial hero header (inspired by Nowdex)
                VStack(alignment: .leading, spacing: 5) {
                    Text(formattedTodayEyebrow)
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)

                    Text(headlineText)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.primary)

                    Text(
                        "\(coordinator.todayStats.utteranceCount) speaks today · \(coordinator.todayStats.masteredCount)/\(coordinator.todayStats.expressionCount) mastered · \(coordinator.configuration.defaultMode == .coding ? "Coding" : "Writing") Mode"
                    )
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                }

                if !coordinator.permissionStatus.allGranted || !coordinator.hasAPIKey || coordinator.keychainErrorMessage != nil {
                    SetupStatusCallout(coordinator: coordinator)
                }

                if let failed = coordinator.lastFailedRecording {
                    FailedRecordingCallout(failed: failed, coordinator: coordinator)
                }

                // Filter bar
                HStack(spacing: 8) {
                    ForEach(ReviewFilter.allCases) { option in
                        let isSelected = filter == option
                        Button {
                            filter = option
                        } label: {
                            Text(option.rawValue)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(isSelected ? Color(nsColor: .controlBackgroundColor) : Color.clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(
                                            isSelected ? Color.primary.opacity(0.12) : Color.clear,
                                            lineWidth: 0.75
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }

                if filteredExpressions.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: coordinator.todayExpressions.isEmpty ? "waveform.and.mic" : "checkmark.seal")
                            .font(.system(size: 28))
                            .foregroundStyle(.tertiary)
                        Text(
                            coordinator.todayExpressions.isEmpty
                                ? "Use \(coordinator.configuration.activeTriggerDisplayName) to dictate in English"
                                : "No notes match this filter"
                        )
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        Text(
                            coordinator.todayExpressions.isEmpty
                                ? "Chinese gaps and grammar tweaks are captured here automatically as you code."
                                : "Switch filters above to see other notes."
                        )
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 56)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                    )
                } else {
                    VStack(spacing: 10) {
                        ForEach(filteredExpressions) { item in
                            MainExpressionRowCard(
                                item: item,
                                isSelected: item.id == selectedExpressionID,
                                onSelect: { onSelectExpression(item) },
                                onCopy: { coordinator.copyToClipboard($0) },
                                onToggleMastered: { coordinator.toggleExpressionMastered($0) }
                            )
                        }
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 780, alignment: .leading)
        }
    }
}

// MARK: - Expressions Notebook View (All Days)

public struct ExpressionsDetailView: View {
    @ObservedObject var coordinator: GlossaCoordinator
    let selectedExpressionID: String?
    let onSelectExpression: (ExpressionRecord) -> Void

    @State private var searchText: String = ""
    @State private var reviewFilter: ReviewFilter = .all
    @State private var typeFilter: CorrectionType? = nil
    @State private var sortOrder: ExpressionSortOrder = .frequent

    private var filteredExpressions: [ExpressionRecord] {
        var list = coordinator.allExpressions

        switch reviewFilter {
        case .all: break
        case .toReview: list = list.filter { $0.status == .new }
        case .mastered: list = list.filter { $0.status == .mastered }
        }

        if let typeFilter {
            list = list.filter { $0.type == typeFilter }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !query.isEmpty {
            list = list.filter {
                $0.original.lowercased().contains(query)
                    || $0.improved.lowercased().contains(query)
                    || $0.note.lowercased().contains(query)
                    || $0.contextSentence.lowercased().contains(query)
            }
        }

        switch sortOrder {
        case .recent:
            return list.sorted { $0.lastSeenAt > $1.lastSeenAt }
        case .frequent:
            return list.sorted {
                if $0.occurrenceCount != $1.occurrenceCount {
                    return $0.occurrenceCount > $1.occurrenceCount
                }
                return $0.lastSeenAt > $1.lastSeenAt
            }
        }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("EXPRESSION NOTEBOOK")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)

                    Text("\(coordinator.allExpressions.count) saved expressions")
                        .font(.system(size: 24, weight: .bold))

                    Text("Last 7 days: \(coordinator.sevenDayStats.expressionCount) notes · \(coordinator.sevenDayStats.masteredCount) mastered")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }

                // Search + Sort + Filter bar
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.secondary)
                            TextField("Search original, idiomatic English, or Chinese notes...", text: $searchText)
                                .textFieldStyle(.plain)
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(nsColor: .controlBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
                        )

                        Picker("Sort", selection: $sortOrder) {
                            ForEach(ExpressionSortOrder.allCases) { order in
                                Text(order.rawValue).tag(order)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 140)
                    }

                    HStack(spacing: 6) {
                        ForEach(ReviewFilter.allCases) { option in
                            filterChip(title: option.rawValue, isSelected: reviewFilter == option) {
                                reviewFilter = option
                            }
                        }
                        Divider().frame(height: 16).padding(.horizontal, 4)
                        filterChip(title: "All Types", isSelected: typeFilter == nil) {
                            typeFilter = nil
                        }
                        ForEach(CorrectionType.allCases, id: \.self) { type in
                            filterChip(
                                title: type.displayBadge,
                                dotColor: GlossaTheme.accentColor(for: type),
                                isSelected: typeFilter == type
                            ) {
                                typeFilter = type
                            }
                        }
                        Spacer()
                    }
                }

                if filteredExpressions.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 26))
                            .foregroundStyle(.tertiary)
                        Text("No matching expressions")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 54)
                } else {
                    VStack(spacing: 10) {
                        ForEach(filteredExpressions) { item in
                            MainExpressionRowCard(
                                item: item,
                                isSelected: item.id == selectedExpressionID,
                                onSelect: { onSelectExpression(item) },
                                onCopy: { coordinator.copyToClipboard($0) },
                                onToggleMastered: { coordinator.toggleExpressionMastered($0) }
                            )
                        }
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 780, alignment: .leading)
        }
    }

    private func filterChip(
        title: String,
        dotColor: Color? = nil,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let dotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 5.5, height: 5.5)
                }
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
            }
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color(nsColor: .controlBackgroundColor) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isSelected ? Color.primary.opacity(0.12) : Color.clear, lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Expression Row Card & Right Inspector

private struct MainExpressionRowCard: View {
    let item: ExpressionRecord
    let isSelected: Bool
    let onSelect: () -> Void
    let onCopy: (String) -> Void
    let onToggleMastered: (ExpressionRecord) -> Void

    @State private var isHovered = false
    @State private var didCopy = false

    private var accent: Color {
        GlossaTheme.accentColor(for: item.type)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(item.original)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .strikethrough(true, color: .secondary.opacity(0.5))

                    if item.occurrenceCount > 1 {
                        Text("×\(item.occurrenceCount)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(accent.opacity(0.12), in: Capsule())
                    }

                    Spacer()

                    Text(item.lastSeenAt, style: .relative)
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }

                Text(item.improved)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(item.status == .mastered ? .secondary : .primary)

                if !item.note.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Circle()
                            .fill(item.status == .mastered ? Color.secondary.opacity(0.35) : accent)
                            .frame(width: 6, height: 6)
                        Text(item.note)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: 4) {
                Button {
                    onCopy(item.improved)
                    didCopy = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_100_000_000)
                        didCopy = false
                    }
                } label: {
                    Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12))
                        .foregroundStyle(didCopy ? .green : .secondary)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isHovered || didCopy ? Color.primary.opacity(0.06) : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .help("Copy idiomatic English")

                Button {
                    onToggleMastered(item)
                } label: {
                    Image(systemName: item.status == .mastered ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 14))
                        .foregroundStyle(item.status == .mastered ? .green : .secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help(item.status == .mastered ? "Mark as to review" : "Mark as mastered")
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .shadow(color: Color.black.opacity(0.03), radius: 3, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor.opacity(0.55) : Color.primary.opacity(isHovered ? 0.14 : 0.08),
                    lineWidth: isSelected ? 1.25 : 0.75
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect()
        }
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

public struct ExpressionInspectorView: View {
    let expression: ExpressionRecord
    let matchingUtterance: UtteranceRecord?
    let onCopy: (String) -> Void
    let onToggleMastered: (ExpressionRecord) -> Void
    let onClose: () -> Void

    @State private var didCopy = false

    private var accent: Color {
        GlossaTheme.accentColor(for: expression.type)
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(accent)
                                .frame(width: 7, height: 7)
                            Text(expression.type.displayBadge)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text("Seen \(expression.occurrenceCount) time\(expression.occurrenceCount == 1 ? "" : "s")")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                // Diff Card
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("YOU SAID")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                        Text(expression.original)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .strikethrough(true, color: .secondary.opacity(0.5))
                    }

                    Divider().opacity(0.45)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("IDIOMATIC ENGLISH")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                        Text(expression.improved)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                    }

                    if !expression.note.isEmpty {
                        Divider().opacity(0.45)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("NOTE")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.tertiary)
                            Text(expression.note)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )

                // Quick actions
                HStack(spacing: 8) {
                    Button {
                        onCopy(expression.improved)
                        didCopy = true
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 1_100_000_000)
                            didCopy = false
                        }
                    } label: {
                        Label(didCopy ? "Copied" : "Copy", systemImage: didCopy ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.regular)

                    Button {
                        onToggleMastered(expression)
                    } label: {
                        Label(
                            expression.status == .mastered ? "Mastered" : "Mark Mastered",
                            systemImage: expression.status == .mastered ? "checkmark.circle.fill" : "checkmark.circle"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .controlSize(.regular)
                    .tint(expression.status == .mastered ? .green : .accentColor)
                }

                // Full context
                if !expression.contextSentence.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("CONTEXT SENTENCE")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(expression.contextSentence)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color(nsColor: .controlBackgroundColor))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                            )
                    }
                }

                if let utterance = matchingUtterance {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("ORIGINAL RECORDING")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 6) {
                            if !utterance.rawTranscript.isEmpty {
                                Text(utterance.rawTranscript)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            HStack(spacing: 6) {
                                if let app = utterance.sourceAppName {
                                    Text(app)
                                }
                                Text("·")
                                Text(utterance.createdAt, style: .date)
                                Text(utterance.createdAt, style: .time)
                            }
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(nsColor: .controlBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                        )
                    }
                }
            }
            .padding(18)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

// MARK: - Shared Callouts

public struct SetupStatusCallout: View {
    @ObservedObject var coordinator: GlossaCoordinator

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let keychainError = coordinator.keychainErrorMessage {
                Label(keychainError, systemImage: "key.slash.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
            }
            if !coordinator.permissionStatus.accessibilityGranted {
                HStack {
                    Label("Accessibility permission required for global hotkey & paste", systemImage: "hand.raised.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Grant") {
                        coordinator.promptAccessibilityPermission()
                        coordinator.openAccessibilitySettings()
                    }
                    .controlSize(.small)
                }
            }
            if !coordinator.permissionStatus.microphoneGranted {
                HStack {
                    Label("Microphone permission required to record voice", systemImage: "mic.slash.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Allow") {
                        coordinator.requestMicrophonePermission()
                    }
                    .controlSize(.small)
                }
            }
            if !coordinator.hasAPIKey && coordinator.keychainErrorMessage == nil {
                HStack {
                    Label("Configure your Gemini API key in Settings to start", systemImage: "key.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.blue)
                    Spacer()
                    Button("Open Settings") {
                        coordinator.selectedMainSection = .settings
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.22), lineWidth: 0.75)
        )
    }
}

public struct FailedRecordingCallout: View {
    let failed: FailedRecording
    @ObservedObject var coordinator: GlossaCoordinator

    public var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.clockwise.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Last recording failed (\(String(format: "%.1fs", Double(failed.audioDurationMs) / 1000.0)))")
                    .font(.system(size: 12.5, weight: .semibold))
                Text(failed.lastErrorMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer()

            Button("Retry") {
                coordinator.retryLastFailedRecording()
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
            .disabled(coordinator.isProcessing)

            Button("Dismiss") {
                coordinator.dismissFailedRecording()
            }
            .controlSize(.small)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.22), lineWidth: 0.75)
        )
    }
}
