import { z } from "zod";

export const GarminTokenStateSchema = z.object({
  di_token: z.string().min(1),
  di_refresh_token: z.string().min(1),
  di_client_id: z.string().min(1),
  updated_at: z.string().datetime({ offset: true }).optional(),
});
export type GarminTokenState = z.infer<typeof GarminTokenStateSchema>;

export const GarminRefreshResponseSchema = z.object({
  access_token: z.string().min(1),
  refresh_token: z.string().min(1).optional(),
  expires_in: z.number().positive().optional(),
});
export type GarminRefreshResponse = z.infer<typeof GarminRefreshResponseSchema>;

export const GarminActivityTypeRawSchema = z.object({
  typeKey: z.string().min(1),
  typeId: z.number().int().optional(),
});

export const GarminActivityRawSchema = z.object({
  activityId: z.union([z.number().int().positive(), z.string().min(1)]),
  activityName: z.string().nullable().optional(),
  startTimeGMT: z.string().min(1).optional(),
  beginTimestamp: z.number().int().positive().optional(),
  activityType: GarminActivityTypeRawSchema,
  elevationGain: z.number().nullable().optional(),
  floorsClimbed: z.number().nullable().optional(),
  steps: z.number().nullable().optional(),
});
export type GarminActivityRaw = z.infer<typeof GarminActivityRawSchema>;

export const GarminConnectIqFieldRawSchema = z.object({
  appID: z.string().optional(),
  fieldNumber: z.number().int().nonnegative().optional(),
  developerFieldNumber: z.number().int().nonnegative().optional(),
  key: z.string().optional(),
  name: z.string().optional(),
  value: z.union([z.number(), z.string(), z.null()]).optional(),
});
export type GarminConnectIqFieldRaw = z.infer<typeof GarminConnectIqFieldRawSchema>;

export const ConnectIqIndoorMetricsSchema = z.object({
  indoorAscentM: z.number().nonnegative().nullable(),
  floorsClimbed: z.number().nonnegative().nullable(),
});
export type ConnectIqIndoorMetrics = z.infer<typeof ConnectIqIndoorMetricsSchema>;

export const StairStepperPatchPayloadSchema = z.object({
  activityId: z.string().min(1),
  summaryDTO: z.object({
    floorsClimbed: z.number().positive(),
    elevationGain: z.number().positive(),
  }),
});
export type StairStepperPatchPayload = z.infer<typeof StairStepperPatchPayloadSchema>;

export const SyncRunResultSchema = z.object({
  synced_at: z.string().datetime({ offset: true }),
  activities_fetched: z.number().int().nonnegative(),
  patched_count: z.number().int().nonnegative(),
  patch_failed_count: z.number().int().nonnegative(),
  current_week_total_m: z.number().nonnegative(),
  tokens_refreshed: z.boolean(),
});
export type SyncRunResult = z.infer<typeof SyncRunResultSchema>;
