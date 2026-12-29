#!/usr/bin/env node
// npm-пакети з усіх deno.lock у форматі, який читає OSV-Scanner (`--lockfile osv-scanner:файл`).
import { readFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";

/** `@scope/a@1.2.3_peer@4.0.0` → { name: "@scope/a", version: "1.2.3" }. */
export function npmPackage(key) {
  const match = /^((?:@[^/@]+\/)?[^/@]+)@([^_]+)/.exec(key);
  if (!match) throw new Error(`deno.lock: unexpected npm key ${key}`);
  return { name: match[1], version: match[2], ecosystem: "npm" };
}

export function osvDocument(locks) {
  const unique = new Map();
  for (const lock of locks) {
    for (const key of Object.keys(lock.npm ?? {})) {
      const found = npmPackage(key);
      unique.set(`${found.name}@${found.version}`, { package: found });
    }
  }
  if (unique.size === 0) throw new Error("deno.lock: no npm packages found");
  return { results: [{ packages: [...unique.values()] }] };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const files = execFileSync("git", ["ls-files", "deno.lock", "*/deno.lock"], { encoding: "utf8" }).trim().split("\n");
  const doc = osvDocument(files.map((file) => JSON.parse(readFileSync(file, "utf8"))));
  console.error(`${doc.results[0].packages.length} npm packages from ${files.length} deno.lock files`);
  console.log(JSON.stringify(doc));
}
