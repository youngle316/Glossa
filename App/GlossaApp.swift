import SwiftUI
import GlossaCore

@main
struct GlossaApp: App {
    var body: some Scene {
        MenuBarExtra("Glossa", systemImage: "waveform.and.mic") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Glossa \(GlossaCoreVersion.current)")
                    .font(.headline)
                Divider()
                Button("Quit Glossa") {
                    NSApplication.shared.terminate(nil)
                }
                .keyboardShortcut("q")
            }
            .padding(12)
        }
        .menuBarExtraStyle(.window)
    }
}
