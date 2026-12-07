import type { SyncRunResult } from "@/contracts/garmin";
import type { SyncService, VertStore, WeeklyVertService } from "@/contracts/ports";
import type { WeeklyVertSummary } from "@/contracts/weeklyVert";

export class DefaultWeeklyVertService implements WeeklyVertService {
  private readonly store: VertStore;
  private readonly syncService: SyncService;

  constructor(store: VertStore, syncService: SyncService) {
    this.store = store;
    this.syncService = syncService;
  }

  async getSummary(): Promise<WeeklyVertSummary | null> {
    return this.store.getWeeklyVertSummary();
  }

  async triggerSync(): Promise<SyncRunResult> {
    return this.syncService.runSync();
  }
}
