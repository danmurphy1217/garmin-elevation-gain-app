# Garmin Connect IQ Watch App (`watch/`)

Multi-device Monkey C watch app (`minApiLevel="4.2.0"`, strict `-l 3` type checking, `Communications` permission only) focused strictly on viewing holistic Mon–Sun weekly elevation gain (outdoor + indoor):

- **Weekly Vert Glance:** Mon–Sun Total, Outdoor (green), and Indoor (orange) elevation gain, dynamically sized with `dc.getFontHeight()` / `dc.getTextWidthInPixels()` across watch screens and auto-formatted in `ft` or `m` per watch settings.
- **Full View — Page 1 (`WeeklyHistoryView`):** Week-over-week stacked bar chart (uniform green Outdoor + orange Indoor across the last 6 weeks) with peak scale label. **Tap any bar** (or press **Start** on non-touch watches) to inspect that week's exact total, Outdoor, and Indoor vert; swipe up / press **Down** for Page 2; long-press **Menu** to refresh.
- **Full View — Page 2 (`SportBreakdownView`):** Current week's per-sport breakdown + sync date.

Record Stair Stepper workouts normally through Garmin's built-in **Activities → Stair Stepper** flow — the Cloudflare Worker patches indoor elevation automatically on sync.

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
