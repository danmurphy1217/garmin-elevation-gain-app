# Alpine Elevation Watch Face (`watchface/`)

Editorial Field Ledger multi-device Garmin Connect IQ `watchface` (`minApiLevel="4.2.0"`, strict `-l 3` type checking) built with bespoke bitmap typography (zero Garmin stock fonts):

- **Top Rim:** Smooth continuous curved battery arc + custom lightning bolt & `%`.
- **Editorial Header & Time:** Custom `DINAlternate-Bold` date (`MON. 07 DEC`) over chunky `AvenirNext-Heavy` time (with subtle `AM`/`PM` in 12-hour mode, clean in 24-hour mode).
- **Field-Ledger Rows:**
  - `ELEV. GAIN`: live Mon–Sun elevation gain subscribed to our **Weekly Elevation** Complication (press-and-hold on this row launches directly into the Weekly Elevation app).
  - `WEEKLY DIST`: Mon–Sun total distance across all activities from on-watch `UserProfile.getUserActivityHistory()` (auto-formatted in `MI` or `KM`).
  - `HEART RATE` *(optional, off by default)*: live BPM from `Activity` / `ActivityMonitor`—toggle **Show Heart Rate** in Connect IQ Settings.
- **Bottom Halftone Solar Horizon:** High-visibility dot-matrix texture with automatic next Sunrise (`↑`) / Sunset (`↓`) time (press-and-hold to flip) and a curved solar arc whose hollow circle tracks the sun's live position across today's daylight window.
- **3 Built-in Dial Themes (Connect IQ Settings):** `Stealth Dark`, `E-Ink Paper`, and `Alpine White`.

## Build, Test & Package

```bash
SDK=$(cat "$HOME/Library/Application Support/Garmin/ConnectIQ/current-sdk.cfg")

# Build for Enduro 3 (or fenix7 / fenix847mm / vivoactive5)
"$SDK/bin/monkeyc" \
  -f watchface/monkey.jungle \
  -o watchface/bin/AlpineElevation-enduro3.prg \
  -y "$HOME/.garmin/developer_key.der" \
  -d enduro3 \
  -l 3 \
  -w

# Run unit tests in Simulator
"$SDK/bin/monkeyc" \
  -f watchface/monkey.jungle \
  -o watchface/bin/AlpineElevation-test.prg \
  -y "$HOME/.garmin/developer_key.der" \
  -d enduro3 \
  -l 3 \
  --unit-test
"$SDK/bin/monkeydo" "$PWD/watchface/bin/AlpineElevation-test.prg" enduro3 -t

# Package multi-device .iq for Connect IQ Store / Private Beta
"$SDK/bin/monkeyc" \
  -e \
  -f watchface/monkey.jungle \
  -o watchface/bin/AlpineElevation.iq \
  -y "$HOME/.garmin/developer_key.der" \
  -r \
  -l 3 \
  -w
```
