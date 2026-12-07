import fs from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import {
  analyzeSourceText,
  analyzeTestSourceText,
  detectCircularImports,
} from "./astGuard";

const SRC_ROOT = path.resolve(import.meta.dirname, "../../src");
const TESTS_ROOT = path.resolve(import.meta.dirname, "..");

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
  it("passes across all production files under worker/src with zero circular imports", () => {
    const files = listTsFiles(SRC_ROOT);
    expect(files.length).toBeGreaterThan(0);

    const entries = files.map((filePath) => ({
      filePath,
      sourceText: fs.readFileSync(filePath, "utf8"),
    }));

    const fileViolations = entries.flatMap((entry) =>
      analyzeSourceText(SRC_ROOT, entry.filePath, entry.sourceText),
    );
    const cycleViolations = detectCircularImports(SRC_ROOT, entries);

    expect(fileViolations).toEqual([]);
    expect(cycleViolations).toEqual([]);
  });

  it("passes test hygiene checks across all files under worker/tests", () => {
    const testFiles = listTsFiles(TESTS_ROOT);
    expect(testFiles.length).toBeGreaterThan(0);

    const violations = testFiles.flatMap((filePath) =>
      analyzeTestSourceText(TESTS_ROOT, filePath, fs.readFileSync(filePath, "utf8")),
    );
    expect(violations).toEqual([]);
  });

  it("rejects api/ importing storage/ or providers/ directly via @/ alias", () => {
    const file = path.join(SRC_ROOT, "api/weeklyVertRoute.ts");
    const code = `
      import { readCache } from "@/storage/kv";
      import { fetchActivities } from "@/providers/garmin";
      export const x = [readCache, fetchActivities];
    `;

    const violations = analyzeSourceText(SRC_ROOT, file, code);
    expect(violations.map((v) => v.message)).toEqual([
      'Layer "api" must not import layer "storage" (via "@/storage/kv").',
      'Layer "api" must not import layer "providers" (via "@/providers/garmin").',
    ]);
  });

  it("allows api/ importing services/ and contracts/ via @/ alias", () => {
    const file = path.join(SRC_ROOT, "api/weeklyVertRoute.ts");
    const code = `
      import { getWeeklyVert } from "@/services/weeklyVertService";
      import type { WeeklyVertSummary } from "@/contracts/weeklyVert";
      export const x = getWeeklyVert;
      export type T = WeeklyVertSummary;
    `;

    expect(analyzeSourceText(SRC_ROOT, file, code)).toEqual([]);
  });

  it("rejects parent-relative ../ imports in src/ and tests/", () => {
    const srcFile = path.join(SRC_ROOT, "core/badRelative.ts");
    const srcCode = `import { SCHEMA_VERSION } from "../contracts/weeklyVert"; export const v = SCHEMA_VERSION;`;
    expect(analyzeSourceText(SRC_ROOT, srcFile, srcCode).map((v) => v.rule)).toEqual([
      "no-parent-relative-imports",
    ]);

    const testFile = path.join(TESTS_ROOT, "core/badRelative.test.ts");
    const testCode = `import { buildActivity } from "../factories/activityFactory"; export const f = buildActivity;`;
    expect(analyzeTestSourceText(TESTS_ROOT, testFile, testCode).map((v) => v.rule)).toEqual([
      "no-parent-relative-imports",
    ]);
  });

  it("detects direct and transitive circular imports across src/", () => {
    const entries = [
      {
        filePath: path.join(SRC_ROOT, "core/a.ts"),
        sourceText: `import { b } from "@/core/b"; export const a = b;`,
      },
      {
        filePath: path.join(SRC_ROOT, "core/b.ts"),
        sourceText: `import { c } from "@/core/c"; export const b = c;`,
      },
      {
        filePath: path.join(SRC_ROOT, "core/c.ts"),
        sourceText: `import { a } from "@/core/a"; export const c = a;`,
      },
    ];

    const violations = detectCircularImports(SRC_ROOT, entries);
    expect(violations).toHaveLength(1);
    expect(violations[0]?.rule).toBe("no-circular-imports");
    expect(violations[0]?.message).toContain("core/a -> core/b -> core/c -> core/a");
  });

  it("rejects double casts (as unknown as T) in src/", () => {
    const file = path.join(SRC_ROOT, "core/badCast.ts");
    const code = `export function sneak(x: string): number { return x as unknown as number; }`;

    const violations = analyzeSourceText(SRC_ROOT, file, code);
    expect(violations.map((v) => v.rule)).toEqual(["no-double-cast"]);
  });

  it("rejects raw string comparisons in src/ while allowing typeof checks", () => {
    const file = path.join(SRC_ROOT, "services/badStrings.ts");
    const code = `
      export function check(sport: string, val: unknown): boolean {
        if (typeof val === "string") {
          return sport === "stair_climbing";
        }
        return false;
      }
    `;

    const violations = analyzeSourceText(SRC_ROOT, file, code);
    expect(violations.map((v) => v.rule)).toEqual(["no-raw-string-comparisons"]);
    expect(violations[0]?.message).toContain('"stair_climbing"');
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
    const code = `import { round } from "@/core/elevation"; export const r = round;`;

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

  it("rejects skipped or focused tests (.skip, .only, .todo) in tests/", () => {
    const file = path.join(TESTS_ROOT, "core/skipped.test.ts");
    const code = `
      import { describe, it } from "vitest";
      describe.only("x", () => {
        it.skip("y", () => {});
        it.todo("z");
      });
    `;

    const violations = analyzeTestSourceText(TESTS_ROOT, file, code);
    expect(violations.map((v) => v.rule)).toEqual([
      "no-skipped-or-focused-tests",
      "no-skipped-or-focused-tests",
      "no-skipped-or-focused-tests",
    ]);
  });
});
