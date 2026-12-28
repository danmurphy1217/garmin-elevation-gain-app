import {
  DEFAULT_METERS_PER_STEP,
  GarminSportKey,
  IndoorAscentSource,
  METERS_PER_FLOOR,
  type IndoorPatchCandidate,
  type NormalizedActivity,
} from "@/contracts/weeklyVert";

const INDOOR_CLIMBING_SPORTS = new Set<string>([
  GarminSportKey.StairClimbing,
  GarminSportKey.FloorClimbing,
]);

// Lift-assisted / gravity-only sports where Garmin logs chairlift or shuttle ascent
// rather than human-powered climbing. Backcountry / XC snow sports remain included.
const NON_CLIMBING_SPORTS = new Set<string>([
  GarminSportKey.ResortSkiing,
  GarminSportKey.ResortSnowboarding,
  GarminSportKey.ResortSkiingSnowboardingWs,
  GarminSportKey.ResortSkiingV2,
  GarminSportKey.ResortSnowboardingV2,
  GarminSportKey.DownhillBiking,
]);

const SPORT_LABELS: Readonly<Record<GarminSportKey, string>> = {
  [GarminSportKey.StairClimbing]: "Stair Stepper",
  [GarminSportKey.FloorClimbing]: "Floor Climb",
  [GarminSportKey.TrailRunning]: "Trail Run",
  [GarminSportKey.Running]: "Run",
  [GarminSportKey.TreadmillRunning]: "Treadmill Run",
  [GarminSportKey.Hiking]: "Hike",
  [GarminSportKey.Mountaineering]: "Mountaineering",
  [GarminSportKey.BackcountrySkiing]: "Backcountry Ski",
  [GarminSportKey.BackcountrySnowboarding]: "Backcountry Snowboard",
  [GarminSportKey.BackcountrySkiingSnowboardingWs]: "Backcountry Ski",
  [GarminSportKey.ResortSkiing]: "Resort Ski",
  [GarminSportKey.ResortSnowboarding]: "Resort Snowboard",
  [GarminSportKey.ResortSkiingSnowboardingWs]: "Resort Ski",
  [GarminSportKey.ResortSkiingV2]: "Resort Ski",
  [GarminSportKey.ResortSnowboardingV2]: "Resort Snowboard",
  [GarminSportKey.CrossCountrySkiingWs]: "XC Ski",
  [GarminSportKey.Cycling]: "Cycling",
  [GarminSportKey.MountainBiking]: "Mountain Bike",
  [GarminSportKey.GravelCycling]: "Gravel Bike",
  [GarminSportKey.DownhillBiking]: "Downhill Bike",
  [GarminSportKey.Walking]: "Walk",
  [GarminSportKey.StrengthTraining]: "Strength",
};

const PATCH_TOLERANCE_M = 0.5;

export interface AscentResolutionOptions {
  metersPerStep?: number;
}

export interface ResolvedActivityAscent {
  ascentM: number;
  isIndoor: boolean;
  source: IndoorAscentSource;
}

function roundTo(value: number, decimals: number): number {
  const factor = 10 ** decimals;
  return Math.round(value * factor) / factor;
}

function isKnownSportKey(sport: string): sport is GarminSportKey {
  return sport in SPORT_LABELS;
}

export function isIndoorClimbingSport(sport: string): boolean {
  return INDOOR_CLIMBING_SPORTS.has(sport);
}

export function isNonClimbingSport(sport: string): boolean {
  return NON_CLIMBING_SPORTS.has(sport);
}

export function getSportLabel(sport: string): string {
  if (isKnownSportKey(sport)) {
    return SPORT_LABELS[sport];
  }
  return sport
    .split("_")
    .filter((part) => part.length > 0)
    .map((part) => part.charAt(0).toUpperCase() + part.slice(1))
    .join(" ");
}

export function resolveActivityAscent(
  activity: NormalizedActivity,
  options: AscentResolutionOptions = {},
): ResolvedActivityAscent {
  const metersPerStep = options.metersPerStep ?? DEFAULT_METERS_PER_STEP;
  if (!Number.isFinite(metersPerStep) || metersPerStep <= 0) {
    throw new Error(`metersPerStep must be a positive finite number, got ${String(metersPerStep)}`);
  }
  if (isNonClimbingSport(activity.sport)) {
    return {
      ascentM: 0,
      isIndoor: false,
      source: IndoorAscentSource.None,
    };
  }

  const isIndoor = isIndoorClimbingSport(activity.sport);

  if (!isIndoor) {
    const nativeM = activity.nativeElevationGainM ?? 0;
    return {
      ascentM: nativeM > 0 ? roundTo(nativeM, 2) : 0,
      isIndoor: false,
      source: nativeM > 0 ? IndoorAscentSource.Native : IndoorAscentSource.None,
    };
  }

  if (activity.fitContributorAscentM !== null && activity.fitContributorAscentM > 0) {
    return {
      ascentM: roundTo(activity.fitContributorAscentM, 2),
      isIndoor: true,
      source: IndoorAscentSource.FitContributor,
    };
  }

  // Respect positive native elevationGain before floorsClimbed so manual Total Ascent edits
  // in Garmin Connect immediately take effect even when an older floorsClimbed value remains.
  if (activity.nativeElevationGainM !== null && activity.nativeElevationGainM > 0) {
    return {
      ascentM: roundTo(activity.nativeElevationGainM, 2),
      isIndoor: true,
      source: IndoorAscentSource.Native,
    };
  }

  if (activity.floorsClimbed !== null && activity.floorsClimbed > 0) {
    return {
      ascentM: roundTo(activity.floorsClimbed * METERS_PER_FLOOR, 2),
      isIndoor: true,
      source: IndoorAscentSource.Floors,
    };
  }

  if (activity.steps !== null && activity.steps > 0) {
    return {
      ascentM: roundTo(activity.steps * metersPerStep, 2),
      isIndoor: true,
      source: IndoorAscentSource.Steps,
    };
  }

  return { ascentM: 0, isIndoor: true, source: IndoorAscentSource.None };
}

export function computeStairStepperPatch(
  activity: NormalizedActivity,
  options: AscentResolutionOptions = {},
): IndoorPatchCandidate | null {
  if (activity.sport !== GarminSportKey.StairClimbing) {
    return null;
  }

  const resolved = resolveActivityAscent(activity, options);
  if (
    resolved.ascentM <= 0 ||
    resolved.source === IndoorAscentSource.Native ||
    resolved.source === IndoorAscentSource.None
  ) {
    return null;
  }

  const currentNative = activity.nativeElevationGainM ?? 0;
  // Idempotent: avoid overwriting already-populated native ascent unless CIQ data differs.
  if (currentNative > 0 && resolved.source !== IndoorAscentSource.FitContributor) {
    return null;
  }
  if (Math.abs(currentNative - resolved.ascentM) < PATCH_TOLERANCE_M) {
    return null;
  }

  const floorsClimbed =
    activity.floorsClimbed !== null && activity.floorsClimbed > 0
      ? roundTo(activity.floorsClimbed, 1)
      : roundTo(resolved.ascentM / METERS_PER_FLOOR, 1);

  if (floorsClimbed <= 0) {
    return null;
  }

  return {
    activityId: activity.activityId,
    floorsClimbed,
    elevationGainM: roundTo(resolved.ascentM, 2),
    source: resolved.source,
  };
}
