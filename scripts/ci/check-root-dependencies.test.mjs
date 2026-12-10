import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import dotenv from "dotenv";
import sharp from "sharp";
import { createClient } from "@supabase/supabase-js";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const packageJson = JSON.parse(readFileSync(resolve(root, "package.json"), "utf8"));
const dependencies = packageJson.dependencies ?? {};

test("root production dependencies stay on reviewed releases", () => {
  assert.equal(dependencies["@supabase/supabase-js"], "^2.120.0");
  assert.equal(dependencies.dotenv, "^18.0.10");
  assert.equal(dependencies.sharp, "^0.35.6");
});

test("retired web-only Supabase helpers are not production dependencies", () => {
  assert.equal(Object.hasOwn(dependencies, "@supabase/server"), false);
  assert.equal(Object.hasOwn(dependencies, "@supabase/ssr"), false);
});

test("Supabase client initializes without a network request", () => {
  const client = createClient("https://example.supabase.co", "public-anon-key", {
    auth: {
      autoRefreshToken: false,
      detectSessionInUrl: false,
      persistSession: false,
    },
  });

  assert.equal(typeof client.from("forest_zones").select, "function");
  assert.equal(typeof client.storage.from("mushroom-photos").upload, "function");
});

test("dotenv parser keeps quoted values intact", () => {
  assert.deepEqual(dotenv.parse('SUPABASE_URL="https://example.supabase.co"\nENABLED=true\n'), {
    SUPABASE_URL: "https://example.supabase.co",
    ENABLED: "true",
  });
});

test("sharp can encode the image format used by data scripts", async () => {
  const { info } = await sharp({
    create: {
      width: 1,
      height: 1,
      channels: 4,
      background: { r: 36, g: 93, b: 58, alpha: 1 },
    },
  })
    .png()
    .toBuffer({ resolveWithObject: true });

  assert.equal(info.format, "png");
  assert.equal(info.width, 1);
  assert.equal(info.height, 1);
});
