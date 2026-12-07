import { describe, expect, it } from "vitest";
import {
  CloudflareKvVertStore,
  GARMIN_TOKENS_KV_KEY,
} from "@/storage/kvStore";
import {
  buildGarminTokenState,
  buildWeeklyVertSummary,
  TEST_AES_KEY_BASE64,
  TEST_ALT_AES_KEY_BASE64,
} from "@tests/factories/summaryFactory";
import { InMemoryKvNamespace } from "@tests/helpers/inMemoryKv";

describe("CloudflareKvVertStore", () => {
  it("encrypts Garmin tokens with AES-256-GCM at rest and decrypts cleanly", async () => {
    const kv = new InMemoryKvNamespace();
    const store = new CloudflareKvVertStore(kv, TEST_AES_KEY_BASE64);
    const tokens = buildGarminTokenState({
      di_token: "super-secret-access-token",
      di_refresh_token: "super-secret-refresh-token",
    });

    await store.putGarminTokens(tokens);

    const rawStored = kv.readRaw(GARMIN_TOKENS_KV_KEY);
    expect(rawStored).toBeDefined();
    expect(rawStored).toContain('"alg":"A256GCM"');
    expect(rawStored).not.toContain("super-secret-access-token");
    expect(rawStored).not.toContain("super-secret-refresh-token");

    const loaded = await store.getGarminTokens();
    expect(loaded).toEqual(tokens);
  });

  it("uses a fresh random IV on every token write", async () => {
    const kv = new InMemoryKvNamespace();
    const store = new CloudflareKvVertStore(kv, TEST_AES_KEY_BASE64);
    const tokens = buildGarminTokenState();

    await store.putGarminTokens(tokens);
    const firstCiphertext = kv.readRaw(GARMIN_TOKENS_KV_KEY);

    await store.putGarminTokens(tokens);
    const secondCiphertext = kv.readRaw(GARMIN_TOKENS_KV_KEY);

    expect(firstCiphertext).not.toBe(secondCiphertext);
  });

  it("rejects decryption with a different AES key", async () => {
    const kv = new InMemoryKvNamespace();
    const writer = new CloudflareKvVertStore(kv, TEST_AES_KEY_BASE64);
    const wrongReader = new CloudflareKvVertStore(kv, TEST_ALT_AES_KEY_BASE64);

    await writer.putGarminTokens(buildGarminTokenState());

    await expect(wrongReader.getGarminTokens()).rejects.toThrow();
  });

  it("rejects AES keys that do not decode to 32 bytes", async () => {
    const store = new CloudflareKvVertStore(new InMemoryKvNamespace(), btoa("too-short"));
    await expect(store.putGarminTokens(buildGarminTokenState())).rejects.toThrow(/32 bytes/);
  });

  it("round-trips WeeklyVertSummary and returns null before first write", async () => {
    const kv = new InMemoryKvNamespace();
    const store = new CloudflareKvVertStore(kv, TEST_AES_KEY_BASE64);

    expect(await store.getWeeklyVertSummary()).toBeNull();

    const summary = buildWeeklyVertSummary();
    await store.putWeeklyVertSummary(summary);

    expect(await store.getWeeklyVertSummary()).toEqual(summary);
  });
});
