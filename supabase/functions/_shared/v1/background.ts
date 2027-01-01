// Робота за розкладом бази: відповідаємо одразу, працюємо після відповіді.
//
// pg_net не бере нових запитів, доки не завершено попередні, а через ту саму чергу щохвилини працює Наглядач.
// Тож завдання розкладу просить `x-mr-background: 1` і не тримає чергу. Перевірка ключа — до виклику `answerFirst`.

import { ok } from "../http.ts";
import { logProviderFailure } from "../log-safe.ts";

/** Продовжити роботу після відповіді (EdgeRuntime.waitUntil). */
export type Background = (work: Promise<void>) => void;

/** 202 і робота у фоні, якщо про це просять; інакше `null` — виконати до відповіді. */
export function answerFirst(
  req: Request,
  background: Background | undefined,
  name: string,
  work: () => Promise<unknown>,
): Response | null {
  if (!background || req.headers.get("x-mr-background") !== "1") return null;
  background(
    work().then(
      (summary) => console.info(`[${name}] background`, summary),
      (err) => logProviderFailure("error", `[${name}] background failed:`, err),
    ),
  );
  return ok({ started: true }, req, 202);
}
