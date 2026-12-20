# AGENTS.md — Glossa Engineering Guide

Glossa is a native macOS Swift application (macOS 14+, Apple Silicon first) for English vibe-coding voice input, automatic expression review, and future English writing assistance.

## Architecture & Layering Rules

Strictly keep the 4 layers decoupled:

1. **`Packages/Core` (`GlossaCore`)** — Pure Swift Package.
   - **MUST NOT** import `AppKit`, `SwiftUI`, `AVFoundation` capture hardware, or `Carbon` / `ApplicationServices`.
   - Owns domain models, Prompt templates (`Sources/GlossaCore/Prompts/*.md`), `PromptBuilder`, `VoiceProcessingProvider` (`GeminiVoiceProvider`), `TextProcessingProvider` (reserved for Phase 2), `VoiceSessionPipeline`, `WAVEncoder`, `HotkeyStateMachine`, `ExpressionDeduplicator`, and GRDB SQLite `StorageRepository`.
   - Every piece of core logic must be unit-testable via `swift test --package-path Packages/Core`.
2. **`App/Platform`** — Thin macOS OS bridge.
   - Owns `CGEventTap` global hotkeys, `AVAudioEngine` recording, `NSWorkspace`/`AXUIElement` frontmost app & selection reading, lossless `NSPasteboard` + `Cmd+V` injection, Keychain storage, permission status, and media ducking.
3. **`App/Coordinator`** — `@MainActor` orchestration connecting `Platform`, `GlossaCore`, and `Surfaces`.
4. **`App/Surfaces`** — Native macOS SwiftUI + AppKit UI (`NSPanel` non-activating floating HUDs, menu bar popover, native Settings window).

## Non-Negotiable Engineering Rules

- **XcodeGen only:** Never hand-edit `Glossa.xcodeproj/project.pbxproj`. When adding/removing files, settings, or dependencies, edit `project.yml` or `Packages/Core/Package.swift` and run `xcodegen generate`.
- **Cloud API-first (Gemini):** Do not add local offline STT/LLM engines (e.g., WhisperKit, MLX). Voice processing uses Gemini native multimodal `generateContent` (`inline_data` audio + strict JSON `responseSchema`).
- **Prompt templates:** Keep long system prompts in `Packages/Core/Sources/GlossaCore/Prompts/*.md` bundled as SwiftPM resources. Never hardcode multi-line prompts inside Swift business logic.
- **Zero-interruption UX:** Floating recording HUDs and correction toast panels must use `.nonactivatingPanel` and must never steal focus from the active editor or terminal.
- **Lossless paste:** Always snapshot and restore the user's pasteboard around simulated `Cmd+V`, checking `changeCount` so concurrent user copies are never overwritten.
- **Security:** Store API keys in macOS Keychain, never in `UserDefaults`, SQLite, or logs.

## Common Commands

```bash
# Regenerate Xcode project from project.yml
xcodegen generate

# Run pure-Swift Core unit tests
swift test --package-path Packages/Core

# Build macOS Debug app without requiring a signing team
xcodebuild -project Glossa.xcodeproj -scheme Glossa -configuration Debug -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build

# Build, sign with stable Apple Development cert (preserves macOS TCC permissions), install to /Applications, and relaunch
./scripts/install-local.sh
```
