import GlossaCore
import SwiftUI

public enum RecordingHUDPhase: Equatable {
    case recording(RecordingTriggerMode)
    case processing
    case error(String)

    public var isCompactCapsule: Bool {
        switch self {
        case .recording, .processing: return true
        case .error: return false
        }
    }
}

@MainActor
public final class RecordingHUDModel: ObservableObject {
    @Published public var phase: RecordingHUDPhase = .recording(.hold)
    @Published public var levels: [Float] = Array(repeating: 0.12, count: 11)

    public func pushLevel(_ level: Float) {
        let clamped = max(0.05, min(1.0, level))
        // Smooth slightly against the latest sample for organic motion
        let previous = levels.last ?? 0.12
        let smoothed = previous * 0.25 + clamped * 0.75
        levels.removeFirst()
        levels.append(smoothed)
    }

    public func resetLevels() {
        levels = Array(repeating: 0.12, count: 11)
    }
}

public struct RecordingHUDView: View {
    @ObservedObject var model: RecordingHUDModel

    /// Gentle bell-curve weights so center bars move taller than edge bars.
    private static let envelope: [CGFloat] = [
        0.48, 0.64, 0.80, 0.92, 1.0, 1.0, 1.0, 0.92, 0.80, 0.64, 0.48,
    ]

    public var body: some View {
        Group {
            if model.phase.isCompactCapsule {
                unifiedCapsule
            } else if case .error(let message) = model.phase {
                errorBanner(message: message)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: model.phase)
    }

    private var unifiedCapsule: some View {
        HStack(spacing: 11) {
            GlossaBrandMark(size: 19)
                .opacity(model.phase == .processing ? 0.78 : 1.0)

            ZStack {
                if case .recording = model.phase {
                    recordingWaveform
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                } else {
                    loadingWave
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .frame(width: 66, height: 22)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .frame(width: 122, height: 38)
        .background(
            ZStack {
                Capsule().fill(.regularMaterial)
                Capsule().fill(Color(nsColor: .windowBackgroundColor).opacity(0.68))
            }
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.14), radius: 10, y: 3)
        .padding(14) // Shadow breathing room inside borderless panel
    }

    private var recordingWaveform: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<11, id: \.self) { index in
                    let raw = CGFloat(index < model.levels.count ? model.levels[index] : 0.12)
                    let weight = Self.envelope[index]
                    // Subtle living idle motion + strong voice response
                    let idleWave = CGFloat(0.5 + 0.5 * sin(t * 5.0 + Double(index) * 0.65)) * 0.14
                    let combined = min(1.0, max(0.14, raw * weight + idleWave * weight))
                    let barHeight = 3.5 + combined * 17.5

                    Capsule()
                        .fill(Color.primary.opacity(0.84))
                        .frame(width: 3, height: barHeight)
                        .animation(.easeOut(duration: 0.08), value: raw)
                }
            }
        }
    }

    /// Fluid travelling wave loader inside the exact same capsule stage.
    private var loadingWave: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 5) {
                ForEach(0..<5, id: \.self) { index in
                    let phase = sin(t * 5.2 - Double(index) * 0.75)
                    let normalized = CGFloat((phase + 1.0) / 2.0) // 0...1
                    let barHeight = 4.5 + normalized * 10.5
                    let opacity = 0.35 + normalized * 0.55

                    Capsule()
                        .fill(Color.primary.opacity(opacity))
                        .frame(width: 3.5, height: barHeight)
                }
            }
        }
    }

    private func errorBanner(message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.hierarchical)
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
        .padding(.horizontal, 15)
        .padding(.vertical, 10)
        .frame(maxWidth: 380, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial)
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: .windowBackgroundColor).opacity(0.85))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(0.14), radius: 10, y: 3)
        .padding(14)
    }
}
