import type {
  ConnectIqIndoorMetrics,
  GarminTokenState,
  SyncRunResult,
} from "@/contracts/garmin";
import type {
  IndoorPatchCandidate,
  NormalizedActivity,
  WeeklyVertSummary,
} from "@/contracts/weeklyVert";

export interface GarminProvider {
  listRecentActivities(
    tokens: GarminTokenState,
    limit: number,
    onTokensRotated: (updated: GarminTokenState) => Promise<void>,
  ): Promise<NormalizedActivity[]>;

  getConnectIqIndoorMetrics(
    tokens: GarminTokenState,
    activityId: string,
    onTokensRotated: (updated: GarminTokenState) => Promise<void>,
  ): Promise<ConnectIqIndoorMetrics>;

  patchStairStepperActivity(
    tokens: GarminTokenState,
    patch: IndoorPatchCandidate,
    onTokensRotated: (updated: GarminTokenState) => Promise<void>,
  ): Promise<void>;
}

export interface VertStore {
  getWeeklyVertSummary(): Promise<WeeklyVertSummary | null>;
  putWeeklyVertSummary(summary: WeeklyVertSummary): Promise<void>;
  getGarminTokens(): Promise<GarminTokenState | null>;
  putGarminTokens(tokens: GarminTokenState): Promise<void>;
}

export interface Clock {
  nowUtcIso(): string;
}

export interface WeeklyVertService {
  getSummary(): Promise<WeeklyVertSummary | null>;
  triggerSync(): Promise<SyncRunResult>;
}

export interface SyncService {
  runSync(): Promise<SyncRunResult>;
}

export interface KeyValueNamespaceLike {
  get(key: string): Promise<string | null>;
  put(key: string, value: string): Promise<void>;
}

export interface WorkerRuntimeEnv {
  VERT_KV: KeyValueNamespaceLike;
  API_TOKEN: string;
  TOKEN_ENCRYPTION_KEY: string;
  USER_TIMEZONE?: string;
  CONNECT_IQ_APP_ID?: string;
}
