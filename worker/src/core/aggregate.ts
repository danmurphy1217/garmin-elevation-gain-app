import {
  SCHEMA_VERSION,
  WEEK_STARTS_ON,
  WeeklyVertSummarySchema,
  type NormalizedActivity,
  type SportBreakdown,
  type WeekBucket,
  type WeeklyVertSummary,
} from "../contracts/weeklyVert";
import { addDaysToLocalDate, createLocalDateFormatter, getMondayOfWeek } from "./calendar";
import { getSportLabel, resolveActivityAscent, type AscentResolutionOptions } from "./elevation";

const ROLLING_7D_MS = 7 * 24 * 60 * 60 * 1000;
const DEFAULT_WEEK_COUNT = 8;
const MAX_WEEK_COUNT = 52;

export interface AggregateWeeklyVertInput {
  activities: readonly NormalizedActivity[];
  nowUtcIso: string;
  timezone: string;
  weekCount?: number;
  ascentOptions?: AscentResolutionOptions;
}

interface MutableWeekTotals {
  outdoorM: number;
  indoorM: number;
}

interface MutableSportTotals {
  sport: string;
  label: string;
  ascentM: number;
  isIndoor: boolean;
  count: number;
}

function round1(value: number): number {
  return Math.round(value * 10) / 10;
}

function deduplicateById(activities: readonly NormalizedActivity[]): NormalizedActivity[] {
  const seen = new Map<string, NormalizedActivity>();
  for (const activity of activities) {
    seen.set(activity.activityId, activity);
  }
  return Array.from(seen.values());
}

export function aggregateWeeklyVert(input: AggregateWeeklyVertInput): WeeklyVertSummary {
  const weekCount = input.weekCount ?? DEFAULT_WEEK_COUNT;
  if (!Number.isInteger(weekCount) || weekCount < 1 || weekCount > MAX_WEEK_COUNT) {
    throw new Error(
      `weekCount must be an integer between 1 and ${String(MAX_WEEK_COUNT)}, got ${String(weekCount)}`,
    );
  }

  const nowMs = Date.parse(input.nowUtcIso);
  if (!Number.isFinite(nowMs)) {
    throw new Error(`Invalid nowUtcIso timestamp: ${input.nowUtcIso}`);
  }

  const toLocalDate = createLocalDateFormatter(input.timezone);
  const todayLocal = toLocalDate(nowMs);
  const currentWeekStart = getMondayOfWeek(todayLocal);
  const currentWeekEnd = addDaysToLocalDate(currentWeekStart, 6);

  const weekStarts: string[] = [];
  const weekTotals = new Map<string, MutableWeekTotals>();
  for (let i = 0; i < weekCount; i += 1) {
    const start = addDaysToLocalDate(currentWeekStart, -7 * i);
    weekStarts.push(start);
    weekTotals.set(start, { outdoorM: 0, indoorM: 0 });
  }

  const sportMap = new Map<string, MutableSportTotals>();
  let currentWeekActivityCount = 0;
  let rollingOutdoorM = 0;
  let rollingIndoorM = 0;

  const rollingWindowStartMs = nowMs - ROLLING_7D_MS;
  const uniqueActivities = deduplicateById(input.activities);

  for (const activity of uniqueActivities) {
    const activityMs = Date.parse(activity.startTimeUtc);
    if (!Number.isFinite(activityMs) || activityMs > nowMs) {
      continue;
    }

    const resolved = resolveActivityAscent(activity, input.ascentOptions);
    if (resolved.ascentM <= 0) {
      continue;
    }

    const localDate = toLocalDate(activityMs);
    const weekStart = getMondayOfWeek(localDate);
    const bucket = weekTotals.get(weekStart);

    if (bucket) {
      if (resolved.isIndoor) {
        bucket.indoorM += resolved.ascentM;
      } else {
        bucket.outdoorM += resolved.ascentM;
      }
    }

    if (weekStart === currentWeekStart) {
      currentWeekActivityCount += 1;
      const existing = sportMap.get(activity.sport);
      if (existing) {
        existing.ascentM += resolved.ascentM;
        existing.count += 1;
      } else {
        sportMap.set(activity.sport, {
          sport: activity.sport,
          label: getSportLabel(activity.sport),
          ascentM: resolved.ascentM,
          isIndoor: resolved.isIndoor,
          count: 1,
        });
      }
    }

    if (activityMs > rollingWindowStartMs) {
      if (resolved.isIndoor) {
        rollingIndoorM += resolved.ascentM;
      } else {
        rollingOutdoorM += resolved.ascentM;
      }
    }
  }

  const weeks: WeekBucket[] = weekStarts.map((startDate) => {
    const totals = weekTotals.get(startDate) ?? { outdoorM: 0, indoorM: 0 };
    const outdoorM = round1(totals.outdoorM);
    const indoorM = round1(totals.indoorM);
    return {
      start_date: startDate,
      total_m: round1(outdoorM + indoorM),
      outdoor_m: outdoorM,
      indoor_m: indoorM,
    };
  });

  const currentBucket = weeks[0] ?? {
    start_date: currentWeekStart,
    total_m: 0,
    outdoor_m: 0,
    indoor_m: 0,
  };

  const bySport: SportBreakdown[] = Array.from(sportMap.values())
    .map((entry) => ({
      sport: entry.sport,
      label: entry.label,
      ascent_m: round1(entry.ascentM),
      is_indoor: entry.isIndoor,
      count: entry.count,
    }))
    .sort((a, b) => b.ascent_m - a.ascent_m || a.sport.localeCompare(b.sport));

  const rollingOutRounded = round1(rollingOutdoorM);
  const rollingInRounded = round1(rollingIndoorM);

  return WeeklyVertSummarySchema.parse({
    schema_version: SCHEMA_VERSION,
    generated_at: new Date(nowMs).toISOString(),
    timezone: input.timezone,
    week_starts_on: WEEK_STARTS_ON,
    current_week: {
      start_date: currentWeekStart,
      end_date: currentWeekEnd,
      total_m: currentBucket.total_m,
      outdoor_m: currentBucket.outdoor_m,
      indoor_m: currentBucket.indoor_m,
      activity_count: currentWeekActivityCount,
      by_sport: bySport,
    },
    rolling_7d: {
      total_m: round1(rollingOutRounded + rollingInRounded),
      outdoor_m: rollingOutRounded,
      indoor_m: rollingInRounded,
    },
    weeks,
  });
}
