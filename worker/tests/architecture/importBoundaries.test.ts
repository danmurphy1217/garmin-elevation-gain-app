import fs from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { analyzeSourceText } from "./astGuard";

const SRC_ROOT = path.resolve(import.meta.dirname, "../../src");

function listTsFiles(dir: string): string[] {
  const results: string[] = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      results.push(...listTsFiles(full));
    } else if (entry.isFile() && entry.name.endsWith(".ts")) {
      results.push(full);
    }
  }
  return results;
}

describe("Architecture AST guard", () => {
  it("passes across all production files under worker/src", () => {
    const files = listTsFiles(SRC_ROOT);
    expect(files.length).toBeGreaterThan(0);

    const violations = files.flatMap((file) =>
      analyzeSourceText(SRC_ROOT, file, fs.readFileSync(file, "utf8")),
    );
    expect(violations).toEqual([]);
  });

  it("rejects api/ importing storage/ or providers/ directly", () => {
    const file = path.join(SRC_ROOT, "api/weeklyVertRoute.ts");
    const code = `
      import { readCache } from "../storage/kv";
      import { fetchActivities } from "../providers/garmin";
      export const x = [readCache, fetchActivities];
    `;

    const violations = analyzeSourceText(SRC_ROOT, file, code);
    expect(violations.map((v) => v.message)).toEqual([
      'Layer "api" must not import layer "storage" (via "../storage/kv").',
      'Layer "api" must not import layer "providers" (via "../providers/garmin").',
    ]);
  });

  it("allows api/ importing services/ and contracts/", () => {
    const file = path.join(SRC_ROOT, "api/weeklyVertRoute.ts");
    const code = `
      import { getWeeklyVert } from "../services/weeklyVertService";
      import type { WeeklyVertSummary } from "../contracts/weeklyVert";
      export const x = getWeeklyVert;
      export type T = WeeklyVertSummary;
    `;

    expect(analyzeSourceText(SRC_ROOT, file, code)).toEqual([]);
  });

  it("rejects core/ using live clock or fetch I/O", () => {
    const file = path.join(SRC_ROOT, "core/bad.ts");
    const code = `
      export async function broken(): Promise<number> {
        await fetch("https://example.com");
        await globalThis.fetch("https://example.com");
        const d = new Date();
        return Date.now() + d.getTime();
      }
    `;

    const violations = analyzeSourceText(SRC_ROOT, file, code);
    expect(violations.map((v) => v.rule)).toEqual([
      "core-no-io",
      "core-no-io",
      "core-deterministic-clock",
      "core-deterministic-clock",
    ]);
  });

  it("rejects contracts/ importing other internal layers", () => {
    const file = path.join(SRC_ROOT, "contracts/bad.ts");
    const code = `import { round } from "../core/elevation"; export const r = round;`;

    const violations = analyzeSourceText(SRC_ROOT, file, code);
    expect(violations).toHaveLength(1);
    expect(violations[0]?.rule).toBe("layer-import-boundary");
  });

  it("rejects @ts-ignore and eslint-disable directives in src/", () => {
    const file = path.join(SRC_ROOT, "core/suppressed.ts");
    const code = `
      // @ts-ignore
      export const a = 1;
      /* eslint-disable no-console */
      export const b = 2;
    `;

    const violations = analyzeSourceText(SRC_ROOT, file, code);
    expect(violations.map((v) => v.rule)).toEqual([
      "no-lint-or-type-suppressions",
      "no-lint-or-type-suppressions",
    ]);
  });
});
