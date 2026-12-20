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
        Group {
            switch model.phase {
            case .recording:
                HStack(spacing: 10) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 8, height: 8)
                        .shadow(color: Color.red.opacity(0.55), radius: 4)

                    HStack(alignment: .center, spacing: 2.5) {
                        ForEach(Array(model.levels.enumerated()), id: \.offset) { _, level in
                            Capsule()
                                .fill(Color.primary.opacity(0.85))
                                .frame(width: 2.5, height: max(4, CGFloat(level) * 20))
                                .animation(.easeOut(duration: 0.08), value: level)
                        }
                    }
                    .frame(height: 20)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                )
                .fixedSize()

            case .processing:
                ProgressView()
                    .controlSize(.small)
                    .padding(11)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                    )
                    .fixedSize()

            case .error(let message):
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.orange)
                        .padding(.top, 1)
                    Text(message)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: 380, alignment: .leading)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                )
            }
        }
    }
}
