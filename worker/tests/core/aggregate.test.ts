import { describe, expect, it } from "vitest";
import { aggregateWeeklyVert } from "@/core/aggregate";
import { buildActivity, buildStairStepperActivity } from "@tests/factories/activityFactory";

const NY_TZ = "America/New_York";

describe("aggregateWeeklyVert", () => {
  it("splits outdoor and indoor ascent across Mon-Sun weeks and builds sorted by_sport breakdown", () => {
    // Explicit clock: Sunday 2026-12-06 16:00 EST (21:00 UTC) -> week is 2026-11-30..2026-12-06.
    const summary = aggregateWeeklyVert({
      nowUtcIso: "2026-12-06T21:00:00Z",
      timezone: NY_TZ,
      weekCount: 3,
      activities: [
        buildActivity({
          activityId: "1",
          sport: "trail_running",
          startTimeUtc: "2026-12-02T14:00:00Z",
          nativeElevationGainM: 700,
        }),
        buildActivity({
          activityId: "2",
          sport: "trail_running",
          startTimeUtc: "2026-12-05T15:00:00Z",
          nativeElevationGainM: 420,
        }),
        buildStairStepperActivity({
          activityId: "3",
          startTimeUtc: "2026-12-06T19:00:00Z",
          floorsClimbed: 40,
          nativeElevationGainM: 0,
        }),
        buildActivity({
          activityId: "4",
          sport: "strength_training",
          startTimeUtc: "2026-12-06T18:00:00Z",
          nativeElevationGainM: null,
        }),
        buildActivity({
          activityId: "5",
          sport: "hiking",
          startTimeUtc: "2026-11-28T16:00:00Z",
          nativeElevationGainM: 900,
        }),
      ],
    });

    expect(summary.schema_version).toBe(1);
    expect(summary.week_starts_on).toBe("monday");
    expect(summary.current_week).toEqual({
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
    });
    expect(summary.weeks).toEqual([
      { start_date: "2026-11-30", total_m: 1241.9, outdoor_m: 1120, indoor_m: 121.9 },
      { start_date: "2026-11-23", total_m: 900, outdoor_m: 900, indoor_m: 0 },
      { start_date: "2026-11-16", total_m: 0, outdoor_m: 0, indoor_m: 0 },
    ]);
  });

  it("buckets Sunday 23:55 local vs Monday 00:05 local into adjacent weeks even when UTC date has rolled over", () => {
    // Clock: Monday 2026-12-07 09:00 EST (14:00 UTC) -> current week starts 2026-12-07.
    const lateSundayLocal = buildActivity({
      activityId: "sun-late",
      sport: "running",
      // 2026-12-06 23:55 EST = 2026-12-07 04:55 UTC (already Monday in UTC, still Sunday in NY).
      startTimeUtc: "2026-12-07T04:55:00Z",
      nativeElevationGainM: 300,
    });
    const earlyMondayLocal = buildActivity({
      activityId: "mon-early",
      sport: "running",
      // 2026-12-07 00:05 EST = 2026-12-07 05:05 UTC.
      startTimeUtc: "2026-12-07T05:05:00Z",
      nativeElevationGainM: 150,
    });

    const summary = aggregateWeeklyVert({
      nowUtcIso: "2026-12-07T14:00:00Z",
      timezone: NY_TZ,
      weekCount: 2,
      activities: [lateSundayLocal, earlyMondayLocal],
    });

    expect(summary.weeks).toEqual([
      { start_date: "2026-12-07", total_m: 150, outdoor_m: 150, indoor_m: 0 },
      { start_date: "2026-11-30", total_m: 300, outdoor_m: 300, indoor_m: 0 },
    ]);
    // Both workouts are within the last 7 days even though they span two Mon-Sun weeks.
    expect(summary.rolling_7d).toEqual({
      total_m: 450,
      outdoor_m: 450,
      indoor_m: 0,
    });
  });

  it("handles DST spring-forward and fall-back boundaries cleanly in America/New_York", () => {
    // Fall-back day in NY is Sunday 2026-11-01.
    // Clock: Monday 2026-11-02 12:00 EST (17:00 UTC).
    const beforeFallback = buildActivity({
      activityId: "dst-sun",
      // 2026-11-01 23:30 EST = 2026-11-02 04:30 UTC (still Sunday in NY after fallback).
      startTimeUtc: "2026-11-02T04:30:00Z",
      nativeElevationGainM: 500,
    });
    const mondayMorning = buildActivity({
      activityId: "dst-mon",
      // 2026-11-02 06:00 EST = 2026-11-02 11:00 UTC.
      startTimeUtc: "2026-11-02T11:00:00Z",
      nativeElevationGainM: 200,
    });

    const summary = aggregateWeeklyVert({
      nowUtcIso: "2026-11-02T17:00:00Z",
      timezone: NY_TZ,
      weekCount: 2,
      activities: [beforeFallback, mondayMorning],
    });

    expect(summary.weeks).toEqual([
      { start_date: "2026-11-02", total_m: 200, outdoor_m: 200, indoor_m: 0 },
      { start_date: "2026-10-26", total_m: 500, outdoor_m: 500, indoor_m: 0 },
    ]);
  });

  it("handles Dec 31 / Jan 1 year boundary within the same Mon-Sun week", () => {
    // 2025-12-29 is Monday; 2025-12-31 is Wednesday; 2026-01-01 is Thursday; 2026-01-04 is Sunday.
    const summary = aggregateWeeklyVert({
      nowUtcIso: "2026-01-02T18:00:00Z",
      timezone: NY_TZ,
      weekCount: 2,
      activities: [
        buildActivity({
          activityId: "nye",
          startTimeUtc: "2025-12-31T20:00:00Z",
          nativeElevationGainM: 400,
        }),
        buildActivity({
          activityId: "nyd",
          startTimeUtc: "2026-01-01T15:00:00Z",
          nativeElevationGainM: 600,
        }),
      ],
    });

    expect(summary.current_week.start_date).toBe("2025-12-29");
    expect(summary.current_week.end_date).toBe("2026-01-04");
    expect(summary.current_week.total_m).toBe(1000);
  });

  it("deduplicates repeated activityIds and ignores activities newer than nowUtcIso", () => {
    const dupA = buildActivity({
      activityId: "same-id",
      startTimeUtc: "2026-12-03T15:00:00Z",
      nativeElevationGainM: 250,
    });
    const dupB = buildActivity({
      activityId: "same-id",
      startTimeUtc: "2026-12-03T15:00:00Z",
      nativeElevationGainM: 250,
    });
    const afterClock = buildActivity({
      activityId: "future-relative-to-clock",
      startTimeUtc: "2026-12-05T15:00:00Z",
      nativeElevationGainM: 999,
    });

    const summary = aggregateWeeklyVert({
      nowUtcIso: "2026-12-04T12:00:00Z",
      timezone: NY_TZ,
      weekCount: 1,
      activities: [dupA, dupB, afterClock],
    });

    expect(summary.current_week.total_m).toBe(250);
    expect(summary.current_week.activity_count).toBe(1);
  });

  it("handles DST spring-forward boundary cleanly in America/New_York", () => {
    // Spring-forward day in NY is Sunday 2026-03-08 (2:00 AM jumps to 3:00 AM EDT, UTC-4).
    const lateSundayEdt = buildActivity({
      activityId: "spring-sun",
      // 2026-03-08 23:30 EDT = 2026-03-09 03:30 UTC (still Sunday in NY).
      startTimeUtc: "2026-03-09T03:30:00Z",
      nativeElevationGainM: 350,
    });
    const earlyMondayEdt = buildActivity({
      activityId: "spring-mon",
      // 2026-03-09 00:15 EDT = 2026-03-09 04:15 UTC (Monday in NY).
      startTimeUtc: "2026-03-09T04:15:00Z",
      nativeElevationGainM: 120,
    });

    const summary = aggregateWeeklyVert({
      nowUtcIso: "2026-03-09T14:00:00Z",
      timezone: NY_TZ,
      weekCount: 2,
      activities: [lateSundayEdt, earlyMondayEdt],
    });

    expect(summary.weeks).toEqual([
      { start_date: "2026-03-09", total_m: 120, outdoor_m: 120, indoor_m: 0 },
      { start_date: "2026-03-02", total_m: 350, outdoor_m: 350, indoor_m: 0 },
    ]);
  });

  it("excludes activities exactly 7 days old from rolling_7d while including 1 second newer", () => {
    const exactCutoff = buildActivity({
      activityId: "exact-7d",
      startTimeUtc: "2026-11-30T14:00:00Z",
      nativeElevationGainM: 500,
    });
    const insideWindow = buildActivity({
      activityId: "inside-7d",
      startTimeUtc: "2026-11-30T14:00:01Z",
      nativeElevationGainM: 250,
    });

    const summary = aggregateWeeklyVert({
      nowUtcIso: "2026-12-07T14:00:00Z",
      timezone: NY_TZ,
      weekCount: 2,
      activities: [exactCutoff, insideWindow],
    });

    expect(summary.rolling_7d.total_m).toBe(250);
  });

  it("rejects invalid timezone, invalid clock, and out-of-range weekCount", () => {
    expect(() =>
      aggregateWeeklyVert({
        nowUtcIso: "2026-12-07T14:00:00Z",
        timezone: "Mars/Olympus_Mons",
        activities: [],
      }),
    ).toThrow();

    expect(() =>
      aggregateWeeklyVert({
        nowUtcIso: "not-a-timestamp",
        timezone: NY_TZ,
        activities: [],
      }),
    ).toThrow(/Invalid nowUtcIso/);

    expect(() =>
      aggregateWeeklyVert({
        nowUtcIso: "2026-12-07T14:00:00Z",
        timezone: NY_TZ,
        weekCount: 0,
        activities: [],
      }),
    ).toThrow(/weekCount/);

    expect(() =>
      aggregateWeeklyVert({
        nowUtcIso: "2026-12-07T14:00:00Z",
        timezone: NY_TZ,
        weekCount: 53,
        activities: [],
      }),
    ).toThrow(/weekCount/);
  });

  it("returns contiguous zero-filled weeks when there are no activities", () => {
    const summary = aggregateWeeklyVert({
      nowUtcIso: "2026-12-07T14:00:00Z",
      timezone: NY_TZ,
      weekCount: 4,
      activities: [],
    });

    expect(summary.current_week.total_m).toBe(0);
    expect(summary.current_week.by_sport).toEqual([]);
    expect(summary.weeks).toHaveLength(4);
    expect(summary.weeks.map((w) => w.start_date)).toEqual([
      "2026-12-07",
      "2026-11-30",
      "2026-11-23",
      "2026-11-16",
    ]);
  });

  it("excludes resort skiing lift ascent from weekly totals and by_sport while keeping backcountry skiing", () => {
    const summary = aggregateWeeklyVert({
      nowUtcIso: "2026-12-17T14:00:00Z",
      timezone: NY_TZ,
      weekCount: 2,
      activities: [
        buildActivity({
          activityId: "resort-1",
          sport: "resort_skiing",
          startTimeUtc: "2026-12-16T16:00:00Z",
          nativeElevationGainM: 3048,
        }),
        buildActivity({
          activityId: "bc-1",
          sport: "backcountry_skiing",
          startTimeUtc: "2026-12-15T15:00:00Z",
          nativeElevationGainM: 850,
        }),
        buildStairStepperActivity({
          activityId: "stair-1",
          startTimeUtc: "2026-12-14T18:00:00Z",
          nativeElevationGainM: 161.5,
          floorsClimbed: 53,
        }),
      ],
    });

    expect(summary.current_week.outdoor_m).toBe(850);
    expect(summary.current_week.indoor_m).toBe(161.5);
    expect(summary.current_week.total_m).toBe(1011.5);
    expect(summary.current_week.activity_count).toBe(2);
    expect(summary.current_week.by_sport.map((s) => s.sport)).toEqual([
      "backcountry_skiing",
      "stair_climbing",
    ]);
    expect(summary.rolling_7d.outdoor_m).toBe(850);
  });
});
