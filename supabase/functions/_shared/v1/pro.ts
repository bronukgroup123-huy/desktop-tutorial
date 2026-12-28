// B6.3: the database alone decides. Never use JWT metadata, client flags or the device clock.
import { HttpError } from "../http.ts";

export interface ProDb {
  rpc(fn: string, params: Record<string, unknown>): PromiseLike<{ data: unknown; error: unknown }>;
}

export async function getProFeatures(db: ProDb, userId: string): Promise<string[]> {
  const { data, error } = await db.rpc("get_pro_features", { p_user_id: userId });
  if (error || !Array.isArray(data) || data.some((x) => typeof x !== "string")) {
    throw new HttpError(503, "pro_check_unavailable", "Не вдалося перевірити доступ. Спробуйте ще раз.");
  }
  return data;
}

export function proFeature(db: ProDb, feature: string): (userId: string) => Promise<boolean> {
  return async (userId) => (await getProFeatures(db, userId)).includes(feature);
}
