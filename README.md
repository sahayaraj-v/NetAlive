# MacNetworkWidget

A lightweight, native macOS menu bar app (macOS 13+) that displays live internet availability along with real-time upload and download speeds, plus a **Start at Login** option.

> **Vibecoded Disclaimer:** This app was vibecoded with AI assistance. It's provided as-is for personal/experimental use—feel free to review the source, tweak it to your liking, or open an issue/PR if you spot any quirks!

## Features

- **Real Internet Availability Detection**
  - Combines Apple's `NWPathMonitor` with lightweight non-cached HTTPS probes (`captive.apple.com`, `1.1.1.1`, `connectivitycheck.gstatic.com`) to distinguish:
    - **Online** (green dot) — network path active and internet reachable (with round-trip latency in ms)
    - **No Internet** (orange dot) — connected to Wi-Fi/Ethernet, but WAN/internet is unreachable
    - **Offline** (red dot) — no active network interface
- **Live Upload & Download Speeds in the Menu Bar**
  - Reads BSD interface byte counters via `getifaddrs` with per-interface tracking, 32-bit wrap-around handling, sleep/wake gap protection, and VPN/loopback filtering to avoid double-counting.
  - Supports **Stacked** (compact 2-line `↑ / ↓`) and **Inline** (`↓ / ↑`) menu bar layouts, monospaced digits to prevent jitter, and **Bytes/s** (`KB/s`, `MB/s`) or **Bits/s** (`Kbps`, `Mbps`) units.
- **Interactive Popover & Right-Click Menu**
  - Click the menu bar item to see live Download/Upload cards, cumulative session totals, a 60-second dual-series sparkline chart, active interface details, and quick settings.
  - Right-click the menu bar item for quick actions (**Start at Login**, **Check Connection Now**, **Quit**).
- **Start at Login**
  - Uses macOS 13+'s native `SMAppService.mainApp` API — no separate login helper bundle required.

## Requirements

- macOS 13.0 (Ventura) or later
- Xcode 15+ or Swift 5.9+ Command Line Tools

## Build & Install

```bash
# 1. Build the release .app bundle
./scripts/build_app.sh

# 2. Copy to /Applications (recommended so Start at Login registers cleanly)
cp -R build/MacNetworkWidget.app /Applications/

# 3. Launch
open /Applications/MacNetworkWidget.app
```

### Run directly during development

```bash
swift run MacNetworkWidget
```

> **Note:** macOS's `SMAppService` requires launching the packaged `.app` bundle (ideally from `/Applications`) to enable **Start at Login**.

### Run unit tests

```bash
swift test
```

## Project Structure

```text
├── Package.swift
├── Resources/
│   └── Info.plist                       # LSUIElement = true (menu-bar-only app)
├── Sources/
│   ├── NetworkWidgetCore/               # Testable core logic
│   │   ├── AppSettings.swift            # UserDefaults-backed preferences
│   │   ├── Models.swift                 # Connectivity, speed & config types
│   │   ├── SpeedCalculator.swift        # Per-interface rate & wrap-around math
│   │   ├── SpeedFormatter.swift         # B/s, b/s, and session total formatting
│   │   └── SpeedHistory.swift           # Rolling window for sparkline chart
│   └── MacNetworkWidget/                # Native macOS AppKit + SwiftUI app
│       ├── AppDelegate.swift
│       ├── InterfaceCounterReader.swift # Darwin getifaddrs counter reader
│       ├── InternetProbe.swift          # Active HTTPS reachability & latency probe
│       ├── LaunchAtLoginManager.swift   # SMAppService.mainApp wrapper
│       ├── NetworkMonitorService.swift  # NWPathMonitor + probe + speed timer
│       ├── PopoverView.swift            # SwiftUI popover UI
│       ├── SpeedSparklineView.swift     # SwiftUI Canvas dual-series chart
│       ├── StatusBarController.swift    # NSStatusItem, popover & context menu
│       ├── StatusBarView.swift          # Native AppKit menu bar view
│       └── main.swift
├── Tests/
│   └── NetworkWidgetCoreTests/
│       └── NetworkWidgetCoreTests.swift
├── scripts/
│   └── build_app.sh
└── .github/workflows/
    └── ci.yml
```
