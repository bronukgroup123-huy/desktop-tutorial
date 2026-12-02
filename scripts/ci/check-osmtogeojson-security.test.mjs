import assert from "node:assert/strict";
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
