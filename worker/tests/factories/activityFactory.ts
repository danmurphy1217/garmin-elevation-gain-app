import {
  GarminSportKey,
  NormalizedActivitySchema,
  type NormalizedActivity,
} from "@/contracts/weeklyVert";

let nextActivitySeq = 1000;

export function buildActivity(overrides: Partial<NormalizedActivity> = {}): NormalizedActivity {
  nextActivitySeq += 1;
  return NormalizedActivitySchema.parse({
    activityId: String(nextActivitySeq),
    sport: GarminSportKey.TrailRunning,
    startTimeUtc: "2026-12-03T15:00:00Z",
    nativeElevationGainM: 450,
    fitContributorAscentM: null,
    floorsClimbed: null,
    steps: 8500,
    ...overrides,
  });
}

export function buildStairStepperActivity(
  overrides: Partial<NormalizedActivity> = {},
): NormalizedActivity {
  return buildActivity({
    sport: GarminSportKey.StairClimbing,
    nativeElevationGainM: 0,
    fitContributorAscentM: null,
    floorsClimbed: null,
    steps: 1500,
    ...overrides,
  });
}
