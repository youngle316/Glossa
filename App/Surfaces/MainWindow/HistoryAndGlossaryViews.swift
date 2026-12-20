import GlossaCore
import SwiftUI

// MARK: - History Detail View

public struct HistoryDetailView: View {
    @ObservedObject var coordinator: GlossaCoordinator
    @State private var searchText: String = ""

    private var filteredUtterances: [UtteranceRecord] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return coordinator.recentUtterances }
        return coordinator.recentUtterances.filter {
            $0.finalText.lowercased().contains(query)
                || $0.rawTranscript.lowercased().contains(query)
                || ($0.sourceAppName?.lowercased().contains(query) ?? false)
        }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("VOICE HISTORY")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    Text("\(coordinator.recentUtterances.count) recent recordings")
                        .font(.system(size: 24, weight: .bold))
                }

                if let failed = coordinator.lastFailedRecording {
                    FailedRecordingCallout(failed: failed, coordinator: coordinator)
                }

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search transcriptions or source app...", text: $searchText)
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

                if filteredUtterances.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "clock")
                            .font(.system(size: 26))
                            .foregroundStyle(.tertiary)
                        Text("No recordings yet")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 54)
                } else {
                    VStack(spacing: 10) {
                        ForEach(filteredUtterances) { item in
                            HistoryUtteranceRowCard(
                                item: item,
                                onCopy: { coordinator.copyToClipboard($0) }
                            )
                        }
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scrollIndicators(.automatic)
    }
}

private struct HistoryUtteranceRowCard: View {
    let item: UtteranceRecord
    let onCopy: (String) -> Void
    @State private var didCopy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let appName = item.sourceAppName, !appName.isEmpty {
                    Text(appName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }

                Text(item.createdAt, style: .date)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text(item.createdAt, style: .time)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Text("· \(item.model) · \(item.latencyMs)ms")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)

                Spacer()

                GlossaTactileIconButton(
                    systemName: didCopy ? "checkmark" : "doc.on.doc",
                    helpText: "Copy refined text",
                    isActive: didCopy,
                    activeColor: .green
                ) {
                    onCopy(item.finalText)
                    didCopy = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_100_000_000)
                        didCopy = false
                    }
                }
            }

            Text(item.finalText)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.primary)
                .textSelection(.enabled)

            if !item.rawTranscript.isEmpty && item.rawTranscript != item.finalText {
                Text(item.rawTranscript)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.primary.opacity(0.16))
                            .frame(width: 2)
                    }
            }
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
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }
}

// MARK: - Glossary Detail View

public struct GlossaryDetailView: View {
    @ObservedObject var coordinator: GlossaCoordinator
    @State private var newTerm: String = ""
    @State private var newHint: String = ""
    @State private var searchText: String = ""

    private var filteredTerms: [GlossaryTerm] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return coordinator.glossaryTerms }
        return coordinator.glossaryTerms.filter {
            $0.term.lowercased().contains(query) || $0.hint.lowercased().contains(query)
        }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("PERSONAL TECHNICAL GLOSSARY")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    Text("\(coordinator.glossaryTerms.count) terms")
                        .font(.system(size: 24, weight: .bold))
                    Text("Injected into every Gemini prompt so frameworks, libraries, and project names keep exact casing.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }

                // Add term card
                HStack(spacing: 10) {
                    TextField("Term (e.g. Sanity, pnpm, Drizzle)", text: $newTerm)
                        .textFieldStyle(.roundedBorder)
                    TextField("Optional hint", text: $newHint)
                        .textFieldStyle(.roundedBorder)
                    Button("Add Term") {
                        coordinator.addGlossaryTerm(term: newTerm, hint: newHint)
                        newTerm = ""
                        newHint = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )

                // Search
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Filter terms...", text: $searchText)
                        .textFieldStyle(.plain)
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

                // Grouped list card
                VStack(spacing: 0) {
                    ForEach(Array(filteredTerms.enumerated()), id: \.element.id) { idx, item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.term)
                                    .font(.system(size: 13.5, weight: .medium))
                                if !item.hint.isEmpty {
                                    Text(item.hint)
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            GlossaTactileIconButton(
                                systemName: "trash",
                                helpText: "Remove term",
                                activeColor: .red
                            ) {
                                coordinator.deleteGlossaryTerm(item)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)

                        if idx < filteredTerms.count - 1 {
                            Divider()
                                .opacity(0.45)
                                .padding(.horizontal, 16)
                        }
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
            }
            .padding(28)
            .frame(maxWidth: 780, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scrollIndicators(.automatic)
    }
}
