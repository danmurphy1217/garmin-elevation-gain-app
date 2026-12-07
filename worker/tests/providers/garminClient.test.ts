import { describe, expect, it, vi } from "vitest";
import { IndoorAscentSource } from "@/contracts/weeklyVert";
import { GarminApiError, GarminConnectClient, type FetchLike } from "@/providers/garminClient";
import { buildGarminTokenState } from "@tests/factories/summaryFactory";
import { createCassetteReplay } from "@tests/helpers/cassetteFetch";

describe("GarminConnectClient (cassette replay)", () => {
  it("lists and normalizes recent activities from a scrubbed Garmin cassette", async () => {
    const cassette = createCassetteReplay("garmin_list_activities.json");
    const client = new GarminConnectClient({ fetchImpl: cassette.fetchImpl });
    const tokens = buildGarminTokenState();
    const onRotated = vi.fn(async () => undefined);

    const activities = await client.listRecentActivities(tokens, 3, onRotated);

    expect(activities).toEqual([
      {
        activityId: "9000000001",
        sport: "stair_climbing",
        startTimeUtc: "2026-12-06T19:13:48.000Z",
        nativeElevationGainM: 0,
        fitContributorAscentM: null,
        floorsClimbed: 0,
        steps: 1318,
      },
      {
        activityId: "9000000002",
        sport: "strength_training",
        startTimeUtc: "2026-12-06T18:42:01.000Z",
        nativeElevationGainM: null,
        fitContributorAscentM: null,
        floorsClimbed: null,
        steps: 10,
      },
      {
        activityId: "9000000003",
        sport: "trail_running",
        startTimeUtc: "2026-12-05T15:00:00.000Z",
        nativeElevationGainM: 512.5,
        fitContributorAscentM: null,
        floorsClimbed: null,
        steps: 9400,
      },
    ]);
    expect(cassette.calls).toHaveLength(1);
    expect(cassette.calls[0]?.headers["Authorization"]).toBe("Bearer redacted-access-token");
    expect(cassette.calls[0]?.headers["User-Agent"]).toBe("GCM-Android-5.23");
    expect(onRotated).not.toHaveBeenCalled();
  });

  it("extracts Connect IQ indoor ascent and floors from scrubbed CIQ cassette", async () => {
    const cassette = createCassetteReplay("garmin_ciq_display_info.json");
    const client = new GarminConnectClient({
      fetchImpl: cassette.fetchImpl,
      connectIqAppId: "00000000-0000-0000-0000-000000000001",
    });

    const metrics = await client.getConnectIqIndoorMetrics(
      buildGarminTokenState(),
      "9000000001",
      vi.fn(async () => undefined),
    );

    expect(metrics).toEqual({
      indoorAscentM: 121.92,
      floorsClimbed: 40,
    });
  });

  it("sends PUT /activity-service/activity/{id} with floorsClimbed and elevationGain", async () => {
    const cassette = createCassetteReplay("garmin_patch_stair_stepper.json");
    const client = new GarminConnectClient({ fetchImpl: cassette.fetchImpl });

    await client.patchStairStepperActivity(
      buildGarminTokenState(),
      {
        activityId: "9000000001",
        floorsClimbed: 40,
        elevationGainM: 121.92,
        source: IndoorAscentSource.FitContributor,
      },
      vi.fn(async () => undefined),
    );

    expect(cassette.calls).toHaveLength(1);
    expect(cassette.calls[0]?.method).toBe("PUT");
    expect(cassette.calls[0]?.headers["Content-Type"]).toBe("application/json");
    expect(JSON.parse(cassette.calls[0]?.body ?? "{}")).toEqual({
      activityId: "9000000001",
      summaryDTO: {
        floorsClimbed: 40,
        elevationGain: 121.92,
      },
    });
  });

  it("refreshes DI OAuth tokens and preserves rotated refresh_token from scrubbed cassette", async () => {
    const cassette = createCassetteReplay("garmin_refresh_di_token.json");
    const client = new GarminConnectClient({ fetchImpl: cassette.fetchImpl });
    const tokens = buildGarminTokenState({ di_client_id: "client-abc" });

    const rotated = await client.refreshTokens(tokens);

    expect(rotated).toEqual({
      di_token: "redacted-new-access-token",
      di_refresh_token: "redacted-rotated-refresh-token",
      di_client_id: "client-abc",
    });
    expect(cassette.calls[0]?.headers["Authorization"]).toBe(`Basic ${btoa("client-abc:")}`);
    expect(cassette.calls[0]?.body).toContain("grant_type=refresh_token");
  });
});

describe("GarminConnectClient (synthetic faults)", () => {
  it("refreshes rotated tokens and retries once when an API request returns 401", async () => {
    const calls: string[] = [];
    const fetchImpl: FetchLike = async (url, init) => {
      calls.push(`${init?.method ?? "GET"} ${url}`);
      if (calls.length === 1) {
        return new Response(JSON.stringify({ message: "expired" }), { status: 401 });
      }
      if (calls.length === 2) {
        return new Response(
          JSON.stringify({
            access_token: "fresh-access-token",
            refresh_token: "fresh-refresh-token",
            expires_in: 96000,
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      const authHeader =
        init?.headers && !Array.isArray(init.headers) && !(init.headers instanceof Headers)
          ? init.headers["Authorization"]
          : undefined;
      expect(authHeader).toBe("Bearer fresh-access-token");
      return new Response(JSON.stringify([]), {
        status: 200,
        headers: { "Content-Type": "application/json" },
      });
    };

    const client = new GarminConnectClient({ fetchImpl });
    const onRotated = vi.fn(async () => undefined);

    const activities = await client.listRecentActivities(buildGarminTokenState(), 5, onRotated);

    expect(activities).toEqual([]);
    expect(calls).toHaveLength(3);
    expect(onRotated).toHaveBeenCalledTimes(1);
    expect(onRotated).toHaveBeenCalledWith({
      di_token: "fresh-access-token",
      di_refresh_token: "fresh-refresh-token",
      di_client_id: "redacted-client-id",
    });
  });

  it("classifies 403 WAF blocks, 429 rate limits, and malformed JSON explicitly", async () => {
    const wafClient = new GarminConnectClient({
      fetchImpl: async () => new Response("blocked", { status: 403 }),
    });
    await expect(
      wafClient.listRecentActivities(buildGarminTokenState(), 5, async () => undefined),
    ).rejects.toMatchObject({ code: "waf_blocked", status: 403 });

    const rateLimitClient = new GarminConnectClient({
      fetchImpl: async () => new Response("slow down", { status: 429 }),
    });
    await expect(
      rateLimitClient.listRecentActivities(buildGarminTokenState(), 5, async () => undefined),
    ).rejects.toMatchObject({ code: "rate_limited", status: 429 });

    const badJsonClient = new GarminConnectClient({
      fetchImpl: async () => new Response("not-json", { status: 200 }),
    });
    await expect(
      badJsonClient.listRecentActivities(buildGarminTokenState(), 5, async () => undefined),
    ).rejects.toBeInstanceOf(GarminApiError);
  });
});
