import type { GarminTokenState, SyncRunResult } from "@/contracts/garmin";
import {
  GarminTokenStateSchema,
  SyncRunResultSchema,
} from "@/contracts/garmin";
import {
  SCHEMA_VERSION,
  WEEK_STARTS_ON,
  WeeklyVertSummarySchema,
  type WeeklyVertSummary,
} from "@/contracts/weeklyVert";

export const TEST_AES_KEY_BASE64 = "MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY=";
export const TEST_ALT_AES_KEY_BASE64 = "ZmVkY2JhOTg3NjU0MzIxMGZlZGNiYTk4NzY1NDMyMTA=";

export function buildGarminTokenState(
  overrides: Partial<GarminTokenState> = {},
): GarminTokenState {
  return GarminTokenStateSchema.parse({
    di_token: "redacted-access-token",
    di_refresh_token: "redacted-refresh-token",
    di_client_id: "redacted-client-id",
    ...overrides,
  });
}

export function buildWeeklyVertSummary(
  overrides: Partial<WeeklyVertSummary> = {},
): WeeklyVertSummary {
  return WeeklyVertSummarySchema.parse({
    schema_version: SCHEMA_VERSION,
    generated_at: "2026-12-06T21:15:00Z",
    timezone: "America/New_York",
    week_starts_on: WEEK_STARTS_ON,
    current_week: {
      start_date: "2026-11-30",
      end_date: "2026-12-06",
      total_m: 1241.9,
      outdoor_m: 1120,
      indoor_m: 121.9,
      activity_count: 3,
      by_sport: [
        {
          sport: "trail_running",
          label: "Trail Run",
          ascent_m: 1120,
          is_indoor: false,
          count: 2,
        },
        {
          sport: "stair_climbing",
          label: "Stair Stepper",
          ascent_m: 121.9,
          is_indoor: true,
          count: 1,
        },
      ],
    },
    rolling_7d: {
      total_m: 1241.9,
      outdoor_m: 1120,
      indoor_m: 121.9,
    },
    weeks: [
      { start_date: "2026-11-30", total_m: 1241.9, outdoor_m: 1120, indoor_m: 121.9 },
      { start_date: "2026-11-23", total_m: 900, outdoor_m: 900, indoor_m: 0 },
    ],
    ...overrides,
  });
}

export function buildSyncRunResult(
  overrides: Partial<SyncRunResult> = {},
): SyncRunResult {
  return SyncRunResultSchema.parse({
    synced_at: "2026-12-07T14:00:00Z",
    activities_fetched: 5,
    patched_count: 1,
    patch_failed_count: 0,
    current_week_total_m: 1241.9,
    tokens_refreshed: false,
    ...overrides,
  });
}
