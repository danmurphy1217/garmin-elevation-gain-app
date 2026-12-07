import { z } from "zod";

export const SCHEMA_VERSION = 1 as const;
export const WEEK_STARTS_ON = "monday" as const;

export const METERS_PER_FLOOR = 3.048;
export const DEFAULT_METERS_PER_STEP = 0.2032;

export const IndoorAscentSourceSchema = z.enum([
  "fit_contributor",
  "floors",
  "native",
  "steps",
  "none",
]);
export type IndoorAscentSource = z.infer<typeof IndoorAscentSourceSchema>;

export const NormalizedActivitySchema = z.object({
  activityId: z.string().min(1),
  sport: z.string().min(1),
  startTimeUtc: z.string().datetime({ offset: true }),
  nativeElevationGainM: z.number().nonnegative().nullable(),
  fitContributorAscentM: z.number().nonnegative().nullable(),
  floorsClimbed: z.number().nonnegative().nullable(),
  steps: z.number().int().nonnegative().nullable(),
});
export type NormalizedActivity = z.infer<typeof NormalizedActivitySchema>;

export const SportBreakdownSchema = z.object({
  sport: z.string().min(1),
  label: z.string().min(1),
  ascent_m: z.number().nonnegative(),
  is_indoor: z.boolean(),
  count: z.number().int().positive(),
});
export type SportBreakdown = z.infer<typeof SportBreakdownSchema>;

export const WeekBucketSchema = z.object({
  start_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  total_m: z.number().nonnegative(),
  outdoor_m: z.number().nonnegative(),
  indoor_m: z.number().nonnegative(),
});
export type WeekBucket = z.infer<typeof WeekBucketSchema>;

export const CurrentWeekSummarySchema = z.object({
  start_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  end_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  total_m: z.number().nonnegative(),
  outdoor_m: z.number().nonnegative(),
  indoor_m: z.number().nonnegative(),
  activity_count: z.number().int().nonnegative(),
  by_sport: z.array(SportBreakdownSchema),
});
export type CurrentWeekSummary = z.infer<typeof CurrentWeekSummarySchema>;

export const RollingWindowSummarySchema = z.object({
  total_m: z.number().nonnegative(),
  outdoor_m: z.number().nonnegative(),
  indoor_m: z.number().nonnegative(),
});
export type RollingWindowSummary = z.infer<typeof RollingWindowSummarySchema>;

export const WeeklyVertSummarySchema = z.object({
  schema_version: z.literal(SCHEMA_VERSION),
  generated_at: z.string().datetime({ offset: true }),
  timezone: z.string().min(1),
  week_starts_on: z.literal(WEEK_STARTS_ON),
  current_week: CurrentWeekSummarySchema,
  rolling_7d: RollingWindowSummarySchema,
  weeks: z.array(WeekBucketSchema).min(1),
});
export type WeeklyVertSummary = z.infer<typeof WeeklyVertSummarySchema>;

export const IndoorPatchCandidateSchema = z.object({
  activityId: z.string().min(1),
  floorsClimbed: z.number().positive(),
  elevationGainM: z.number().positive(),
  source: z.enum(["fit_contributor", "floors", "steps"]),
});
export type IndoorPatchCandidate = z.infer<typeof IndoorPatchCandidateSchema>;
