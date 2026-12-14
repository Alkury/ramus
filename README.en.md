<div align="center">

<img src="Docs/icon.png" width="128" alt="Ramus">

# Ramus 3.0 for macOS

**IDEF0 and DFD business-process modelling — a native Mac app for Apple silicon**

[Русский](README.md) · **English** · [Deutsch](README.de.md) · [Español](README.es.md) · [中文](README.zh.md)

[Download Ramus 3.0](https://github.com/Alkury/ramus/releases/latest) · macOS version by tg [@alkury](https://t.me/alkury)

</div>

---

Ramus 3.0 is a complete rewrite of [Ramus](https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk
in Swift and SwiftUI for macOS 27. It opens and saves the same `.rsf` files as Ramus for Windows/Java, so
existing coursework and company models keep working.

## Features

- **IDEF0, DFD and DFDS diagrams** with the original Ramus behaviour: arrow routing, tunnels, squiggles,
  decomposition, add/remove level, arrows between diagrams, the IDEF0 frame (author, project, used at,
  status, context).
- **Classic preview** — one click shows the diagrams exactly as Ramus for Windows drew them. Handy when a
  teacher reviews the work.
- **Catalogs (classifiers):** item trees, attributes of every type, formulas, projections (link matrices),
  data versions, 1002 built-in icons, catalog import/export between models, Excel.
- **Reports and charts** stored in the model, with PDF, Word and HTML export.
- **Printing** — every diagram on its own page; PDF and SVG export.
- **Team work:** connect to a Ramus server or share a model from your Mac; users, groups and catalog rights.
- **AI agents (MCP):** `ramus-mcp` lets Claude and other MCP clients build models through tools —
  activities, arrows, decomposition, catalogs — without screenshots. See [Docs/MCP.md](Docs/MCP.md).
- English, Russian and Ukrainian interface; light and dark appearance; trackpad pinch zoom.

## Install

1. Download `Ramus-3.0.1-arm64.dmg` from [Releases](https://github.com/Alkury/ramus/releases).
2. Open it and drag **Ramus** to Applications.
3. The app is not notarised: the first time, right-click it and choose **Open**.

Connect an AI agent (Claude Code):

```bash
claude mcp add ramus -- /Applications/Ramus.app/Contents/MacOS/ramus-mcp
```

## Build from source

Requires Xcode 27 (Swift 6.4) on macOS 27, Apple silicon.

```bash
swift build                    # all modules
swift build --build-tests      # tests; run them with xcrun xctest
Packaging/build-app.sh         # dist/Ramus.app (release, icon, translations, ramus-mcp)
Packaging/build-dmg.sh         # dist/Ramus-<version>-arm64.dmg
```

## Credits and license

macOS version by tg [@alkury](https://t.me/alkury). Original Ramus by Vitaliy Yakovchuk.

Free software under the GNU GPL v3 — see [LICENSE](LICENSE). Ramus 3.0 is a derivative work of Ramus; the
Java sources remain in this repository's history and in the
[original repository](https://github.com/Vitaliy-Yakovchuk/ramus).
