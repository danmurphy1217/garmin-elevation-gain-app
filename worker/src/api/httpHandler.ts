import type { WeeklyVertService, WorkerRuntimeEnv } from "@/contracts/ports";
import { createWorkerServices } from "@/services/runtime";
import { TokensNotConfiguredError } from "@/services/syncService";

export enum HttpMethod {
  Get = "GET",
  Post = "POST",
}

export enum ApiRoute {
  Health = "/health",
  WeeklyVert = "/v1/weekly-vert",
  Sync = "/v1/sync",
}

const BEARER_PREFIX = "Bearer ";

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
    },
  });
}

async function constantTimeEqual(a: string, b: string): Promise<boolean> {
  const encoder = new TextEncoder();
  const [hashA, hashB] = await Promise.all([
    crypto.subtle.digest("SHA-256", encoder.encode(a)),
    crypto.subtle.digest("SHA-256", encoder.encode(b)),
  ]);
  const bytesA = new Uint8Array(hashA);
  const bytesB = new Uint8Array(hashB);
  let diff = 0;
  for (let i = 0; i < bytesA.length; i += 1) {
    diff |= (bytesA[i] ?? 0) ^ (bytesB[i] ?? 0);
  }
  return diff === 0;
}

async function isAuthorized(request: Request, expectedToken: string): Promise<boolean> {
  if (!expectedToken) {
    return false;
  }
  const authHeader = request.headers.get("Authorization");
  if (!authHeader || !authHeader.startsWith(BEARER_PREFIX)) {
    return false;
  }
  const candidate = authHeader.slice(BEARER_PREFIX.length);
  if (!candidate) {
    return false;
  }
  return constantTimeEqual(candidate, expectedToken);
}

export async function handleHttpRequest(
  request: Request,
  apiToken: string,
  weeklyVertService: WeeklyVertService,
): Promise<Response> {
  const url = new URL(request.url);

  if (url.pathname === ApiRoute.Health) {
    if (request.method !== HttpMethod.Get) {
      return jsonResponse({ error: "method_not_allowed" }, 405);
    }
    return jsonResponse({ ok: true, service: "garmin-elevation-worker" }, 200);
  }

  if (!(await isAuthorized(request, apiToken))) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }

  if (url.pathname === ApiRoute.WeeklyVert) {
    if (request.method !== HttpMethod.Get) {
      return jsonResponse({ error: "method_not_allowed" }, 405);
    }
    const summary = await weeklyVertService.getSummary();
    if (summary === null) {
      return jsonResponse({ error: "not_synced_yet" }, 404);
    }
    return jsonResponse(summary, 200);
  }

  if (url.pathname === ApiRoute.Sync) {
    if (request.method !== HttpMethod.Post) {
      return jsonResponse({ error: "method_not_allowed" }, 405);
    }
    try {
      const result = await weeklyVertService.triggerSync();
      return jsonResponse(result, 200);
    } catch (err) {
      if (err instanceof TokensNotConfiguredError) {
        return jsonResponse({ error: "tokens_not_configured" }, 503);
      }
      return jsonResponse({ error: "sync_failed" }, 502);
    }
  }

  return jsonResponse({ error: "not_found" }, 404);
}

export async function handleWorkerFetch(
  request: Request,
  env: WorkerRuntimeEnv,
): Promise<Response> {
  const { weeklyVertService } = createWorkerServices(env);
  return handleHttpRequest(request, env.API_TOKEN, weeklyVertService);
}

export type { WorkerRuntimeEnv };
