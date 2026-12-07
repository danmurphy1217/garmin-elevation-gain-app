import { describe, expect, it, vi } from "vitest";
import { handleHttpRequest } from "@/api/httpHandler";
import type { WeeklyVertService } from "@/contracts/ports";
import { TokensNotConfiguredError } from "@/services/syncService";
import {
  buildSyncRunResult,
  buildWeeklyVertSummary,
} from "@tests/factories/summaryFactory";

const VALID_TOKEN = "test-bearer-token-123";

function createMockWeeklyVertService(
  overrides: Partial<WeeklyVertService> = {},
): WeeklyVertService {
  return {
    getSummary: vi.fn(async () => buildWeeklyVertSummary()),
    triggerSync: vi.fn(async () => buildSyncRunResult()),
    ...overrides,
  };
}

describe("handleHttpRequest", () => {
  it("returns 200 on GET /health without authentication", async () => {
    const service = createMockWeeklyVertService();
    const resp = await handleHttpRequest(
      new Request("https://worker.example/health", { method: "GET" }),
      VALID_TOKEN,
      service,
    );

    expect(resp.status).toBe(200);
    expect(await resp.json()).toEqual({ ok: true, service: "garmin-elevation-worker" });
    expect(service.getSummary).not.toHaveBeenCalled();
  });

  it("rejects missing or invalid Bearer tokens with 401", async () => {
    const service = createMockWeeklyVertService();

    const missing = await handleHttpRequest(
      new Request("https://worker.example/v1/weekly-vert"),
      VALID_TOKEN,
      service,
    );
    expect(missing.status).toBe(401);

    const wrong = await handleHttpRequest(
      new Request("https://worker.example/v1/weekly-vert", {
        headers: { Authorization: "Bearer wrong-token" },
      }),
      VALID_TOKEN,
      service,
    );
    expect(wrong.status).toBe(401);
    expect(service.getSummary).not.toHaveBeenCalled();
  });

  it("returns cached WeeklyVertSummary JSON on GET /v1/weekly-vert", async () => {
    const expected = buildWeeklyVertSummary();
    const service = createMockWeeklyVertService({
      getSummary: vi.fn(async () => expected),
    });

    const resp = await handleHttpRequest(
      new Request("https://worker.example/v1/weekly-vert", {
        headers: { Authorization: `Bearer ${VALID_TOKEN}` },
      }),
      VALID_TOKEN,
      service,
    );

    expect(resp.status).toBe(200);
    expect(resp.headers.get("Cache-Control")).toBe("no-store");
    expect(await resp.json()).toEqual(expected);
  });

  it("returns 404 when no weekly summary has been synced yet", async () => {
    const service = createMockWeeklyVertService({
      getSummary: vi.fn(async () => null),
    });

    const resp = await handleHttpRequest(
      new Request("https://worker.example/v1/weekly-vert", {
        headers: { Authorization: `Bearer ${VALID_TOKEN}` },
      }),
      VALID_TOKEN,
      service,
    );

    expect(resp.status).toBe(404);
    expect(await resp.json()).toEqual({ error: "not_synced_yet" });
  });

  it("triggers sync on POST /v1/sync and maps missing-token errors to 503", async () => {
    const syncResult = buildSyncRunResult({ patched_count: 2 });
    const okService = createMockWeeklyVertService({
      triggerSync: vi.fn(async () => syncResult),
    });

    const okResp = await handleHttpRequest(
      new Request("https://worker.example/v1/sync", {
        method: "POST",
        headers: { Authorization: `Bearer ${VALID_TOKEN}` },
      }),
      VALID_TOKEN,
      okService,
    );
    expect(okResp.status).toBe(200);
    expect(await okResp.json()).toEqual(syncResult);

    const unseededService = createMockWeeklyVertService({
      triggerSync: vi.fn(async () => {
        throw new TokensNotConfiguredError();
      }),
    });
    const unseededResp = await handleHttpRequest(
      new Request("https://worker.example/v1/sync", {
        method: "POST",
        headers: { Authorization: `Bearer ${VALID_TOKEN}` },
      }),
      VALID_TOKEN,
      unseededService,
    );
    expect(unseededResp.status).toBe(503);
    expect(await unseededResp.json()).toEqual({ error: "tokens_not_configured" });

    const failingService = createMockWeeklyVertService({
      triggerSync: vi.fn(async () => {
        throw new Error("internal upstream secret detail");
      }),
    });
    const failResp = await handleHttpRequest(
      new Request("https://worker.example/v1/sync", {
        method: "POST",
        headers: { Authorization: `Bearer ${VALID_TOKEN}` },
      }),
      VALID_TOKEN,
      failingService,
    );
    expect(failResp.status).toBe(502);
    expect(await failResp.json()).toEqual({ error: "sync_failed" });
  });

  it("returns 405 for unsupported HTTP methods and 404 for unknown routes", async () => {
    const service = createMockWeeklyVertService();

    const wrongMethod = await handleHttpRequest(
      new Request("https://worker.example/v1/weekly-vert", {
        method: "POST",
        headers: { Authorization: `Bearer ${VALID_TOKEN}` },
      }),
      VALID_TOKEN,
      service,
    );
    expect(wrongMethod.status).toBe(405);

    const unknownRoute = await handleHttpRequest(
      new Request("https://worker.example/v1/does-not-exist", {
        headers: { Authorization: `Bearer ${VALID_TOKEN}` },
      }),
      VALID_TOKEN,
      service,
    );
    expect(unknownRoute.status).toBe(404);
  });
});
