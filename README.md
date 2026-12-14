# Ramus 3.0 for macOS

**IDEF0 and DFD business-process modeller — a native macOS app for Apple silicon.**

Ramus 3.0 is a complete rewrite of [Ramus](https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk
in Swift and SwiftUI for macOS 27. It opens and saves the same `.rsf` models as Ramus for Java/Windows, so
existing coursework and company models keep working.

macOS version by **tg [@alkury](https://t.me/alkury)**.

## What's inside

- **Diagrams:** IDEF0, DFD and DFDS with the original Ramus geometry: arrow routing, tunnels, squiggles,
  decomposition, add/remove level, the IDEF0 frame (author, project, used at, status, context).
- **Classic preview:** one click shows the diagrams exactly as Ramus for Windows drew them — for teachers.
- **Catalogs (classifiers):** item trees, attributes of every type, formulas, projections (link matrices),
  data versions, item icons (1002 built-in), import/export of catalogs between models, Excel import/export.
- **Reports and charts** stored in the model, with PDF, Word and HTML export.
- **Printing:** every diagram on its own landscape page; PDF and SVG export.
- **Team work:** connect to a Ramus server or share a model from your Mac; users, groups and catalog rights.
- **AI agents (MCP):** `ramus-mcp` lets Claude and other MCP clients build models through tools —
  boxes, arrows, decomposition, catalogs — without screenshots. See [Docs/MCP.md](Docs/MCP.md).
- English, Russian and Ukrainian interface; light and dark appearance; trackpad zoom.

## Install

Download `Ramus-3.0.0-arm64.dmg` from [Releases](https://github.com/Alkury/ramus/releases), open it and drag
**Ramus** to Applications. The app is not notarised: the first time, right-click it and choose **Open**.

Connect an AI agent (Claude Code):

```bash
claude mcp add ramus -- /Applications/Ramus.app/Contents/MacOS/ramus-mcp
```

## Build from source

Requires Xcode 27 (Swift 6.4) on macOS 27, Apple silicon.

```bash
swift build                       # all modules
swift build --build-tests         # then run the suites with xcrun xctest
Packaging/build-app.sh            # dist/Ramus.app (release, with icon, translations, ramus-mcp)
```

| Module | Purpose |
|---|---|
| `RamusCore` | engine, journal (undo/redo), `.rsf` and YAML formats |
| `RamusAttributes`, `RamusEval` | attribute types, catalogs, formulas |
| `RamusIDEF0` | IDEF0/DFD model and the diagram editor |
| `RamusReports`, `RamusCharts`, `RamusExcel` | reports, charts, Excel |
| `RamusNet` | multi-user server and client |
| `RamusWorkspace` | view models of tables, attributes, settings |
| `RamusAgent`, `ramus-mcp` | MCP server for AI agents |
| `RamusDesign`, `RamusUI`, `RamusApp` | the macOS 27 interface |

## License

GNU General Public License v3 — see [LICENSE](LICENSE). Ramus 3.0 is a derivative work of Ramus by
Vitaliy Yakovchuk; the original Java sources remain available in the upstream repository.
