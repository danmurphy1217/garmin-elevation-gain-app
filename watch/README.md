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

## Local Sideload & Simulator Configuration (Gitignored)

Raw USB-sideloaded `.prg` files on a physical Garmin watch do not expose Connect IQ Mobile's App Settings UI (only Connect IQ Store / private Beta installs do), and CLI `monkeydo` does not upload `-settings.json` to the Simulator's App Settings Editor.

To bake your Worker URL and `API_TOKEN` locally into your `.prg` without ever committing secrets:

1. Create `watch/resources-local/settings/properties.xml` (gitignored):
   ```xml
   <properties>
       <property id="api_url" type="string">https://your-worker.workers.dev/v1/weekly-vert</property>
       <property id="api_token" type="string">YOUR_API_TOKEN</property>
       <property id="step_height_cm" type="number">20</property>
   </properties>
   ```
2. Create `watch/local.jungle` (gitignored):
   ```ini
   base.resourcePath = resources;resources-local
   ```
3. Build using both jungle files:
   ```bash
   SDK=$(cat "$HOME/Library/Application Support/Garmin/ConnectIQ/current-sdk.cfg")
   "$SDK/bin/monkeyc" \
     -f "watch/monkey.jungle;watch/local.jungle" \
     -o watch/bin/WeeklyVert-enduro3.prg \
     -y "$HOME/.garmin/developer_key.der" \
     -d enduro3 \
     -l 3 \
     -w
   ```
   Then run in the Simulator (`"$SDK/bin/monkeydo" "$PWD/watch/bin/WeeklyVert-enduro3.prg" enduro3`) or copy `watch/bin/WeeklyVert-enduro3.prg` into `GARMIN/Apps/` on your watch over USB (on macOS, use OpenMTP or Android File Transfer for MTP devices like Enduro 3).

> **Note:** Standard builds (`-f watch/monkey.jungle`) use `watch/resources-defaults/settings/properties.xml` with empty defaults so Connect IQ Store / private Beta installs configure `api_url` and `api_token` cleanly through Connect IQ Mobile settings.
