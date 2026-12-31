// Run in the isolated publisher after staging a patch, never in the producer.
import { execFileSync } from "node:child_process";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";

const photoFiles = new Set([
  "mushroom_catalog.json",
  "data/catalog/mushroom_catalog.js",
  "flutter_client/assets/catalog/catalog.json.gz",
]);
const regularModes = new Set(["000000", "100644", "100755"]);

export function validateIndex(mode, raw) {
  if (!["autonomy", "photos"].includes(mode)) throw new Error("Unknown patch policy");
  const fields = raw.split("\0");
  if (fields.pop() !== "" || !fields.length || fields.length % 2 !== 0) {
    throw new Error("Invalid or empty generated patch index");
  }
  for (let i = 0; i < fields.length; i += 2) {
    const header = /^:(\d{6}) (\d{6}) [0-9a-f]+ [0-9a-f]+ ([AMD])$/.exec(fields[i]);
    const path = fields[i + 1];
    const components = path.split("/");
    if (!header || !regularModes.has(header[1]) || !regularModes.has(header[2]) ||
      components.some((part) => !part || part === "." || part === ".." || /[\x00-\x1f\x7f\\]/.test(part))) {
      throw new Error("Generated patch requires manual review of file type or path");
    }
    if (mode === "photos") {
      const photoAsset = components.length === 3 && components[0] === "фото двійників (webp)" &&
        (components[2].endsWith(".webp") || components[2] === "ліцензія.txt");
      if ((!photoFiles.has(path) && !photoAsset) ||
        !["000000", "100644"].includes(header[1]) || !["000000", "100644"].includes(header[2])) {
        throw new Error("Generated photo patch outside reviewed data scope");
      }
    } else if (components.some((part) => /^\.git/i.test(part) || /^(AGENTS|CLAUDE)\.md$/i.test(part)) ||
      path.startsWith("scripts/ci/")) {
      throw new Error("Generated maintenance patch requires manual policy review");
    }
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [, , mode, base] = process.argv;
  if (!/^[0-9a-f]{40}$/.test(base ?? "")) throw new Error("Expected immutable base commit");
  const raw = execFileSync("git", ["diff", "--cached", "--raw", "-z", "--no-renames", "--no-ext-diff", base, "--"],
    { encoding: "utf8", maxBuffer: 16 * 1024 * 1024 });
  validateIndex(mode, raw);
  console.log("Generated patch index satisfies the publication policy");
}
