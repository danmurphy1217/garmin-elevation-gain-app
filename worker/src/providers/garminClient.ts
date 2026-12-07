import { z } from "zod";
import {
  ConnectIqIndoorMetricsSchema,
  GarminActivityRawSchema,
  GarminConnectIqFieldRawSchema,
  GarminRefreshResponseSchema,
  StairStepperPatchPayloadSchema,
  type ConnectIqIndoorMetrics,
  type GarminActivityRaw,
  type GarminTokenState,
} from "@/contracts/garmin";
import type { GarminProvider } from "@/contracts/ports";
import {
  NormalizedActivitySchema,
  type IndoorPatchCandidate,
  type NormalizedActivity,
} from "@/contracts/weeklyVert";

const GARMIN_API_BASE = "https://connectapi.garmin.com";
const GARMIN_DI_TOKEN_URL = "https://diauth.garmin.com/di-oauth2-service/oauth/token";
const GARMIN_FETCH_TIMEOUT_MS = 15_000;

const CIQ_FIELD_INDOOR_ASCENT_M = 0;
const CIQ_FIELD_FLOORS_CLIMBED = 1;

const NATIVE_HEADERS: Readonly<Record<string, string>> = {
  "User-Agent": "GCM-Android-5.23",
  "X-Garmin-User-Agent":
    "com.garmin.android.apps.connectmobile/5.23; ; Google/sdk_gphone64_arm64/google; Android/33; Dalvik/2.1.0",
  "X-Garmin-Paired-App-Version": "10861",
  "X-Garmin-Client-Platform": "Android",
  "X-App-Ver": "10861",
  "X-Lang": "en",
  "X-GCExperience": "GC5",
  "Accept-Language": "en-US,en;q=0.9",
};

enum ConnectIqFieldKey {
  IndoorAscentM = "indoor_ascent_m",
  FloorsClimbed = "floors_climbed",
}

export enum GarminErrorCode {
  Unauthorized = "unauthorized",
  WafBlocked = "waf_blocked",
  RateLimited = "rate_limited",
  UpstreamError = "upstream_error",
  InvalidResponse = "invalid_response",
}

export class GarminApiError extends Error {
  readonly code: GarminErrorCode;
  readonly status: number;

  constructor(code: GarminErrorCode, status: number, message: string) {
    super(message);
    this.name = "GarminApiError";
    this.code = code;
    this.status = status;
  }
}

export type FetchLike = (input: string, init?: RequestInit) => Promise<Response>;

export interface GarminClientOptions {
  fetchImpl?: FetchLike;
  connectIqAppId?: string | undefined;
}

function classifyHttpError(resp: Response, context: string): GarminApiError {
  if (resp.status === 401) {
    return new GarminApiError(GarminErrorCode.Unauthorized, 401, `${context}: unauthorized (401)`);
  }
  if (resp.status === 403) {
    return new GarminApiError(
      GarminErrorCode.WafBlocked,
      403,
      `${context}: forbidden / WAF blocked (403)`,
    );
  }
  if (resp.status === 429) {
    return new GarminApiError(GarminErrorCode.RateLimited, 429, `${context}: rate limited (429)`);
  }
  return new GarminApiError(
    GarminErrorCode.UpstreamError,
    resp.status,
    `${context}: HTTP ${String(resp.status)}`,
  );
}

function parseStartTimeUtc(raw: GarminActivityRaw): string {
  if (raw.beginTimestamp !== undefined) {
    return new Date(raw.beginTimestamp).toISOString();
  }
  if (raw.startTimeGMT !== undefined) {
    const normalized = raw.startTimeGMT.includes("T")
      ? raw.startTimeGMT
      : raw.startTimeGMT.replace(" ", "T");
    const withZone = normalized.endsWith("Z") ? normalized : `${normalized}Z`;
    const parsed = Date.parse(withZone);
    if (Number.isFinite(parsed)) {
      return new Date(parsed).toISOString();
    }
  }
  throw new GarminApiError(
    GarminErrorCode.InvalidResponse,
    200,
    `Garmin activity ${String(raw.activityId)} missing valid beginTimestamp or startTimeGMT`,
  );
}

function normalizeActivity(raw: GarminActivityRaw): NormalizedActivity {
  const nativeElevation =
    raw.elevationGain !== undefined && raw.elevationGain !== null && raw.elevationGain >= 0
      ? raw.elevationGain
      : null;
  const floors =
    raw.floorsClimbed !== undefined && raw.floorsClimbed !== null && raw.floorsClimbed >= 0
      ? raw.floorsClimbed
      : null;
  const steps =
    raw.steps !== undefined && raw.steps !== null && raw.steps >= 0
      ? Math.round(raw.steps)
      : null;

  return NormalizedActivitySchema.parse({
    activityId: String(raw.activityId),
    sport: raw.activityType.typeKey,
    startTimeUtc: parseStartTimeUtc(raw),
    nativeElevationGainM: nativeElevation,
    fitContributorAscentM: null,
    floorsClimbed: floors,
    steps,
  });
}

function parseNumericValue(value: number | string | null | undefined): number | null {
  if (typeof value === "number" && Number.isFinite(value) && value >= 0) {
    return value;
  }
  if (typeof value === "string" && value.trim().length > 0) {
    const parsed = Number(value);
    if (Number.isFinite(parsed) && parsed >= 0) {
      return parsed;
    }
  }
  return null;
}

export class GarminConnectClient implements GarminProvider {
  private readonly fetchImpl: FetchLike;
  private readonly connectIqAppId: string | undefined;

  constructor(options: GarminClientOptions = {}) {
    this.fetchImpl = options.fetchImpl ?? ((input, init) => fetch(input, init));
    this.connectIqAppId = options.connectIqAppId;
  }

  async refreshTokens(tokens: GarminTokenState): Promise<GarminTokenState> {
    const basic = `Basic ${btoa(`${tokens.di_client_id}:`)}`;
    const body = new URLSearchParams({
      grant_type: "refresh_token",
      client_id: tokens.di_client_id,
      refresh_token: tokens.di_refresh_token,
    });

    const resp = await this.fetchImpl(GARMIN_DI_TOKEN_URL, {
      method: "POST",
      signal: AbortSignal.timeout(GARMIN_FETCH_TIMEOUT_MS),
      headers: {
        ...NATIVE_HEADERS,
        Authorization: basic,
        Accept: "application/json",
        "Content-Type": "application/x-www-form-urlencoded",
        "Cache-Control": "no-cache",
      },
      body: body.toString(),
    });

    if (!resp.ok) {
      throw classifyHttpError(resp, "DI token refresh");
    }

    const rawJson = await this.parseJson(resp, "DI token refresh");
    const parsed = GarminRefreshResponseSchema.safeParse(rawJson);
    if (!parsed.success) {
      throw new GarminApiError(
        GarminErrorCode.InvalidResponse,
        resp.status,
        "Malformed DI token refresh payload",
      );
    }

    return {
      di_token: parsed.data.access_token,
      di_refresh_token: parsed.data.refresh_token ?? tokens.di_refresh_token,
      di_client_id: tokens.di_client_id,
    };
  }

  async listRecentActivities(
    tokens: GarminTokenState,
    limit: number,
    onTokensRotated: (updated: GarminTokenState) => Promise<void>,
  ): Promise<NormalizedActivity[]> {
    const clampedLimit = Math.max(1, Math.min(200, Math.floor(limit)));
    const url = `${GARMIN_API_BASE}/activitylist-service/activities/search/activities?start=0&limit=${String(clampedLimit)}`;
    const resp = await this.requestWithRefresh(
      url,
      { method: "GET" },
      tokens,
      onTokensRotated,
      "listRecentActivities",
    );

    const rawJson = await this.parseJson(resp, "listRecentActivities");
    const parsed = z.array(GarminActivityRawSchema).safeParse(rawJson);
    if (!parsed.success) {
      throw new GarminApiError(
        GarminErrorCode.InvalidResponse,
        resp.status,
        "Malformed Garmin activity list response",
      );
    }

    return parsed.data.map(normalizeActivity);
  }

  async getConnectIqIndoorMetrics(
    tokens: GarminTokenState,
    activityId: string,
    onTokensRotated: (updated: GarminTokenState) => Promise<void>,
  ): Promise<ConnectIqIndoorMetrics> {
    const encodedId = encodeURIComponent(activityId);
    const url = `${GARMIN_API_BASE}/activity-service/activity/${encodedId}/connectIQDisplayInfo`;
    const resp = await this.requestWithRefresh(
      url,
      { method: "GET" },
      tokens,
      onTokensRotated,
      "getConnectIqIndoorMetrics",
    );

    const rawJson = await this.parseJson(resp, "getConnectIqIndoorMetrics");
    const parsed = z.array(GarminConnectIqFieldRawSchema).safeParse(rawJson);
    if (!parsed.success) {
      throw new GarminApiError(
        GarminErrorCode.InvalidResponse,
        resp.status,
        "Malformed Connect IQ display info response",
      );
    }

    let indoorAscentM: number | null = null;
    let floorsClimbed: number | null = null;

    for (const field of parsed.data) {
      if (this.connectIqAppId && field.appID && field.appID !== this.connectIqAppId) {
        continue;
      }
      const fieldNum = field.fieldNumber ?? field.developerFieldNumber;
      const key = (field.key ?? field.name ?? "").toLowerCase();
      const numeric = parseNumericValue(field.value);
      if (numeric === null) {
        continue;
      }

      if (
        key === ConnectIqFieldKey.IndoorAscentM ||
        (this.connectIqAppId && fieldNum === CIQ_FIELD_INDOOR_ASCENT_M)
      ) {
        indoorAscentM = numeric;
      } else if (
        key === ConnectIqFieldKey.FloorsClimbed ||
        (this.connectIqAppId && fieldNum === CIQ_FIELD_FLOORS_CLIMBED)
      ) {
        floorsClimbed = numeric;
      }
    }

    return ConnectIqIndoorMetricsSchema.parse({ indoorAscentM, floorsClimbed });
  }

  async patchStairStepperActivity(
    tokens: GarminTokenState,
    patch: IndoorPatchCandidate,
    onTokensRotated: (updated: GarminTokenState) => Promise<void>,
  ): Promise<void> {
    const payload = StairStepperPatchPayloadSchema.parse({
      activityId: patch.activityId,
      summaryDTO: {
        floorsClimbed: patch.floorsClimbed,
        elevationGain: patch.elevationGainM,
      },
    });
    const encodedId = encodeURIComponent(patch.activityId);
    const url = `${GARMIN_API_BASE}/activity-service/activity/${encodedId}`;

    await this.requestWithRefresh(
      url,
      {
        method: "PUT",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      },
      tokens,
      onTokensRotated,
      "patchStairStepperActivity",
    );
  }

  private async requestWithRefresh(
    url: string,
    init: RequestInit,
    tokens: GarminTokenState,
    onTokensRotated: (updated: GarminTokenState) => Promise<void>,
    context: string,
  ): Promise<Response> {
    const first = await this.sendAuthenticated(url, init, tokens.di_token);
    if (first.ok) {
      return first;
    }
    if (first.status !== 401) {
      throw classifyHttpError(first, context);
    }

    const refreshed = await this.refreshTokens(tokens);
    await onTokensRotated(refreshed);

    const retry = await this.sendAuthenticated(url, init, refreshed.di_token);
    if (!retry.ok) {
      throw classifyHttpError(retry, `${context} (after refresh)`);
    }
    return retry;
  }

  private async sendAuthenticated(
    url: string,
    init: RequestInit,
    bearerToken: string,
  ): Promise<Response> {
    const extraHeaders =
      init.headers instanceof Headers
        ? Object.fromEntries(init.headers.entries())
        : Array.isArray(init.headers)
          ? Object.fromEntries(init.headers)
          : (init.headers ?? {});

    return this.fetchImpl(url, {
      ...init,
      signal: init.signal ?? AbortSignal.timeout(GARMIN_FETCH_TIMEOUT_MS),
      headers: {
        ...NATIVE_HEADERS,
        Accept: "application/json",
        ...extraHeaders,
        Authorization: `Bearer ${bearerToken}`,
      },
    });
  }

  private async parseJson(resp: Response, context: string): Promise<unknown> {
    try {
      return await resp.json();
    } catch {
      throw new GarminApiError(
        GarminErrorCode.InvalidResponse,
        resp.status,
        `${context}: response body was not valid JSON`,
      );
    }
  }
}
