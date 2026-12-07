import type { ScheduledController } from "@cloudflare/workers-types";
import { handleWorkerScheduled } from "@/api/cronHandler";
import { handleWorkerFetch, type WorkerRuntimeEnv } from "@/api/httpHandler";

export default {
  async fetch(request: Request, env: WorkerRuntimeEnv): Promise<Response> {
    return handleWorkerFetch(request, env);
  },

  async scheduled(_controller: ScheduledController, env: WorkerRuntimeEnv): Promise<void> {
    await handleWorkerScheduled(env);
  },
};
