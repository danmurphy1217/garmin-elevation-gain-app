import type { WorkerRuntimeEnv } from "@/contracts/ports";
import { createWorkerServices } from "@/services/runtime";

export async function handleWorkerScheduled(env: WorkerRuntimeEnv): Promise<void> {
  const { syncService } = createWorkerServices(env);
  await syncService.runSync();
}
