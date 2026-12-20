import GlossaCore
import SwiftUI

public struct MainWindowView: View {
    @ObservedObject var coordinator: GlossaCoordinator
    let onToggleFloatOnTop: (Bool) -> Void

    @State private var isWindowFloating: Bool = false
    @State private var selectedExpression: ExpressionRecord?
    @State private var isInspectorPresented: Bool = false

    public var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
                .navigationTitle(coordinator.selectedMainSection.title)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button {
                            coordinator.toggleInputMode()
                        } label: {
                            Image(
                                systemName: coordinator.configuration.defaultMode == .coding
                                    ? "chevron.left.forwardslash.chevron.right"
                                    : "pencil.line"
                            )
                            .symbolRenderingMode(.hierarchical)
                        }
                        .help(
                            coordinator.configuration.defaultMode == .coding
                                ? "Coding Mode — click to switch to Writing Mode"
                                : "Writing Mode — click to switch to Coding Mode"
                        )

                        Button {
                            isWindowFloating.toggle()
                            onToggleFloatOnTop(isWindowFloating)
                        } label: {
                            Image(systemName: isWindowFloating ? "pin.fill" : "pin")
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(isWindowFloating ? Color.accentColor : Color.primary)
                        }
                        .help(isWindowFloating ? "Unpin window from floating on top" : "Float window on top")

                        Button {
                            coordinator.refreshPermissionsAndHotkey()
                            coordinator.refreshAllData()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .symbolRenderingMode(.hierarchical)
                        }
                        .help("Refresh")
                    }
                }
        }
        .navigationSplitViewStyle(.balanced)
        .inspector(isPresented: $isInspectorPresented) {
            if let expression = liveSelectedExpression {
                ExpressionInspectorView(
                    expression: expression,
                    matchingUtterance: coordinator.utterance(forID: expression.utteranceID),
                    onCopy: { coordinator.copyToClipboard($0) },
                    onToggleMastered: { coordinator.toggleExpressionMastered($0) },
                    onClose: {
                        isInspectorPresented = false
                        selectedExpression = nil
                    }
                )
                .inspectorColumnWidth(min: 280, ideal: 310, max: 360)
            } else {
                ContentUnavailableView(
                    "No Selection",
                    systemImage: "bookmark",
                    description: Text("Select an expression to inspect its full context.")
                )
                .inspectorColumnWidth(min: 280, ideal: 310, max: 360)
            }
        }
        .onChange(of: coordinator.selectedMainSection) { _, newSection in
            if newSection != .today && newSection != .expressions {
                isInspectorPresented = false
            }
        }
    }

    private var liveSelectedExpression: ExpressionRecord? {
        guard let currentID = selectedExpression?.id else { return nil }
        return coordinator.allExpressions.first(where: { $0.id == currentID })
            ?? coordinator.todayExpressions.first(where: { $0.id == currentID })
            ?? selectedExpression
    }

    private var sidebar: some View {
        List(selection: Binding<MainWindowSection?>(
            get: { coordinator.selectedMainSection },
            set: { if let newVal = $0 { coordinator.selectedMainSection = newVal } }
        )) {
            ForEach(MainWindowSection.primarySections) { section in
                sidebarRow(section)
                    .tag(section)
            }

            Section("More") {
                ForEach(MainWindowSection.moreSections) { section in
                    sidebarRow(section)
                        .tag(section)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 185, ideal: 205, max: 245)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Divider()
                    .opacity(0.45)
                HStack(spacing: 7) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 7, height: 7)
                    Text(coordinator.statusSummary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text(coordinator.configuration.activeTriggerDisplayName)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
            }
        }
    }

    private func sidebarRow(_ section: MainWindowSection) -> some View {
        let isSelected = coordinator.selectedMainSection == section
        return HStack(spacing: 8) {
            Image(systemName: section.systemImage)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isSelected ? Color.white : section.sidebarAccentColor)
                .frame(width: 20, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(isSelected ? Color.white.opacity(0.18) : section.sidebarAccentColor.opacity(0.13))
                )

            Text(section.title)
                .font(.system(size: 13, weight: isSelected ? .medium : .regular))

            Spacer()

            if section == .today && coordinator.todayStats.expressionCount > 0 {
                Text("\(coordinator.todayStats.expressionCount)")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
            } else if section == .settings && (!coordinator.permissionStatus.allGranted || !coordinator.hasAPIKey) {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 6.5, height: 6.5)
            }
        }
        .padding(.vertical, 1.5)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch coordinator.selectedMainSection {
        case .today:
            TodayDetailView(
                coordinator: coordinator,
                selectedExpressionID: liveSelectedExpression?.id,
                onSelectExpression: { item in
                    selectedExpression = item
                    isInspectorPresented = true
                }
            )
        case .expressions:
            ExpressionsDetailView(
                coordinator: coordinator,
                selectedExpressionID: liveSelectedExpression?.id,
                onSelectExpression: { item in
                    selectedExpression = item
                    isInspectorPresented = true
                }
            )
        case .history:
            HistoryDetailView(coordinator: coordinator)
        case .glossary:
            GlossaryDetailView(coordinator: coordinator)
        case .settings:
            SettingsDetailView(coordinator: coordinator)
        }
    }

    private var statusDotColor: Color {
        if coordinator.isRecording { return .red }
        if coordinator.isProcessing { return .blue }
        if !coordinator.permissionStatus.allGranted || !coordinator.hasAPIKey { return .orange }
        return .green
    }
}
