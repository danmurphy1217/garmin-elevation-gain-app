import type { Clock, SyncService, WeeklyVertService, WorkerRuntimeEnv } from "@/contracts/ports";
import { GarminConnectClient } from "@/providers/garminClient";
import { CloudflareKvVertStore } from "@/storage/kvStore";
import { GarminSyncService } from "./syncService";
import { DefaultWeeklyVertService } from "./weeklyVertService";

const DEFAULT_TIMEZONE = "America/New_York";

export interface WorkerServices {
  syncService: SyncService;
  weeklyVertService: WeeklyVertService;
}

class SystemClock implements Clock {
  nowUtcIso(): string {
    return new Date().toISOString();
  }
}

export function createWorkerServices(env: WorkerRuntimeEnv): WorkerServices {
  const provider = new GarminConnectClient({
    connectIqAppId: env.CONNECT_IQ_APP_ID,
  });
  const store = new CloudflareKvVertStore(env.VERT_KV, env.TOKEN_ENCRYPTION_KEY);
  const clock = new SystemClock();
  const timezone = env.USER_TIMEZONE?.trim() || DEFAULT_TIMEZONE;

  const syncService = new GarminSyncService(provider, store, clock, { timezone });
  const weeklyVertService = new DefaultWeeklyVertService(store, syncService);

  return { syncService, weeklyVertService };
}
