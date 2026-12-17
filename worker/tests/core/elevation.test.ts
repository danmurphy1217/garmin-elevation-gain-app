import { describe, expect, it } from "vitest";
import { GarminSportKey, IndoorAscentSource } from "@/contracts/weeklyVert";
import {
  computeStairStepperPatch,
  getSportLabel,
  resolveActivityAscent,
} from "@/core/elevation";
import { buildActivity, buildStairStepperActivity } from "@tests/factories/activityFactory";

describe("resolveActivityAscent", () => {
  it("uses native elevation gain for outdoor sports", () => {
    const run = buildActivity({
      sport: GarminSportKey.TrailRunning,
      nativeElevationGainM: 612.34,
      fitContributorAscentM: 999,
      floorsClimbed: 50,
    });

    expect(resolveActivityAscent(run)).toEqual({
      ascentM: 612.34,
      isIndoor: false,
      source: IndoorAscentSource.Native,
    });
  });

  it("returns zero with source none when an outdoor activity has null elevation", () => {
    const strength = buildActivity({
      sport: GarminSportKey.StrengthTraining,
      nativeElevationGainM: null,
      steps: 25,
    });

    expect(resolveActivityAscent(strength)).toEqual({
      ascentM: 0,
      isIndoor: false,
      source: IndoorAscentSource.None,
    });
  });

  it("excludes lift-assisted downhill sports (resort ski/snowboard, downhill biking) while keeping backcountry skiing", () => {
    const excludedSports = [
      GarminSportKey.ResortSkiing,
      GarminSportKey.ResortSnowboarding,
      GarminSportKey.ResortSkiingSnowboardingWs,
      GarminSportKey.ResortSkiingV2,
      GarminSportKey.ResortSnowboardingV2,
      GarminSportKey.DownhillBiking,
    ];

    for (const sport of excludedSports) {
      const liftAssisted = buildActivity({
        sport,
        nativeElevationGainM: 3048,
      });
      expect(resolveActivityAscent(liftAssisted)).toEqual({
        ascentM: 0,
        isIndoor: false,
        source: IndoorAscentSource.None,
      });
    }

    const backcountrySki = buildActivity({
      sport: GarminSportKey.BackcountrySkiing,
      nativeElevationGainM: 1200,
    });
    expect(resolveActivityAscent(backcountrySki)).toEqual({
      ascentM: 1200,
      isIndoor: false,
      source: IndoorAscentSource.Native,
    });

    const backcountrySnowboard = buildActivity({
      sport: GarminSportKey.BackcountrySnowboarding,
      nativeElevationGainM: 950,
    });
    expect(resolveActivityAscent(backcountrySnowboard)).toEqual({
      ascentM: 950,
      isIndoor: false,
      source: IndoorAscentSource.Native,
    });
  });

  it("prioritizes FitContributor ascent over floors, native, and steps on Stair Stepper", () => {
    const stepper = buildStairStepperActivity({
      fitContributorAscentM: 365.76,
      floorsClimbed: 100,
      nativeElevationGainM: 121.92,
      steps: 2500,
    });

    expect(resolveActivityAscent(stepper)).toEqual({
      ascentM: 365.76,
      isIndoor: true,
      source: IndoorAscentSource.FitContributor,
    });
  });

  it("prefers manually edited native elevation over stale floorsClimbed on Stair Stepper", () => {
    const manuallyCorrected = buildStairStepperActivity({
      fitContributorAscentM: null,
      floorsClimbed: 108.1,
      nativeElevationGainM: 161.54,
      steps: 1622,
    });

    expect(resolveActivityAscent(manuallyCorrected)).toEqual({
      ascentM: 161.54,
      isIndoor: true,
      source: IndoorAscentSource.Native,
    });
    expect(computeStairStepperPatch(manuallyCorrected)).toBeNull();
  });

  it("falls back to floors * 10 ft (3.048 m) when FitContributor and native elevation are absent", () => {
    const stepper = buildStairStepperActivity({
      fitContributorAscentM: null,
      floorsClimbed: 40,
      nativeElevationGainM: 0,
      steps: 1318,
    });

    expect(resolveActivityAscent(stepper)).toEqual({
      ascentM: 121.92,
      isIndoor: true,
      source: IndoorAscentSource.Floors,
    });
  });

  it("preserves positive native elevation on historical Stair Stepper activities when floors are null", () => {
    const historicalStepper = buildStairStepperActivity({
      fitContributorAscentM: null,
      floorsClimbed: null,
      nativeElevationGainM: 262.1,
      steps: 6026,
    });

    expect(resolveActivityAscent(historicalStepper)).toEqual({
      ascentM: 262.1,
      isIndoor: true,
      source: IndoorAscentSource.Native,
    });
  });

  it("falls back to steps * metersPerStep when CIQ, native elevation, and floors are all zero or null", () => {
    const stepper = buildStairStepperActivity({
      fitContributorAscentM: null,
      floorsClimbed: 0,
      nativeElevationGainM: 0,
      steps: 1000,
    });

    expect(resolveActivityAscent(stepper)).toEqual({
      ascentM: 101.6,
      isIndoor: true,
      source: IndoorAscentSource.Steps,
    });

    expect(resolveActivityAscent(stepper, { metersPerStep: 0.19 })).toEqual({
      ascentM: 190,
      isIndoor: true,
      source: IndoorAscentSource.Steps,
    });

    expect(() => resolveActivityAscent(stepper, { metersPerStep: 0 })).toThrow(/metersPerStep/);
  });
});

describe("computeStairStepperPatch", () => {
  it("never patches outdoor or floor_climbing activities", () => {
    const trail = buildActivity({
      sport: GarminSportKey.TrailRunning,
      nativeElevationGainM: 0,
    });
    const floorClimb = buildActivity({
      sport: GarminSportKey.FloorClimbing,
      nativeElevationGainM: 0,
      floorsClimbed: 50,
    });

    expect(computeStairStepperPatch(trail)).toBeNull();
    expect(computeStairStepperPatch(floorClimb)).toBeNull();
  });

  it("proposes a patch from FitContributor ascent when native elevation is zero", () => {
    const stepper = buildStairStepperActivity({
      activityId: "act-100",
      fitContributorAscentM: 304.8,
      floorsClimbed: 100,
      nativeElevationGainM: 0,
    });

    expect(computeStairStepperPatch(stepper)).toEqual({
      activityId: "act-100",
      floorsClimbed: 100,
      elevationGainM: 304.8,
      source: IndoorAscentSource.FitContributor,
    });
  });

  it("is idempotent and skips patching when native elevation already matches FitContributor ascent", () => {
    const alreadyPatched = buildStairStepperActivity({
      fitContributorAscentM: 304.8,
      floorsClimbed: 100,
      nativeElevationGainM: 304.8,
    });

    expect(computeStairStepperPatch(alreadyPatched)).toBeNull();
  });

  it("does not overwrite a manually edited positive native elevation using a rough step fallback", () => {
    const manuallyEdited = buildStairStepperActivity({
      fitContributorAscentM: null,
      floorsClimbed: null,
      nativeElevationGainM: 262.1,
      steps: 6026,
    });

    expect(computeStairStepperPatch(manuallyEdited)).toBeNull();
  });

  it("derives floors from step fallback (~30 Garmin steps per 10-ft floor) when native elevation and floors are zero", () => {
    const unedited = buildStairStepperActivity({
      activityId: "act-steps",
      nativeElevationGainM: 0,
      floorsClimbed: 0,
      steps: 1500,
    });

    expect(computeStairStepperPatch(unedited)).toEqual({
      activityId: "act-steps",
      floorsClimbed: 50,
      elevationGainM: 152.4,
      source: IndoorAscentSource.Steps,
    });
  });
});

describe("getSportLabel", () => {
  it("formats known Garmin type keys and title-cases unknown snake_case sports", () => {
    expect(getSportLabel(GarminSportKey.StairClimbing)).toBe("Stair Stepper");
    expect(getSportLabel(GarminSportKey.BackcountrySkiingSnowboardingWs)).toBe("Backcountry Ski");
    expect(getSportLabel("indoor_rowing")).toBe("Indoor Rowing");
  });
});
