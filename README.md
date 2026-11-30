# DiskBloom

A fast, native macOS SwiftUI storage visualizer — a modern take on DaisyDisk.

## Highlights

- **Parallel APFS-Aware Scanner**: Uses POSIX `opendir`/`readdir`/`fstatat` on a deadlock-free work-stealing concurrent queue. Respects APFS allocated blocks (`st_blocks * 512`), skips iCloud dataless placeholders, deduplicates hard links, avoids symlink cycles, and safely handles macOS `/` ↔ `/System/Volumes/Data` firmlinks without wandering into external or FUSE mounts.
- **Three Interactive Visualizations**:
  - **Sunburst**: Interactive Retina concentric radial rings with center hub navigation, live hover path illumination, adjustable ring depth (`2–6`), and toggleable **By File Type** vs **Spectrum** color modes.
  - **Treemap**: Aspect-ratio-optimized Squarified Treemap with rounded tiles, adaptive inline labels, and hover inspector HUD.
  - **Breakdown**: File-type composition bar, interactive category cards, clickable file-size distribution tiers, and a Top 25 Largest Files leaderboard.
- **Live Filtering Across Visualizations**: Filter by file categories (`Video`, `Images`, `Audio`, `Documents`, `Archives`, `Code & Dev`, `Apps & Images`, `Caches & Logs`, `Other`), size presets or custom min/max MB ranges, hidden dotfiles toggle, and filename/extension/folder search (`⌘F`).
- **Safe Collector Staging & Cleanup**: Stage files and directories (with automatic parent/child deduplication and macOS protected-path guards), inspect total reclaimable space, and **Move to Trash** (default, reversible) or **Delete Permanently** with confirmation. Deleted items prune instantaneously from the live visualization tree.
- **Live Hosting Volume Telemetry**: Persistent free-space pill in the breadcrumb bar (and Breakdown header) showing remaining free space vs total drive capacity, with an interactive popover for Used, Purgeable, and Immediately Free breakdowns that refreshes live after cleanup.
- **Native macOS Integration**: Native Quick Look (`Space` or `⌘Y`), Reveal in Finder (`⌘⇧R`), drag-and-drop folder scanning, and native file/app icons.

## Build & Install

```bash
# Run unit & integration tests
swift test

# Build release binary, generate AppIcon.icns, bundle DiskBloom.app, and install to /Applications
./scripts/bundle.sh

# Build locally into dist/DiskBloom.app without copying to /Applications
INSTALL_TO_APPLICATIONS=0 ./scripts/bundle.sh
```

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘O` | Choose folder to scan |
| `⌘R` | Rescan current target |
| `⌘0` | Return to Drives & Quick Locations |
| `⌘1` / `⌘2` / `⌘3` | Switch Sunburst / Treemap / Breakdown |
| `⌘[` / `⌘]` / `⌘↑` | Back / Forward / Enclosing folder |
| `⌘F` | Focus search filter |
| `⌘⇧K` | Clear all filters |
| `Space` / `⌘Y` | Quick Look selected item |
| `⌘⌫` | Stage selected item(s) in Collector |
| `⌘⇧R` | Reveal selected item in Finder |
| `Option + Click` | Stage/unstage clicked Sunburst or Treemap segment |
