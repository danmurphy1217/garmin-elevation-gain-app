import type { KeyValueNamespaceLike } from "@/contracts/ports";

export class InMemoryKvNamespace implements KeyValueNamespaceLike {
  private readonly map = new Map<string, string>();

  async get(key: string): Promise<string | null> {
    return this.map.get(key) ?? null;
  }

  async put(key: string, value: string): Promise<void> {
    this.map.set(key, value);
  }

  readRaw(key: string): string | undefined {
    return this.map.get(key);
  }
}
