import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';

const read = path => fs.readFileSync(new URL('../../' + path, import.meta.url), 'utf8');
const adr = read('docs/DECISIONS.md');
const setup = read('docs/PRO_SETUP.md');
const plan = read('docs/BACKEND_PLAN.md');
const gate = read('docs/PRO_RELEASE_GATE.md');

test('ADR distinguishes immediate live visibility removal from private retention', () => {
  assert.doesNotMatch(adr, /сам трек видаляється|Закрили похід — трек і останнє місце видалено|трек видаляється після «Я вдома»/u);
  assert.match(adr, /24 години/);
  assert.match(adr, /7 днів після завершення Pro/);
  assert.match(adr, /30 днів від закриття походу/);
});

test('setup and release gate require a privacy-policy disclosure and staged retention lifecycle', () => {
  assert.match(setup, /політик[ау] приватності[^\n]*24 години[^\n]*7 днів[^\n]*30 днів/u);
  assert.match(setup, /7 днів після завершення Pro/u);
  assert.match(plan, /7 днів після завершення Pro/u);
  assert.match(gate, /7 днів після завершення Pro/u);
  assert.doesNotMatch(setup, /При простроченні\/поверненні Pro діє безкоштовне правило/u);
});
