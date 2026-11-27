<p align="center">
  <img src="docs/icon.png" width="128" alt="StorageSurf icon">
</p>

<h1 align="center">StorageSurf</h1>

<p align="center">
  <b>Free up space on your Mac, with an AI assistant that finds what's safe to remove.</b><br>
  Native SwiftUI · macOS 14+ · Apple Silicon · Made by Amurot
</p>

<p align="center">
  <a href="../../releases/latest">Download</a> ·
  <a href="#install">Install</a> ·
  <a href="#the-assistant">Assistant</a> ·
  <a href="#safety">Safety</a> ·
  <a href="#license">License</a>
</p>

![StorageSurf overview](docs/overview.png)

StorageSurf scans the places where Macs quietly fill up: app caches, logs, Xcode and simulator data,
Gradle and Android emulator images, package-manager caches, old downloads and device backups. It shows
what each one is, how big it is and how safe it is to remove. A built-in chat assistant, powered by the
[Antigravity CLI](https://antigravity.google/product/antigravity-cli) (`agy`), can dig further and
suggest cleanups. You approve every one before anything happens.

## Features

| Screen | What it does |
| --- | --- |
| **Overview** | Disk usage at a glance and a tile for each cleanup category, labelled **Safe**, **Review** or **Careful**. *Clean Safe Items* clears the regenerable ones in one go. |
| **Clean Up** | Expand a category, tick the items you want gone and move them to the Trash. Vendor folders such as `Caches/Google` are split per app (Chrome, Android Studio, …) so you only remove what you mean to. |
| **Large Files** | Finds big files in your home folder with Spotlight. Filter at 100 MB, 500 MB, 1 GB or 5 GB. |
| **Assistant** | A chat that investigates your disk with read-only commands and suggests cleanups as cards you approve. |

**What it scans:** App caches · Logs & crash reports · Trash · Xcode DerivedData, Device Support and
Archives · Simulator data · Gradle & Android caches · Android emulator images · npm / Yarn / pnpm / pip /
Homebrew / CocoaPods / Cargo / Bun caches · Downloads older than 30 days · iPhone & iPad backups · Mail attachments.

## Install

### Download (recommended)

1. Download `StorageSurf.zip` from the [latest release](../../releases/latest) and unzip it.
2. Drag **StorageSurf.app** into **Applications**.
3. Open it. The app is ad-hoc signed, not notarized, so the first time macOS will block it:
   - Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway**, **or**
   - run this once in Terminal:
     ```sh
     xattr -dr com.apple.quarantine /Applications/StorageSurf.app
     ```

### Build from source

You need macOS 14 or later on Apple Silicon and Xcode 15+ (or the Command Line Tools with Swift 5.10+).

```sh
git clone https://github.com/BinaryBhaskar/StorageSurf.git
cd StorageSurf
./scripts/build-app.sh            # builds build/StorageSurf.app
./scripts/build-app.sh --install  # also copies it to /Applications
```

For development:

```sh
swift run          # run the debug build
swift test         # run the unit tests
```

### Recommended: Full Disk Access

macOS hides some folders (the Trash, Mail, device backups) from apps until you allow it. To let StorageSurf
measure them, open **System Settings › Privacy & Security › Full Disk Access**, click **+** and add
StorageSurf. Everything else works without it.

## The Assistant

The Assistant needs the Antigravity CLI. Everything else in StorageSurf works without it.

```sh
brew install antigravity-cli   # installs the `agy` command
agy                            # run once to sign in
```

StorageSurf finds `agy` in Homebrew's usual locations or on your `PATH`. You can also set the path in
**Settings** (⌘,).

**Models.** The default is **Gemini 4 Hydrogen (High)**. The model picker is filled from `agy models` every
time the app starts, so new models show up automatically. Use the refresh button to update the list
without restarting. Your choice is remembered.

**Try asking:**
- "What's using the most space on my Mac?"
- "Find developer junk I can safely remove."
- "Which caches are biggest, and are they safe to clear?"
- "Are there old installers or DMGs I forgot about?"

The chat shows each command the agent runs as it works. When it has suggestions, they appear as cards
with a size, a reason and a risk level. Tick the ones you want and click **Move to Trash**.

### Permission modes

| Mode | What the agent can do |
| --- | --- |
| **Safe** (default) | Only read-only commands (`du`, `ls`, `stat`, `mdfind`, `df`, `xcrun simctl list`, `brew cleanup --dry-run`, …). Anything else, including `rm`, `mv`, `find`, scripts and chained commands, is denied. It can only *suggest* deletions. |
| **Use my agy settings** | Uses your own `~/.gemini/antigravity-cli` permissions, for people who want the agent to act on its own. |

Safe mode passes its own settings to `agy` for each session. It never changes your agy config.

## Safety

- **Everything goes to the Trash first.** Removals use the macOS Trash, so you can put things back. Only
  items that are already in the Trash are deleted permanently, and the app says so.
- **Every path is checked before removal**, whether you picked it or the assistant suggested it. The path must:
  - be inside your home folder (symlinks are resolved, so a link can't point outside it)
  - not be a key folder itself (your home folder, Desktop, Documents, Downloads, Library, Library/Caches…)
  - not be anything inside Keychains, Preferences, Mail, Messages, `.ssh`, `.gnupg`, `.config`, `.aws`, iCloud Drive,
    CloudStorage or Group Containers.
- **Nothing runs without you.** *Clean Safe Items* and *Move to Trash* both ask for confirmation, and
  assistant suggestions are only cards until you approve them.
- **Privacy.** StorageSurf has no analytics and makes no network requests of its own. The Assistant sends
  your messages, a summary of the scan and the output of the commands it runs to the model you choose,
  through `agy`.

> StorageSurf is provided as-is, without warranty. Look at what you're removing, especially in the
> **Review** and **Careful** categories.

## Uninstall

Drag **StorageSurf.app** to the Trash. To also remove its settings:

```sh
defaults delete com.amurot.storagesurf
```

## Project layout

```
Sources/StorageSurf/
  Core/        Categories, Scanner (sizes and Spotlight), Cleaner and SafetyGuard
  Agent/       agy discovery and models, stream-json parsing, proposals and prompt
  Views/       Overview, Clean Up, Large Files, Assistant, Settings
Tests/         Unit tests (safety checks, parsers, scanner)
scripts/       build-app.sh (makes the .app bundle) and make-icon.swift
```

A smoke test of one Assistant turn in the terminal (Safe mode):

```sh
swift build && .build/debug/StorageSurf --agent-smoke "What's in ~/Library/Caches?"
```

## Contributing

Issues and pull requests are welcome. If a cleanup location is missing, or a model doesn't show up, please
[open an issue](../../issues). By contributing you agree that your contribution is licensed under the
project's license.

## License

StorageSurf is **source-available** under the [PolyForm Noncommercial License 1.0.0](LICENSE.md).

- ✅ Free for personal use, study, research, hobby projects, and use by non-profits, schools and
  public bodies. You may read, modify and share the code for those purposes.
- ❌ **No commercial use**: you may not sell it, bundle it into a paid product or service, or use it to
  make money without written permission.

For a commercial license, [open an issue](../../issues) to get in touch.

Copyright © 2026 Amurot.
