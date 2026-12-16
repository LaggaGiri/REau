# REau

**Low-power motorcycle navigation for the Royal Enfield Tripper dash — with the phone screen off.** A native iOS app for the **Himalayan 450** and **Guerrilla 450**, derived from Cairn.

Cairn renders a map/navigation view **off-screen**, hardware-encodes it to **H.264**, and streams it to the bike's round **Tripper TFT dash** over Wi-Fi — so the phone screen can stay **off** the whole ride (saving battery and avoiding thermal throttling). It's an independent Swift port of the Android projects [NorthStar](https://github.com/adityadasika21/NorthStar) / [OpenDash](https://github.com/subtlesayak/open-dash).

> ⚠️ Independent, community project. **Not affiliated with, endorsed by, or supported by Royal Enfield.** The dash link is unofficial — it only streams video to the dash display and reads joystick input; it never touches the ECU, engine, or brakes. Use at your own risk. Validated against firmware **11.63**; other firmwares may differ.

---

## How it works

```
Destination (MapKit search) ─▶ route (OSRM) ─▶ off-screen render (MapLibre + CoreGraphics)
                                                       │
                                          VideoToolbox H.264 (hardware)
                                                       │
                                              RTP over UDP :5000
                                                       ▼
                                                  Tripper Dash
        (K1G control plane over UDP :2000 · RSA-1024 + AES-256 auth)
```

## Features

- **Navigation** — destination search (keyless MapKit), OSRM routing, turn-by-turn with distance-to-turn / ETA, automatic off-route rerouting, joystick zoom, on-device voice guidance (off / chime / full).
- **Live dash map** — MapLibre + OpenFreeMap basemap (keyless) rendered off-screen, with the route + position overlaid; falls back to a line-only view when offline.
- **Idle wallpaper** — up to 5 image / GIF / video wallpapers projected to the dash while idle, joystick-cycled, with crop/fit controls.
- **Garage** — vehicles, maintenance log with service-interval due flags, PUC / insurance expiry reminders (local notifications).
- **Fuel** — fill-ups with automatic mileage (km/l).
- **Expenses** — multi-category tracking with monthly / all-time totals.
- **Rides** — ride history (auto-recorded during navigation).
- **Ride metrics + GPX** — distance, elapsed time, GPS speed statistics and an on-device track export after navigation.

## Tech

- **Swift / SwiftUI**, iOS 16+
- **VideoToolbox** hardware H.264 → custom RFC 6184 RTP packetizer → UDP
- **MapLibre Native** + **OpenFreeMap** (keyless); **OSRM** routing
- **Security framework** (RSA-1024) + **CommonCrypto** (AES-256) for the dash handshake
- **CoreLocation** background mode keeps streaming alive with the screen off

## Running from Xcode

### Prerequisites

- macOS with **Xcode 16+**
- **[XcodeGen](https://github.com/yonaskolb/XcodeGen)** — `brew install xcodegen` (the `.xcodeproj` is generated from `project.yml`, not committed)
- An **Apple ID** added to Xcode (**Settings ▸ Accounts**) for signing
- To actually use the dash: an iPhone **and** a Royal Enfield Himalayan 450 / Guerrilla 450 with a Tripper dash

### Steps

1. **Clone and generate the project:**
   ```bash
   brew install xcodegen
    git clone https://github.com/ashifkhn/Cairn.git REau
    cd REau
   xcodegen generate
   open Cairn.xcodeproj
   ```
   Re-run `xcodegen generate` whenever you add or remove files.

2. **Let Swift Package Manager resolve dependencies.** On first open, Xcode fetches **MapLibre** (used for the dash basemap). Wait for "Package Resolution" to finish (**File ▸ Packages ▸ Resolve Package Versions** if needed).

3. **Set signing.** Select the **REauHimalayan** target ▸ **Signing & Capabilities**:
   - Enable **Automatically manage signing**
   - Pick your **Team** (a free personal Apple ID works)
    - The current bundle id is `com.reau.himalayan`; change it in `project.yml` if unavailable in your account.

4. **Choose a run destination** (toolbar):
   - **Simulator** — the UI and the standalone features (Garage, Fuel, Expenses, Wallpaper, Navigate) run here. The dash link and screen-off streaming need a real device.
   - **Your iPhone** — required to connect to the dash. On the first run, trust the developer certificate on the phone under **Settings ▸ General ▸ VPN & Device Management**.

5. **Build & run** with **⌘R**. Run the unit tests with **⌘U**.

### Using it with the dash (on-device)

1. On the iPhone, join your dash's **`RE_…`** network in **Settings ▸ Wi-Fi** (password `12345678`).
2. Open REau ▸ **Dash** tab, type the exact SSID, and tap **Connect + authenticate** — it authenticates over unicast and starts projection.
3. Grant **Always** location (powers screen-off streaming and navigation) and allow notifications (for expiry reminders).

### Signing notes

- **Free Personal Team:** plan on manual Wi-Fi join in iOS Settings and unicast. Free provisioning is for development installs, not TestFlight/App Store distribution, and requires periodic re-signing/reinstalling.
- **Paid Apple Developer Program:** needed for TestFlight and broader distribution. Hotspot configuration still requires the matching app capability/profile; UDP multicast/broadcast has a separate Apple approval requirement. The app currently defaults to manual Wi-Fi + unicast.

## Status

The standalone features (Garage, Fuel, Expenses, Wallpaper), navigation shell, GPS ride recorder and GPX export are implemented. Swift/XCTest runs require macOS and have not yet run for the REau changes. The dash streaming path requires **hardware-in-the-loop validation on a real bike** — maneuver glyph codes and joystick button codes still need on-bike capture. Online map search/routing is disabled until the rider explicitly allows its Apple Maps, OSRM and OpenFreeMap data requests. See [`IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md) for the architecture and roadmap.

## License

[Apache License 2.0](LICENSE). REau is derived from Cairn; retain `LICENSE` and `NOTICE`. Protocol understanding is cross-checked against the open-source [NorthStar](https://github.com/adityadasika21/NorthStar), [OpenDash](https://github.com/subtlesayak/open-dash), and [better-dash](https://github.com/norbertFeron/better-dash) projects (also Apache-2.0); see [`NOTICE`](NOTICE).
