import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import test from "node:test";

import osmtogeojson from "osmtogeojson";

const require = createRequire(import.meta.url);
const { DOMParser } = require("@xmldom/xmldom");
const { version: xmldomVersion } = require("@xmldom/xmldom/package.json");

function majorMinor(version) {
  const [major, minor] = version.split(".").map(Number);
  return { major, minor };
}

test("osmtogeojson resolves a patched xmldom release", () => {
  const { major, minor } = majorMinor(xmldomVersion);
  assert.ok(
    major > 0 || minor >= 9,
    `expected @xmldom/xmldom >= 0.9.0, resolved ${xmldomVersion}`,
  );
});

test("patched parser remains compatible with Overpass JSON", () => {
  const result = osmtogeojson({
    elements: [
      { type: "node", id: 1, lat: 50.0, lon: 30.0 },
      { type: "node", id: 2, lat: 50.0, lon: 30.01 },
      { type: "node", id: 3, lat: 50.01, lon: 30.01 },
      { type: "node", id: 4, lat: 50.01, lon: 30.0 },
      {
        type: "way",
        id: 10,
        nodes: [1, 2, 3, 4, 1],
        tags: { landuse: "forest" },
      },
    ],
  });

  assert.equal(result.type, "FeatureCollection");
  assert.equal(result.features.length, 1);
  assert.equal(result.features[0].geometry.type, "Polygon");
});

test("patched parser remains compatible with OSM XML", () => {
  const xml = new DOMParser().parseFromString(`
    <osm version="0.6">
      <node id="1" lat="50.0" lon="30.0" />
      <node id="2" lat="50.0" lon="30.01" />
      <node id="3" lat="50.01" lon="30.01" />
      <node id="4" lat="50.01" lon="30.0" />
      <way id="10">
        <nd ref="1"/><nd ref="2"/><nd ref="3"/><nd ref="4"/><nd ref="1"/>
        <tag k="landuse" v="forest"/>
      </way>
    </osm>
  `, "text/xml");
  const result = osmtogeojson(xml);

  assert.equal(result.type, "FeatureCollection");
  assert.equal(result.features.length, 1);
  assert.equal(result.features[0].geometry.type, "Polygon");
});

test("osmtogeojson resolves patched htmlparser2 / domutils (GHSA-42h4-gpjh-8xhf, GHSA-f3vc-4w2g-4762, GHSA-5pwf-qwq7-cwxj)", () => {
  // htmlparser2 ≥ 11 не віддає package.json через "exports" — версії беремо з lock-файлу
  const lock = JSON.parse(readFileSync(new URL("../../package-lock.json", import.meta.url), "utf8"));
  const versionOf = (name) =>
    Object.entries(lock.packages).find(([path]) => path.endsWith(`node_modules/${name}`))?.[1].version ?? "0.0.0";
  const parserVersion = versionOf("htmlparser2");
  const domutilsVersion = versionOf("domutils");
  assert.ok(majorMinor(parserVersion).major >= 11, `expected htmlparser2 >= 11, resolved ${parserVersion}`);
  const d = majorMinor(domutilsVersion);
  assert.ok(d.major > 4 || (d.major === 4 && d.minor >= 1), `expected domutils >= 4.1, resolved ${domutilsVersion}`);
  for (const [path, meta] of Object.entries(lock.packages)) {
    if (path.endsWith("node_modules/domutils")) {
      const v = majorMinor(meta.version);
      assert.ok(v.major > 4 || (v.major === 4 && v.minor >= 1), `${path} ${meta.version} is vulnerable`);
    }
  }
});

test("osmtogeojson streaming OSM XML parser (CLI) still works with the patched htmlparser2", () => {
  const parser = require("osmtogeojson/parse_osmxml.js");
  const json = parser.parseFromString(`
    <osm version="0.6">
      <node id="1" lat="50.0" lon="30.0"/>
      <node id="2" lat="50.0" lon="30.01"/>
      <way id="10"><nd ref="1"/><nd ref="2"/><tag k="highway" v="track"/></way>
    </osm>
  `);
  assert.equal(json.elements.length, 3);
  const way = json.elements.find((e) => e.type === "way");
  assert.deepEqual(way.nodes, ["1", "2"]);
  assert.equal(way.tags.highway, "track");
});
