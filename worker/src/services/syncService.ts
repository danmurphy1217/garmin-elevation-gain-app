import {
  SyncRunResultSchema,
  type GarminTokenState,
  type SyncRunResult,
} from "@/contracts/garmin";
import type { Clock, GarminProvider, SyncService, VertStore } from "@/contracts/ports";
import { GarminSportKey, type NormalizedActivity } from "@/contracts/weeklyVert";
import { aggregateWeeklyVert } from "@/core/aggregate";
import { computeStairStepperPatch } from "@/core/elevation";

const DEFAULT_ACTIVITY_LIMIT = 100;
const DEFAULT_WEEK_COUNT = 8;
// Keep total Garmin subrequests well within Cloudflare Workers' 50-subrequest free-tier limit.
const MAX_CIQ_LOOKUPS_PER_RUN = 15;
const MAX_PATCHES_PER_RUN = 10;

export class TokensNotConfiguredError extends Error {
  constructor() {
    super("Garmin tokens are not seeded in KV; run the bootstrap script first.");
    this.name = "TokensNotConfiguredError";
  }
}

export interface SyncServiceOptions {
  timezone: string;
  activityLimit?: number;
  weekCount?: number;
  maxCiqLookupsPerRun?: number;
  maxPatchesPerRun?: number;
}

export class GarminSyncService implements SyncService {
  private readonly provider: GarminProvider;
  private readonly store: VertStore;
  private readonly clock: Clock;
  private readonly timezone: string;
  private readonly activityLimit: number;
  private readonly weekCount: number;
  private readonly maxCiqLookupsPerRun: number;
  private readonly maxPatchesPerRun: number;

  constructor(
    provider: GarminProvider,
    store: VertStore,
    clock: Clock,
    options: SyncServiceOptions,
  ) {
    this.provider = provider;
    this.store = store;
    this.clock = clock;
    this.timezone = options.timezone;
    this.activityLimit = options.activityLimit ?? DEFAULT_ACTIVITY_LIMIT;
    this.weekCount = options.weekCount ?? DEFAULT_WEEK_COUNT;
    this.maxCiqLookupsPerRun = options.maxCiqLookupsPerRun ?? MAX_CIQ_LOOKUPS_PER_RUN;
    this.maxPatchesPerRun = options.maxPatchesPerRun ?? MAX_PATCHES_PER_RUN;
  }

  async runSync(): Promise<SyncRunResult> {
    const storedTokens = await this.store.getGarminTokens();
    if (storedTokens === null) {
      throw new TokensNotConfiguredError();
    }

    const nowUtcIso = this.clock.nowUtcIso();
    let activeTokens: GarminTokenState = storedTokens;
    let tokensRefreshed = false;

    const onTokensRotated = async (updated: GarminTokenState): Promise<void> => {
      activeTokens = { ...updated, updated_at: nowUtcIso };
      tokensRefreshed = true;
      await this.store.putGarminTokens(activeTokens);
    };

    const fetched = await this.provider.listRecentActivities(
      activeTokens,
      this.activityLimit,
      onTokensRotated,
    );

    const enriched: NormalizedActivity[] = [];
    let ciqLookups = 0;

    for (const activity of fetched) {
      const needsCiqLookup =
        activity.sport === GarminSportKey.StairClimbing &&
        (activity.nativeElevationGainM === null || activity.nativeElevationGainM === 0);

      if (needsCiqLookup && ciqLookups < this.maxCiqLookupsPerRun) {
        ciqLookups += 1;
        try {
          const ciq = await this.provider.getConnectIqIndoorMetrics(
            activeTokens,
            activity.activityId,
            onTokensRotated,
          );
          enriched.push({
            ...activity,
            fitContributorAscentM: ciq.indoorAscentM ?? activity.fitContributorAscentM,
            floorsClimbed: ciq.floorsClimbed ?? activity.floorsClimbed,
          });
        } catch {
          enriched.push(activity);
        }
      } else {
        enriched.push(activity);
      }
    }

    let patchedCount = 0;
    let patchFailedCount = 0;
    let patchAttempts = 0;

    for (const activity of enriched) {
      if (patchAttempts >= this.maxPatchesPerRun) {
        break;
      }
      const patch = computeStairStepperPatch(activity);
      if (patch === null) {
        continue;
      }

      patchAttempts += 1;
      try {
        await this.provider.patchStairStepperActivity(activeTokens, patch, onTokensRotated);
        patchedCount += 1;
      } catch {
        patchFailedCount += 1;
      }
    }

    const summary = aggregateWeeklyVert({
      activities: enriched,
      nowUtcIso,
      timezone: this.timezone,
      weekCount: this.weekCount,
    });

    await this.store.putWeeklyVertSummary(summary);

    return SyncRunResultSchema.parse({
      synced_at: nowUtcIso,
      activities_fetched: enriched.length,
      patched_count: patchedCount,
      patch_failed_count: patchFailedCount,
      current_week_total_m: summary.current_week.total_m,
      tokens_refreshed: tokensRefreshed,
    });
  }
}
