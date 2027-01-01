import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";

const VERSION = /^\d{14}$/;

/**
 * Історія міграцій на сервері з `supabase migration list --output-format json`.
 * Усе незрозуміле — помилка: краще зупинити деплой, ніж накотити міграції на базу з невідомим станом.
 */
export function checkMigrationHistory(text) {
  let rows;
  try {
    rows = JSON.parse(text).migrations;
  } catch {
    throw new Error("Migration list is not valid JSON — refusing to touch the database.");
  }
  if (!Array.isArray(rows) || rows.length === 0) {
    throw new Error("Migration list is empty or has an unknown shape — refusing to touch the database.");
  }

  const applied = [], pending = [], remoteOnly = [];
  for (const row of rows) {
    const { local, remote } = row ?? {};
    for (const value of [local, remote]) {
      if (value !== "" && !(typeof value === "string" && VERSION.test(value))) {
        throw new Error(`Unexpected migration list row: ${JSON.stringify(row)}`);
      }
    }
    if (local && remote && local === remote) applied.push(local);
    else if (local && !remote) pending.push(local);
    else if (remote && !local) remoteOnly.push(remote);
    else throw new Error(`Unexpected migration list row: ${JSON.stringify(row)}`);
  }

  if (applied.length === 0) {
    throw new Error("Remote migration history is empty — refusing to re-run all migrations. Repair history first.");
  }
  if (remoteOnly.length) {
    throw new Error(`Applied on the server but missing in the repository: ${remoteOnly.join(", ")}`);
  }
  const lastApplied = applied.toSorted().at(-1);
  const stale = pending.filter((version) => version < lastApplied);
  if (stale.length) {
    throw new Error(`Pending migrations older than the last applied one (${lastApplied}): ${stale.join(", ")}`);
  }
  return { applied: applied.length, lastApplied, pending };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try {
    const { applied, lastApplied, pending } = checkMigrationHistory(readFileSync(process.argv[2], "utf8"));
    console.log(`applied=${applied} last_applied=${lastApplied}`);
    console.log(pending.length ? `pending: ${pending.join(", ")}` : "no pending migrations");
  } catch (error) {
    console.log(`::error::${error.message}`);
    process.exitCode = 1;
  }
}
