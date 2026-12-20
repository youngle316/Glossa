import GlossaCore
import SwiftUI

public enum RecordingHUDPhase: Equatable {
    case recording(RecordingTriggerMode)
    case processing
    case error(String)
}

@MainActor
public final class RecordingHUDModel: ObservableObject {
    @Published public var phase: RecordingHUDPhase = .recording(.hold)
    @Published public var levels: [Float] = Array(repeating: 0.08, count: 12)

    public func pushLevel(_ level: Float) {
        let clamped = max(0.08, min(1.0, level))
        levels.removeFirst()
        levels.append(clamped)
    }

    public func resetLevels() {
        levels = Array(repeating: 0.08, count: 12)
    }
}

public struct RecordingHUDView: View {
    @ObservedObject var model: RecordingHUDModel

    public var body: some View {
        HStack(spacing: 10) {
            switch model.phase {
            case .recording(let triggerMode):
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                    .shadow(color: Color.red.opacity(0.6), radius: 4)

                HStack(alignment: .center, spacing: 2.5) {
                    ForEach(Array(model.levels.enumerated()), id: \.offset) { _, level in
                        Capsule()
                            .fill(Color.primary.opacity(0.85))
                            .frame(width: 2.5, height: max(4, CGFloat(level) * 20))
                            .animation(.easeOut(duration: 0.08), value: level)
                    }
                }
                .frame(height: 22)

                Text(triggerMode == .locked ? "Locked" : "Listening")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)

                Text("Esc")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))

            case .processing:
                ProgressView()
                    .controlSize(.small)
                Text("Refining with Gemini...")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)

            case .error(let message):
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
        .fixedSize()
    }
}
