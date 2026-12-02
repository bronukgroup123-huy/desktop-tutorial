import { assert, assertEquals } from "jsr:@std/assert";
import { handle } from "../../functions/_shared/http.ts";
import {
  handlePhotoCleanup,
  type PhotoCleanupDeps,
  type StorageListEntry,
} from "../../functions/_shared/v1/photo-cleanup.ts";

const URL = "http://localhost/v1-photo-cleanup";
const KEY = "server-secret";
const USER = "11111111-1111-4111-8111-111111111111";
const ORPHAN = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa.jpg";
const REFERENCED = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb.png";
const RECENT = "cccccccc-cccc-4ccc-8ccc-cccccccccccc.webp";
const NOW = new Date("2026-12-02T06:00:00.000Z");

const folder = (name: string): StorageListEntry => ({ id: null, name });
const file = (
  name: string,
  updatedAt: string,
  size: number,
): StorageListEntry => ({
  id: crypto.randomUUID(),
  name,
  created_at: updatedAt,
  updated_at: updatedAt,
  metadata: { size },
});

function request(key = KEY, body: unknown = { mode: "dry_run" }): Request {
  return new Request(URL, {
    method: "POST",
    headers: { "content-type": "application/json", "x-mr-server-key": key },
    body: JSON.stringify(body),
  });
}

function fixture(overrides: Partial<PhotoCleanupDeps> = {}) {
  const recorded: Array<Record<string, unknown>> = [];
  const listCalls: string[] = [];
  const entries: Record<string, StorageListEntry[]> = {
    "": [folder(USER), folder("picks")],
    [USER]: [
      file(ORPHAN, "2026-11-28T05:00:00.000Z", 140),
      file(REFERENCED, "2026-11-28T06:00:00.000Z", 210),
      file(RECENT, "2026-12-01T05:00:00.000Z", 300),
      file("notes.txt", "2026-11-20T05:00:00.000Z", 20),
    ],
  };
  const deps: PhotoCleanupDeps = {
    serviceKeys: [KEY],
    now: () => NOW,
    list: (prefix, options) => {
      listCalls.push(prefix);
      return Promise.resolve({
        data: (entries[prefix] ?? []).slice(
          options.offset,
          options.offset + options.limit,
        ),
        error: null,
      });
    },
    findReferenced: (paths) =>
      Promise.resolve({
        data: paths.filter((path) => path === `${USER}/${REFERENCED}`),
        error: null,
      }),
    record: (summary) => {
      recorded.push(summary as unknown as Record<string, unknown>);
      return Promise.resolve({ error: null });
    },
    ...overrides,
  };
  return { deps, recorded, listCalls };
}

Deno.test("B3.0b dry-run: рахує лише старі чернетки без посилання, нічого не видаляє", async () => {
  const f = fixture();
  const res = await handle((req) => handlePhotoCleanup(req, f.deps))(request());
  const json = await res.json();

  assertEquals(res.status, 200);
  assertEquals(json.data, {
    mode: "dry_run",
    cutoff_at: "2026-11-29T06:00:00.000Z",
    scanned_objects: 4,
    eligible_objects: 2,
    referenced_objects: 1,
    candidate_objects: 1,
    candidate_bytes: 140,
    deleted_objects: 0,
    truncated: false,
  });
  assertEquals(f.recorded, [json.data]);
  const serialized = JSON.stringify(json);
  assert(!serialized.includes(ORPHAN));
  assert(!serialized.includes(USER));
});

Deno.test("B3.0b dry-run: delete-режим відхиляється до доступу до Storage", async () => {
  const f = fixture();
  const res = await handle((req) => handlePhotoCleanup(req, f.deps))(
    request(KEY, { mode: "delete" }),
  );
  assertEquals(res.status, 422);
  assertEquals((await res.json()).error, "dry_run_only");
  assertEquals(f.listCalls, []);
  assertEquals(f.recorded, []);
});

Deno.test("B3.0b dry-run: лише точний handler-only server key", async () => {
  for (
    const req of [
      new Request(URL, { method: "POST", body: "{}" }),
      request("wrong"),
      new Request(URL, {
        method: "POST",
        headers: { authorization: `Bearer ${KEY}` },
        body: JSON.stringify({ mode: "dry_run" }),
      }),
      new Request(URL, {
        method: "POST",
        headers: { apikey: KEY },
        body: JSON.stringify({ mode: "dry_run" }),
      }),
    ]
  ) {
    const f = fixture();
    const res = await handle((r) => handlePhotoCleanup(r, f.deps))(req);
    assertEquals(res.status, 401);
    assertEquals(f.listCalls, []);
  }
});

Deno.test("B3.0b dry-run: ліміт сканування позначає неповний результат", async () => {
  const f = fixture({ pageSize: 2, maxScannedObjects: 2 });
  const res = await handle((req) => handlePhotoCleanup(req, f.deps))(request());
  const data = (await res.json()).data;
  assertEquals(data.scanned_objects, 2);
  assertEquals(data.candidate_objects, 1);
  assertEquals(data.referenced_objects, 1);
  assertEquals(data.truncated, true);
  assertEquals(data.deleted_objects, 0);
});

Deno.test("B3.0b dry-run: збій Storage закривається 500 без фальшивого звіту", async () => {
  const f = fixture({
    list: () =>
      Promise.resolve({
        data: null,
        error: { message: "storage unavailable" },
      }),
  });
  const res = await handle((req) => handlePhotoCleanup(req, f.deps))(request());
  assertEquals(res.status, 500);
  assertEquals((await res.json()).error, "storage_error");
  assertEquals(f.recorded, []);
});
