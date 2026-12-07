import fs from "node:fs";
import path from "node:path";
import { z } from "zod";
import type { FetchLike } from "@/providers/garminClient";

const CassetteInteractionSchema = z.object({
  request: z.object({
    method: z.string().min(1),
    url: z.string().url(),
    body: z.unknown().optional(),
  }),
  response: z.object({
    status: z.number().int(),
    headers: z.record(z.string()).default({}),
    body: z.unknown(),
  }),
});

const CassetteFileSchema = z.object({
  name: z.string().min(1),
  scrubbed: z.literal(true),
  interactions: z.array(CassetteInteractionSchema).min(1),
});

export interface RecordedCall {
  method: string;
  url: string;
  headers: Record<string, string>;
  body: string | null;
}

export interface CassetteReplayHandle {
  fetchImpl: FetchLike;
  calls: RecordedCall[];
}

const CASSETTES_DIR = path.resolve(import.meta.dirname, "../cassettes");

function normalizeHeaders(headers: RequestInit["headers"]): Record<string, string> {
  if (!headers) {
    return {};
  }
  if (headers instanceof Headers) {
    return Object.fromEntries(headers.entries());
  }
  if (Array.isArray(headers)) {
    return Object.fromEntries(headers);
  }
  const result: Record<string, string> = {};
  for (const [key, value] of Object.entries(headers)) {
    result[key] = typeof value === "string" ? value : value.join(", ");
  }
  return result;
}

export function createCassetteReplay(cassetteFilename: string): CassetteReplayHandle {
  const fullPath = path.join(CASSETTES_DIR, cassetteFilename);
  const rawJson: unknown = JSON.parse(fs.readFileSync(fullPath, "utf8"));
  const cassette = CassetteFileSchema.parse(rawJson);

  let cursor = 0;
  const calls: RecordedCall[] = [];

  const fetchImpl: FetchLike = async (input: string, init?: RequestInit): Promise<Response> => {
    const method = (init?.method ?? "GET").toUpperCase();
    const headers = normalizeHeaders(init?.headers);
    const body = typeof init?.body === "string" ? init.body : null;
    calls.push({ method, url: input, headers, body });

    const next = cassette.interactions[cursor];
    if (!next) {
      throw new Error(
        `Cassette "${cassette.name}" exhausted in strict replay mode on ${method} ${input}`,
      );
    }
    if (next.request.method.toUpperCase() !== method || next.request.url !== input) {
      throw new Error(
        `Cassette "${cassette.name}" mismatch at index ${String(cursor)}: expected ${next.request.method} ${next.request.url}, got ${method} ${input}`,
      );
    }
    cursor += 1;

    return new Response(JSON.stringify(next.response.body), {
      status: next.response.status,
      headers: {
        "Content-Type": "application/json",
        ...next.response.headers,
      },
    });
  };

  return { fetchImpl, calls };
}
