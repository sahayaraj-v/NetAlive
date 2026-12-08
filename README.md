<div align="center">
  <img src="docs/assets/logo.png" alt="NetAlive Logo" width="128" height="128" />
  <h1>NetAlive</h1>
  <p><strong>Know instantly if your internet is truly alive — right from the macOS menu bar.</strong></p>
  <p>Real-time upload &amp; download speeds • Wi-Fi signal &amp; link diagnostics • Local open/active port manager • Start at Login</p>
</div>

> **Vibecoded Disclaimer:** This app was vibecoded with AI assistance. It's provided as-is for personal/experimental use—feel free to review the source, tweak it to your liking, or open an issue/PR if you spot any quirks!

---

## Preview

<div align="center">
  <img src="docs/assets/screenshot.png" alt="NetAlive macOS Menu Bar & Popover Screenshot" width="460" />
</div>

---

## Features

- **True Internet Reachability, Quality & Stability**
  - Combines Apple's `NWPathMonitor` with rolling, non-cached HTTPS probes (`captive.apple.com`, `1.1.1.1`, `connectivitycheck.gstatic.com`) to measure live latency (`ms`), jitter (`±ms`), intermittent drops, and Wi-Fi link capacity — distinguishing **Stable**, **Slow**, **Unstable**, **No Internet**, and **Offline** states without false-triggering when traffic is merely idle (`0 B/s`).
- **Calm, Jitter-Free Menu Bar Monitor (No Privacy-Dot Collision)**
  - Follows Apple's *"quiet when healthy, alert when broken"* convention: shows pure monochrome speeds when online & stable (never mimicking macOS's green Camera or orange Microphone privacy dots), and surfaces non-circular orange/red warning glyphs (`⚠` / `wifi.slash`) only when slow, unstable, or offline.
  - Reads BSD interface byte counters via `getifaddrs` with per-interface tracking, 32-bit counter wrap-around protection, sleep/wake gap handling, and loopback/AWDL/VPN tunnel filtering in fixed-width **Stacked** (`↑ / ↓`) or **Inline** (`↓  ↑`) layouts.
- **Wi-Fi Signal Strength & Connection Diagnostics**
  - Live 4-bar color-coded Wi-Fi signal indicator and RSSI (`dBm`) right in the header, plus a collapsible **Connection Diagnostics** card showing Signal Quality (`%`), Noise & SNR (`dB`), Wi-Fi Standard (`Wi-Fi 4/5/6/7`), Link Speed, Channel/Band/Width, Security, Local IPv4/IPv6, Router, DNS servers, Latency/Jitter, Stability, and `VPN` / `Metered` badges — with one-click clipboard copy.
- **Open & Active Local Ports Manager**
  - Collapsible **Open & Active Ports** inspector powered by `/usr/sbin/lsof` showing listening local servers (`:3000 node`, `:5432 postgres`, etc.) and active connections with protocol (`TCP`/`UDP`), process name, bind scope or remote peer, and `PID`.
  - Includes inline two-tap **Close** buttons on every row to gracefully terminate apps/servers (or `⌥`-click to force quit).
- **Start at Login**
  - Uses macOS 13+'s native `SMAppService.mainApp` API — no separate helper app bundle required.

---

## Requirements

- **macOS 13.0 (Ventura)** or later
- **Xcode 15+** or **Swift 5.9+ Command Line Tools** (only needed if building from source)

---

## Installation

### Option 1: Download Pre-Built App (GitHub Actions)

1. Open the latest passing run under the repository's [**Actions**](../../actions) tab.
2. Download the **`NetAlive-macOS`** artifact (`NetAlive-macOS.zip`) and unzip it.
3. Move **`NetAlive.app`** to `/Applications` and launch it:
   ```bash
   mv ~/Downloads/NetAlive.app /Applications/
   open /Applications/NetAlive.app
   ```

### Option 2: Build from Source

```bash
# 1. Compile release binary, package AppIcon.icns, and bundle build/NetAlive.app
./scripts/build_app.sh

# 2. Copy to /Applications (recommended so Start at Login registers cleanly with macOS)
cp -R build/NetAlive.app /Applications/

# 3. Launch NetAlive
open /Applications/NetAlive.app
```

---

## Usage Guide

### 1. Menu Bar Indicator

Once launched, **NetAlive** runs purely in the macOS menu bar (no Dock icon) using non-circular alert glyphs so it never conflicts with macOS Camera/Microphone privacy dots:

| Menu Bar Icon | Menu Bar Text | Meaning |
| :--- | :--- | :--- |
| *(None — quiet)* | Live `↑` / `↓` speeds | **Connected & Stable** — Healthy latency, low jitter, and solid link speed |
| 🟠 **`⚠`** *(orange triangle)* | Live `↑` / `↓` speeds | **Slow or Unstable** — Online, but experiencing high latency/jitter, probe drops, or weak Wi-Fi link speed (open popover for exact cause) |
| 🟠 **`⚠`** *(orange triangle)* | `No Net` | **No Internet** — Connected to Wi-Fi/Ethernet locally, but external internet is unreachable |
| 🔴 **`wifi.slash`** *(red)* | `Offline` | **Offline** — No active network interface |
| ⚪ **`⋯`** *(gray)* | `Checking` | **Checking…** — Verifying internet reachability after a network change |

- **Left-click** the menu bar item to toggle the **NetAlive** dropdown panel.
- **Right-click** the menu bar item for quick actions without opening the panel:
  - Toggle **Start at Login**
  - **Check Connection Now** (`⌘R`)
  - **Quit NetAlive** (`⌘Q`)

### 2. Throughput Cards & Activity Graph

- **Download & Upload Cards** display live transfer rates alongside cumulative **Session** totals since launch (or since clicking **Reset Totals**).
- **Activity Sparkline** plots the last 60 samples of download (blue shaded curve) and upload (purple curve) traffic, automatically scaled to the current window's peak throughput.
- Click the **`↻`** button in the top-right header anytime to trigger an immediate internet latency probe and diagnostics refresh.

### 3. Wi-Fi Signal & Connection Diagnostics

- When connected via Wi-Fi, the header displays your SSID (when available to macOS), a 4-bar signal meter, and live RSSI in `dBm`.
- Click **`▸ Connection Diagnostics`** to expand detailed link metrics:
  - **Wi-Fi Radio:** Signal (`dBm`, rating, `%`), Noise floor & SNR (`dB`), Link Speed (`Mbps`/`Gbps`), Standard (`Wi-Fi 4/5/6/7`), Channel (`2.4 / 5 / 6 GHz` & channel width), and Security mode.
  - **Routing & Addressing:** Active BSD interface (`en0`, etc.), Local IPv4, IPv6, Router/Gateway, DNS servers, latency, and capability pills (`IPv4`, `IPv6`, `VPN`, `Metered`, `Low Data`).
  - Click the **Copy** icon (`⧉`) on the right of the header to copy a plain-text diagnostic summary to your clipboard.

### 4. Open & Active Ports (Inspect & Close Processes)

- Click **`▸ Open & Active Ports`** to scan local TCP and UDP sockets owned by your user session:
  - **Open** — Listening local ports (dev servers, databases, local daemons) sorted by port number.
  - **Active** — Established outbound/inbound network connections showing `→ remote_ip:port`.
  - **All** — Combined view of all listening and active sockets.
- **Closing an Application / Port:**
  1. Click the **`×`** button on any port row to arm confirmation (turns into a red **`Close`** pill for 3.5 seconds).
  2. Click **`Close`** to gracefully quit the owning app (`NSRunningApplication.terminate()` for GUI apps, `SIGTERM` for CLI processes).
  3. Hold **`Option (⌥)`** while clicking **`Close`** to **Force Quit** (`forceTerminate()` / `SIGKILL`) an unresponsive process.
- Use the **`↻`** button to rescan immediately or **`⧉`** to copy the currently filtered port table as TSV text.

### 5. Preferences & Shortcuts

- **Start at Login:** Registers `NetAlive.app` in **System Settings → General → Login Items** (if macOS requires approval, an inline link opens Login Items directly).
- **Menu Bar:** Switch between **Stacked** (compact two-line `↑ / ↓`) and **Inline** (single-line `↓  ↑`).
- **Units:** Choose **B/s** (`B/s`, `KB/s`, `MB/s`, `GB/s`, base-1024) or **b/s** (`bps`, `Kbps`, `Mbps`, `Gbps`, base-1000).
- **Refresh:** Set throughput sampling cadence to **1s**, **2s**, or **5s**.

| Action | Shortcut / Gesture |
| :--- | :--- |
| Open / Close Panel | **Left-click** menu bar widget |
| Quick Context Menu | **Right-click** menu bar widget |
| Dismiss Open Panel | **`Esc`** or click anywhere outside |
| Graceful Quit Port Process | Click **`×`**, then click **`Close`** |
| Force Quit Port Process | Click **`×`**, then **`⌥ + Click Close`** |

---

## Development

```bash
# Run directly during development
swift run NetAlive

# Run the unit test suite
swift test
```

> **Note:** macOS's `SMAppService` requires running the packaged `NetAlive.app` bundle (ideally from `/Applications`) to toggle **Start at Login**.

## Project Structure

```text
├── Package.swift
├── Resources/
│   ├── AppIcon.png                          # 1024×1024 master macOS squircle icon
│   ├── AppIcon.iconset/                     # Pre-rendered 16px–1024px Retina iconset
│   └── Info.plist                           # LSUIElement = true (menu-bar-only app)
├── docs/assets/
│   ├── logo.png                             # README app logo
│   └── screenshot.png                       # 2x Retina UI screenshot
├── Sources/
│   ├── NetworkWidgetCore/                   # Platform-independent testable core
│   │   ├── AppSettings.swift                # UserDefaults-backed preferences
│   │   ├── ConnectionQualityEvaluator.swift # Rolling latency/jitter/drop & link quality scorer
│   │   ├── LocalPortParser.swift            # lsof machine-readable parser & models
│   │   ├── Models.swift                     # Connectivity, signal, diagnostics & speed types
│   │   ├── SpeedCalculator.swift            # Per-interface rate & 32-bit wrap-around math
│   │   ├── SpeedFormatter.swift             # B/s, b/s, and session total formatting
│   │   └── SpeedHistory.swift               # Rolling window for sparkline chart
│   └── NetAlive/                            # Native macOS AppKit + SwiftUI app
│       ├── AppDelegate.swift
│       ├── ConnectionDiagnosticsReader.swift # CoreWLAN + getifaddrs + SystemConfiguration
│       ├── InterfaceCounterReader.swift     # Darwin getifaddrs byte counter reader
│       ├── InternetProbe.swift              # Active HTTPS reachability & latency probe
│       ├── LaunchAtLoginManager.swift       # SMAppService.mainApp wrapper
│       ├── LocalPortsReader.swift           # /usr/sbin/lsof socket scanner
│       ├── NetworkMonitorService.swift      # Central coordinator & timers
│       ├── PopoverView.swift                # SwiftUI dropdown panel UI
│       ├── ProcessTerminator.swift          # Graceful & force process termination
│       ├── SignalBarsView.swift             # 4-bar Wi-Fi signal indicator
│       ├── SpeedSparklineView.swift         # SwiftUI Canvas dual-series chart
│       ├── StatusBarController.swift        # NSStatusItem, pinned panel & context menu
│       ├── StatusBarView.swift              # Fixed-width native AppKit menu bar view
│       └── main.swift
├── Tests/
│   └── NetworkWidgetCoreTests/
│       └── NetworkWidgetCoreTests.swift
├── scripts/
│   └── build_app.sh
└── .github/workflows/
    └── ci.yml
```
