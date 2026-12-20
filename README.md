# Glossa

Native macOS English vibe-coding voice input and automatic expression-review companion.

Glossa lets you speak English freely while coding — including Chinese gaps when you can't recall a word — pastes clean, idiomatic English straight into your active editor or terminal without stealing focus, and silently saves your stumbled expressions into a local SQLite notebook for review.

## Features (v0.1.0)

- **Gemini Native Multimodal Single-Pass Pipeline**: Sends 16kHz mono WAV audio directly to Gemini `generateContent` (`inline_data` + strict JSON `responseSchema`) to transcribe, refine, and extract learning corrections in a single request. Supports `gemini-3.8-flash`, `gemini-3.5-flash-lite`, custom Model IDs, and custom Base URLs.
- **Zero-Interruption Voice UX**: Global dual-mode hotkey (`Right ⌥` hold-to-talk / double-tap-to-lock, or custom toggle shortcut, `Esc` to cancel), dB-scaled live waveform capsule that smoothly morphs into a loading wave, CoreAudio media ducking, lossless pasteboard restore around `Cmd+V`, and hover-to-pause corner correction cards.
- **Native macOS Main Window & Menu Bar Glance**: `NavigationSplitView` sidebar (`Today`, `Expressions`, `History`, `Glossary`, `Settings`) with a right-hand context Inspector, plus a lightweight menu bar popover for instant checks.
- **Local-First & Secure**: All utterances, deduplicated expressions, and personal technical glossary terms live locally in SQLite (`GRDB.swift`); your Gemini API key is stored in macOS Keychain.

## Requirements

- macOS 14.0+ (Universal binary: Apple Silicon & Intel)
- A Google AI Studio / Gemini API key
- macOS Microphone & Accessibility permissions

## Build & Install Locally

```bash
# Prerequisites: Xcode + XcodeGen (brew install xcodegen)
swift test --package-path Packages/Core

# Build Release, sign with your Apple Development cert (preserves TCC permissions), install to /Applications, and launch
./scripts/install-local.sh
```

See [AGENTS.md](AGENTS.md) for architecture boundaries and development commands.
