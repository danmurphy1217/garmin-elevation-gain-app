import { GarminTokenStateSchema, type GarminTokenState } from "@/contracts/garmin";
import type { KeyValueNamespaceLike, VertStore } from "@/contracts/ports";
import { WeeklyVertSummarySchema, type WeeklyVertSummary } from "@/contracts/weeklyVert";
import { decryptJson, encryptJson } from "./crypto";

export const WEEKLY_VERT_KV_KEY = "weekly_vert:v1";
export const GARMIN_TOKENS_KV_KEY = "garmin_tokens:v1";

export class CloudflareKvVertStore implements VertStore {
  private readonly kv: KeyValueNamespaceLike;
  private readonly encryptionKey: string;

  constructor(kv: KeyValueNamespaceLike, encryptionKey: string) {
    this.kv = kv;
    this.encryptionKey = encryptionKey;
  }

  async getWeeklyVertSummary(): Promise<WeeklyVertSummary | null> {
    const raw = await this.kv.get(WEEKLY_VERT_KV_KEY);
    if (raw === null) {
      return null;
    }
    const parsed: unknown = JSON.parse(raw);
    return WeeklyVertSummarySchema.parse(parsed);
  }

  async putWeeklyVertSummary(summary: WeeklyVertSummary): Promise<void> {
    const validated = WeeklyVertSummarySchema.parse(summary);
    await this.kv.put(WEEKLY_VERT_KV_KEY, JSON.stringify(validated));
  }

  async getGarminTokens(): Promise<GarminTokenState | null> {
    const raw = await this.kv.get(GARMIN_TOKENS_KV_KEY);
    if (raw === null) {
      return null;
    }
    const decrypted = await decryptJson(raw, this.encryptionKey);
    return GarminTokenStateSchema.parse(decrypted);
  }

  async putGarminTokens(tokens: GarminTokenState): Promise<void> {
    const validated = GarminTokenStateSchema.parse(tokens);
    const encrypted = await encryptJson(validated, this.encryptionKey);
    await this.kv.put(GARMIN_TOKENS_KV_KEY, encrypted);
  }
}
