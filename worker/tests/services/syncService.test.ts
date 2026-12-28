import { describe, expect, it, vi } from "vitest";
import type { GarminProvider } from "@/contracts/ports";
import { GarminSportKey, IndoorAscentSource } from "@/contracts/weeklyVert";
import { GarminSyncService, TokensNotConfiguredError } from "@/services/syncService";
import { CloudflareKvVertStore } from "@/storage/kvStore";
import { buildActivity, buildStairStepperActivity } from "@tests/factories/activityFactory";
import {
  buildGarminTokenState,
  TEST_AES_KEY_BASE64,
} from "@tests/factories/summaryFactory";
import { InMemoryKvNamespace } from "@tests/helpers/inMemoryKv";

const FIXED_CLOCK = { nowUtcIso: () => "2026-12-07T14:00:00.000Z" };

function createMockProvider(overrides: Partial<GarminProvider> = {}): GarminProvider {
  return {
    listRecentActivities: vi.fn(async () => []),
    getConnectIqIndoorMetrics: vi.fn(async () => ({
      indoorAscentM: null,
      floorsClimbed: null,
    })),
    patchStairStepperActivity: vi.fn(async () => undefined),
    ...overrides,
  };
}

describe("GarminSyncService", () => {
  it("throws TokensNotConfiguredError when KV has no seeded Garmin tokens", async () => {
    const store = new CloudflareKvVertStore(new InMemoryKvNamespace(), TEST_AES_KEY_BASE64);
    const provider = createMockProvider();
    const service = new GarminSyncService(provider, store, FIXED_CLOCK, {
      timezone: "America/New_York",
    });

    await expect(service.runSync()).rejects.toBeInstanceOf(TokensNotConfiguredError);
    expect(provider.listRecentActivities).not.toHaveBeenCalled();
  });

  it("enriches unpatched Stair Stepper via CIQ, patches Garmin Connect, and persists weekly summary", async () => {
    const store = new CloudflareKvVertStore(new InMemoryKvNamespace(), TEST_AES_KEY_BASE64);
    await store.putGarminTokens(buildGarminTokenState());

    const unpatchedStepper = buildStairStepperActivity({
      activityId: "stepper-1",
      startTimeUtc: "2026-12-07T12:00:00Z",
      nativeElevationGainM: 0,
      floorsClimbed: 0,
      steps: 1318,
    });
    const outdoorRun = buildActivity({
      activityId: "run-1",
      sport: GarminSportKey.TrailRunning,
      startTimeUtc: "2026-12-07T11:00:00Z",
      nativeElevationGainM: 500,
    });

    const patchSpy = vi.fn<GarminProvider["patchStairStepperActivity"]>(async () => undefined);
    const ciqSpy = vi.fn<GarminProvider["getConnectIqIndoorMetrics"]>(async () => ({
      indoorAscentM: 121.92,
      floorsClimbed: 40,
    }));

    const provider = createMockProvider({
      listRecentActivities: vi.fn(async () => [unpatchedStepper, outdoorRun]),
      getConnectIqIndoorMetrics: ciqSpy,
      patchStairStepperActivity: patchSpy,
    });

    const service = new GarminSyncService(provider, store, FIXED_CLOCK, {
      timezone: "America/New_York",
      weekCount: 2,
    });

    const result = await service.runSync();

    expect(ciqSpy).toHaveBeenCalledTimes(1);
    expect(ciqSpy).toHaveBeenCalledWith(expect.anything(), "stepper-1", expect.any(Function));
    expect(patchSpy).toHaveBeenCalledTimes(1);
    expect(patchSpy).toHaveBeenCalledWith(
      expect.anything(),
      {
        activityId: "stepper-1",
        floorsClimbed: 40,
        elevationGainM: 121.92,
        source: IndoorAscentSource.FitContributor,
      },
      expect.any(Function),
    );
    expect(result).toEqual({
      synced_at: "2026-12-07T14:00:00.000Z",
      activities_fetched: 2,
      patched_count: 1,
      patch_failed_count: 0,
      current_week_total_m: 621.9,
      tokens_refreshed: false,
    });

    const savedSummary = await store.getWeeklyVertSummary();
    expect(savedSummary?.current_week.outdoor_m).toBe(500);
    expect(savedSummary?.current_week.indoor_m).toBe(121.9);
    expect(savedSummary?.current_week.total_m).toBe(621.9);
  });

  it("persists rotated refresh tokens back to encrypted KV when provider refreshes", async () => {
    const store = new CloudflareKvVertStore(new InMemoryKvNamespace(), TEST_AES_KEY_BASE64);
    await store.putGarminTokens(buildGarminTokenState({ di_refresh_token: "old-refresh" }));

    const provider = createMockProvider({
      listRecentActivities: vi.fn(async (_tokens, _limit, onRotated) => {
        await onRotated({
          di_token: "new-access",
          di_refresh_token: "new-rotated-refresh",
          di_client_id: "redacted-client-id",
        });
        return [];
      }),
    });

    const service = new GarminSyncService(provider, store, FIXED_CLOCK, {
      timezone: "America/New_York",
    });

    const result = await service.runSync();
    expect(result.tokens_refreshed).toBe(true);

    const persisted = await store.getGarminTokens();
    expect(persisted?.di_token).toBe("new-access");
    expect(persisted?.di_refresh_token).toBe("new-rotated-refresh");
    expect(persisted?.updated_at).toBe("2026-12-07T14:00:00.000Z");
  });

  it("still publishes the weekly summary when a Stair Stepper patch fails", async () => {
    const store = new CloudflareKvVertStore(new InMemoryKvNamespace(), TEST_AES_KEY_BASE64);
    await store.putGarminTokens(buildGarminTokenState());

    const stepper = buildStairStepperActivity({
      activityId: "stepper-fail",
      startTimeUtc: "2026-12-07T12:00:00Z",
      nativeElevationGainM: 0,
      floorsClimbed: 50,
    });

    const provider = createMockProvider({
      listRecentActivities: vi.fn(async () => [stepper]),
      patchStairStepperActivity: vi.fn(async () => {
        throw new Error("temporary 500");
      }),
    });

    const service = new GarminSyncService(provider, store, FIXED_CLOCK, {
      timezone: "America/New_York",
    });

    const result = await service.runSync();

    expect(result.patched_count).toBe(0);
    expect(result.patch_failed_count).toBe(1);
    expect(result.current_week_total_m).toBe(152.4);
    expect((await store.getWeeklyVertSummary())?.current_week.indoor_m).toBe(152.4);
  });

  it("caps CIQ lookups and patch calls to stay within Worker subrequest limits", async () => {
    const store = new CloudflareKvVertStore(new InMemoryKvNamespace(), TEST_AES_KEY_BASE64);
    await store.putGarminTokens(buildGarminTokenState());

    const steppers = Array.from({ length: 5 }, (_, idx) =>
      buildStairStepperActivity({
        activityId: `stepper-${String(idx)}`,
        startTimeUtc: "2026-12-07T12:00:00Z",
        nativeElevationGainM: 0,
        floorsClimbed: 10,
      }),
    );

    const ciqSpy = vi.fn(async () => ({ indoorAscentM: null, floorsClimbed: null }));
    const patchSpy = vi.fn(async () => undefined);
    const provider = createMockProvider({
      listRecentActivities: vi.fn(async () => steppers),
      getConnectIqIndoorMetrics: ciqSpy,
      patchStairStepperActivity: patchSpy,
    });

    const service = new GarminSyncService(provider, store, FIXED_CLOCK, {
      timezone: "America/New_York",
      maxCiqLookupsPerRun: 2,
      maxPatchesPerRun: 3,
    });

    const result = await service.runSync();

    expect(ciqSpy).toHaveBeenCalledTimes(2);
    expect(patchSpy).toHaveBeenCalledTimes(3);
    expect(result.patched_count).toBe(3);
  });

  it("is idempotent and skips CIQ lookups and patching for already-patched Stair Stepper activities", async () => {
    const store = new CloudflareKvVertStore(new InMemoryKvNamespace(), TEST_AES_KEY_BASE64);
    await store.putGarminTokens(buildGarminTokenState());

    const alreadyPatched = buildStairStepperActivity({
      activityId: "stepper-done",
      startTimeUtc: "2026-12-07T12:00:00Z",
      nativeElevationGainM: 121.92,
      floorsClimbed: 40,
      steps: 1318,
    });

    const ciqSpy = vi.fn(async () => ({ indoorAscentM: null, floorsClimbed: null }));
    const patchSpy = vi.fn(async () => undefined);
    const provider = createMockProvider({
      listRecentActivities: vi.fn(async () => [alreadyPatched]),
      getConnectIqIndoorMetrics: ciqSpy,
      patchStairStepperActivity: patchSpy,
    });

    const service = new GarminSyncService(provider, store, FIXED_CLOCK, {
      timezone: "America/New_York",
    });

    const result = await service.runSync();

    expect(ciqSpy).not.toHaveBeenCalled();
    expect(patchSpy).not.toHaveBeenCalled();
    expect(result.patched_count).toBe(0);
    expect(result.current_week_total_m).toBe(121.9);
  });

  it("reflects manual Total Ascent edits in Garmin Connect even when stale floorsClimbed remains", async () => {
    const store = new CloudflareKvVertStore(new InMemoryKvNamespace(), TEST_AES_KEY_BASE64);
    await store.putGarminTokens(buildGarminTokenState());

    const manuallyCorrected = buildStairStepperActivity({
      activityId: "stepper-edited",
      startTimeUtc: "2026-12-07T12:00:00Z",
      nativeElevationGainM: 161.54,
      floorsClimbed: 108.1,
      steps: 1622,
    });

    const patchSpy = vi.fn(async () => undefined);
    const provider = createMockProvider({
      listRecentActivities: vi.fn(async () => [manuallyCorrected]),
      patchStairStepperActivity: patchSpy,
    });

    const service = new GarminSyncService(provider, store, FIXED_CLOCK, {
      timezone: "America/New_York",
    });

    const result = await service.runSync();

    expect(patchSpy).not.toHaveBeenCalled();
    expect(result.patched_count).toBe(0);
    expect(result.current_week_total_m).toBe(161.5);
    expect((await store.getWeeklyVertSummary())?.current_week.indoor_m).toBe(161.5);
  });
});
