import AppKit
import GlossaCore
import SwiftUI

public enum GlossaTheme {
    public static func accentColor(for type: CorrectionType) -> Color {
        switch type {
        case .zhGap:
            return Color(red: 0.87, green: 0.56, blue: 0.14) // Warm amber-ochre
        case .grammar:
            return Color(red: 0.84, green: 0.34, blue: 0.28) // Editorial terracotta
        case .phrasing:
            return Color(red: 0.18, green: 0.63, blue: 0.45) // Sage-emerald
        }
    }

    public static let surfaceFill = Color(nsColor: .controlBackgroundColor).opacity(0.76)
    public static let surfaceHoverFill = Color(nsColor: .controlBackgroundColor).opacity(0.95)
    public static let hairline = Color.primary.opacity(0.10)
}

/// Compact editorial Glossa brand mark echoing the AppIcon:
/// 4 warm-ivory waveform bars + warm amber-gold marginalia arc & 4-point spark on deep indigo-slate.
public struct GlossaBrandMark: View {
    public var size: CGFloat = 20

    public init(size: CGFloat = 20) {
        self.size = size
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.16, green: 0.20, blue: 0.33),
                            Color(red: 0.08, green: 0.10, blue: 0.19),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            HStack(alignment: .center, spacing: size * 0.06) {
                Capsule()
                    .fill(Color(red: 0.98, green: 0.97, blue: 0.94))
                    .frame(width: size * 0.09, height: size * 0.22)
                Capsule()
                    .fill(Color(red: 0.98, green: 0.97, blue: 0.94))
                    .frame(width: size * 0.09, height: size * 0.40)
                Capsule()
                    .fill(Color(red: 0.98, green: 0.97, blue: 0.94))
                    .frame(width: size * 0.09, height: size * 0.56)
                Capsule()
                    .fill(Color(red: 0.98, green: 0.97, blue: 0.94))
                    .frame(width: size * 0.09, height: size * 0.30)
            }
            .offset(x: -size * 0.10)

            // Warm amber-gold gloss arc + spark
            GlossaArcShape()
                .stroke(
                    Color(red: 0.96, green: 0.68, blue: 0.22),
                    style: StrokeStyle(lineWidth: max(1.1, size * 0.075), lineCap: .round)
                )
                .frame(width: size * 0.22, height: size * 0.42)
                .offset(x: size * 0.24, y: size * 0.06)

            Image(systemName: "sparkle")
                .font(.system(size: size * 0.24, weight: .bold))
                .foregroundStyle(Color(red: 0.97, green: 0.72, blue: 0.28))
                .offset(x: size * 0.23, y: -size * 0.21)
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
        )
    }
}

private struct GlossaArcShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY),
            control: CGPoint(x: rect.maxX * 1.15, y: rect.midY * 1.1)
        )
        return path
    }
}

/// Renders a crisp monochrome template NSImage tailored for the macOS menu bar,
/// matching the Glossa waveform + marginalia gloss arc & spark silhouette.
public enum GlossaMenuBarIconRenderer {
    public enum State {
        case ready
        case recording
        case processing
        case warning
    }

    @MainActor
    public static func image(for state: State) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            NSColor.labelColor.setFill()
            NSColor.labelColor.setStroke()

            let barWidth: CGFloat = 1.65
            let spacing: CGFloat = 2.75
            let heights: [CGFloat]
            switch state {
            case .ready:
                heights = [4.2, 8.2, 11.8, 6.0]
            case .recording:
                heights = [6.5, 10.5, 13.8, 8.5]
            case .processing:
                heights = [4.0, 6.8, 9.6, 11.4]
            case .warning:
                heights = [4.0, 7.5, 10.5, 5.0]
            }

            let startX: CGFloat = 1.6
            let centerY = rect.midY

            for (index, barHeight) in heights.enumerated() {
                let x = startX + CGFloat(index) * spacing
                let barRect = NSRect(
                    x: x,
                    y: centerY - barHeight / 2.0,
                    width: barWidth,
                    height: barHeight
                )
                NSBezierPath(roundedRect: barRect, xRadius: barWidth / 2, yRadius: barWidth / 2).fill()
            }

            // Marginalia arc + spark on the right
            switch state {
            case .ready, .recording:
                let arc = NSBezierPath()
                arc.lineWidth = state == .recording ? 1.7 : 1.45
                arc.lineCapStyle = .round
                arc.move(to: NSPoint(x: 14.5, y: 10.2))
                arc.curve(
                    to: NSPoint(x: 12.6, y: 3.4),
                    controlPoint1: NSPoint(x: 15.6, y: 7.8),
                    controlPoint2: NSPoint(x: 14.8, y: 4.9)
                )
                arc.stroke()

                // 4-point spark above the arc
                let spark = NSBezierPath()
                let cx: CGFloat = 14.3
                let cy: CGFloat = 13.6
                let r: CGFloat = state == .recording ? 2.5 : 2.1
                spark.move(to: NSPoint(x: cx, y: cy + r))
                spark.line(to: NSPoint(x: cx + r * 0.42, y: cy + r * 0.42))
                spark.line(to: NSPoint(x: cx + r, y: cy))
                spark.line(to: NSPoint(x: cx + r * 0.42, y: cy - r * 0.42))
                spark.line(to: NSPoint(x: cx, y: cy - r))
                spark.line(to: NSPoint(x: cx - r * 0.42, y: cy - r * 0.42))
                spark.line(to: NSPoint(x: cx - r, y: cy))
                spark.line(to: NSPoint(x: cx - r * 0.42, y: cy + r * 0.42))
                spark.close()
                spark.fill()

            case .processing:
                let spark = NSBezierPath()
                let cx: CGFloat = 14.6
                let cy: CGFloat = 12.2
                let r: CGFloat = 2.6
                spark.move(to: NSPoint(x: cx, y: cy + r))
                spark.line(to: NSPoint(x: cx + r * 0.4, y: cy + r * 0.4))
                spark.line(to: NSPoint(x: cx + r, y: cy))
                spark.line(to: NSPoint(x: cx + r * 0.4, y: cy - r * 0.4))
                spark.line(to: NSPoint(x: cx, y: cy - r))
                spark.line(to: NSPoint(x: cx - r * 0.4, y: cy - r * 0.4))
                spark.line(to: NSPoint(x: cx - r, y: cy))
                spark.line(to: NSPoint(x: cx - r * 0.4, y: cy + r * 0.4))
                spark.close()
                spark.fill()

            case .warning:
                let stem = NSBezierPath(roundedRect: NSRect(x: 14.2, y: 8.6, width: 1.7, height: 5.4), xRadius: 0.85, yRadius: 0.85)
                stem.fill()
                let dot = NSBezierPath(ovalIn: NSRect(x: 14.2, y: 5.8, width: 1.7, height: 1.7))
                dot.fill()
            }

            return true
        }
        img.isTemplate = true
        return img
    }
}
