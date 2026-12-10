# Garmin Connect IQ Watch App (`watch/`)

> **Install from the Connect IQ Store:** [**Weekly Elevation on Garmin Connect IQ**](https://apps.garmin.com/en-US/apps/c23c846d-7448-458b-a5bb-6aadc444af61) (no SDK or compilation required — just deploy your free Worker via `uv run scripts/setup_worker.py` and paste the URL + token into Connect IQ Mobile Settings).

Multi-device Monkey C watch app (`minApiLevel="4.2.0"`, strict `-l 3` type checking, `Communications`, `Background`, and `ComplicationPublisher` permissions) focused strictly on viewing holistic Mon–Sun weekly elevation gain (outdoor + indoor):

- **Watch Face Complication (`ComplicationPublisher` + 30-min Background Sync):** Publishes your current Mon–Sun total weekly elevation (`ELEV`, formatted in `ft` or `m`) as a public Connect IQ Complication (`id="0"`, with Face It support) and refreshes automatically every 30 minutes in the background via `VertSyncServiceDelegate`.
- **Weekly Elevation Glance:** Mon–Sun Total, Outdoor (green), and Indoor (orange) elevation gain, dynamically sized with `dc.getFontHeight()` / `dc.getTextWidthInPixels()` across watch screens and auto-formatted in `ft` or `m` per watch settings.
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

## Package `.iq` for Private Connect IQ Beta (Wireless Updates & Settings)

Uploading as a **Beta App** in the Garmin Connect IQ Developer Portal keeps the app private to your own Garmin account (no public store review), enables wireless app updates, and unlocks the native **Settings** screen in Connect IQ Mobile (`api_url` + `api_token`) without ever touching USB / OpenMTP again.

1. Build the release multi-device `.iq` package using the standard (secret-free) `watch/monkey.jungle`:
   ```bash
   SDK=$(cat "$HOME/Library/Application Support/Garmin/ConnectIQ/current-sdk.cfg")
   "$SDK/bin/monkeyc" \
     -e \
     -f watch/monkey.jungle \
     -o watch/bin/WeeklyVert.iq \
     -y "$HOME/.garmin/developer_key.der" \
     -r \
     -l 3 \
     -w
   ```
2. Sign in to the [Garmin Connect IQ Developer Dashboard](https://apps.garmin.com/developer/upload) and click **Upload New App** (make sure the app is marked as a **Beta App**).
3. Upload `watch/bin/WeeklyVert.iq`, save, and install **Weekly Elevation** from your **Connect IQ Mobile** app on your phone (remove any previous USB-sideloaded `.prg` first if needed).
4. In **Connect IQ Mobile → My Device → My Apps → Weekly Elevation → Settings**, paste your Worker URL (`https://<your-worker>.workers.dev/v1/weekly-vert`) and `API_TOKEN`.
5. Open **Weekly Elevation** once on your watch to pull data and register the 30-minute background refresh, then customize your watch face to add the **Weekly Elevation** complication!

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
