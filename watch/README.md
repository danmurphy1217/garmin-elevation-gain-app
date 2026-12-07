# Garmin Connect IQ Watch App (`watch/`)

Multi-device Monkey C watch app (`minApiLevel="4.2.0"`, strict `-l 3` type checking) providing:

- **Weekly Vert Glance:** Mon–Sun Total, Outdoor, and Indoor elevation gain (auto-formatted in `ft` or `m` per watch settings).
- **Full View — Page 1 (`WeeklyHistoryView`):** Week-over-week stacked bar chart (outdoor + indoor) for the last 6 weeks. Press **Down** for Page 2, **Start** to record a Stair Stepper workout, or **Menu** to refresh.
- **Full View — Page 2 (`SportBreakdownView`):** Current week's per-sport breakdown + sync date.
- **Stair Stepper Recorder (`StairRecorderView` + `FloorsPickerView`):** Saves natively as `Stair Stepper` (`SPORT_FITNESS_EQUIPMENT` / `SUB_SPORT_STAIR_CLIMBING`). On **Stop → Save (Enter Floors)**, pops up a Floors Climbed picker (Up/Down adjusts floors, Menu toggles `±1` / `±10`, Start saves) and writes `indoor_ascent_m` (`fieldId=0`) and `floors_climbed` (`fieldId=1`) to the FIT session via `FitContributor`.

## Prerequisites

1. Install Garmin Connect IQ SDK Manager (SDK 4.2+) and download your watch device (e.g., `enduro3`, `fenix8solar51mm`, `fenix7`).
2. Generate a local signing key outside the repository:
   ```bash
   mkdir -p ~/.garmin
   openssl genrsa -out ~/.garmin/developer_key.pem 4096
   openssl pkcs8 -topk8 -inform PEM -outform DER -in ~/.garmin/developer_key.pem -out ~/.garmin/developer_key.der -nocrypt
   ```

## Build & Run Unit Tests

```bash
SDK=$(cat "$HOME/Library/Application Support/Garmin/ConnectIQ/current-sdk.cfg")

# Build for Enduro 3 (or fenix8solar51mm / fenix7 / fenix847mm)
"$SDK/bin/monkeyc" \
  -f watch/monkey.jungle \
  -o watch/bin/WeeklyVert.prg \
  -y "$HOME/.garmin/developer_key.der" \
  -d enduro3 \
  -l 3 \
  -w

# Build with unit tests enabled
"$SDK/bin/monkeyc" \
  -f watch/monkey.jungle \
  -o watch/bin/WeeklyVert-test.prg \
  -y "$HOME/.garmin/developer_key.der" \
  -d fenix8solar51mm \
  -l 3 \
  --unit-test
```

## Sideload to Your Watch Over USB

1. Build `watch/bin/WeeklyVert.prg` targeting your watch model (e.g. `-d enduro3`).
2. Connect your watch over USB (on macOS, use Android File Transfer / OpenMTP for MTP devices like Enduro 3).
3. Copy `watch/bin/WeeklyVert.prg` into `GARMIN/Apps/` on the watch.
4. Configure **Worker API URL** (`https://<your-worker>.workers.dev/v1/weekly-vert`) and **API Bearer Token** (`API_TOKEN`) in the Connect IQ mobile app settings (or Simulator → File → Edit Persistent Storage → Edit Application.Properties Data).
