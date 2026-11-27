<p align="center"><img src="Support/AppIcon.png" width="128" alt="EarWatch app icon"></p>

# EarWatch

A native macOS app (macOS 26+) for the live view of a WiFi ear camera ("AIR-ES" / Y38, vendor app AIR-Look). It replaces the vendor's Android app.

Join the ear camera's WiFi (`AIR-ES-…`) and EarWatch connects by itself. It shows the live view in a round field of view, keeps "up" up using the ear camera's orientation sensor, and saves photos (JPEG) and recordings (MP4) to `~/Pictures/EarWatch`.

## Build and run

```sh
make test   # unit tests (Swift Testing)
make app    # build/EarWatch.app (release build, ad-hoc signed)
make run    # build and open the app
```

On first launch macOS asks for local network access. EarWatch needs it to reach the ear camera.

## Keyboard

| Key | Action |
|---|---|
| Space | Photo |
| R | Start/stop recording |
| L | Rotation lock |
| U | Set upright |
| 0 | Reset rotation |
| ⌘+ / ⌘- | Zoom in/out |
| M | Mirror |

## Layout

- `Sources/EarWatchCore`: pure core with no UI or networking frameworks.
  - `EarCameraSession`: the sans-IO protocol session (datagrams and ticks in, datagrams and events out).
  - `LiveViewState`: rotation and adjustments, as a reducer.
- `Sources/EarWatch`: thin adapters (UDP transport, Core Image renderer, photo/recording writers, persistence) and the SwiftUI app.
- `docs/research`: notes on the ear camera's protocol. `docs/adr`: decisions; in particular, EarWatch never sends device-altering commands (ADR 0001).
