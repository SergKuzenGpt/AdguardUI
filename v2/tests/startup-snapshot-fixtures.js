#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const app = fs.readFileSync(path.join(__dirname, '..', 'panel', 'web', 'app.js'), 'utf8');
const start = app.indexOf('async function backgroundApi(');
const end = app.indexOf('const localDay =', start);
assert.ok(start >= 0 && end > start);

const calls = [];
const rendered = { status:[], mode:[], locations:0, errors:[] };
const context = {
  state:{ busy:false, statusEpoch:0, modeEpoch:0, locationsEpoch:0, locations:[], favorites:new Set() },
  api:async (action, payload) => { calls.push({ action, payload }); return { connected:true }; },
  wait:async () => {},
  applyAppearance:() => {},
  setAppearanceControlsDisabled:() => {},
  renderStatus:(value) => rendered.status.push(value),
  renderMode:(value) => rendered.mode.push(value),
  renderLocations:() => { rendered.locations += 1; },
  showToast:(message) => rendered.errors.push(message),
  Date
};
vm.createContext(context);
vm.runInContext(app.slice(start, end) + '\nglobalThis.fixtures = { backgroundApi, loadSnapshot, refreshInitialStatus, refreshInitialCachedData };', context);
const f = context.fixtures;

(async () => {
  f.loadSnapshot({ appearance:{}, status:{ connected:true }, mode:{ value:'general' }, locations:{ locations:[{ city:'Riga' }] }, favorites:['LV|Latvia|Riga'] });
  assert.equal(rendered.status.length, 1);
  assert.equal(rendered.mode.length, 1);
  assert.equal(rendered.locations, 1);
  assert.equal(context.state.locations.length, 1);

  context.api = async (action, payload) => { calls.push({ action, payload }); return { value:'selective' }; };
  await f.refreshInitialCachedData('exclusions.mode.get', 'modeEpoch', context.renderMode);
  assert.equal(calls.at(-1).action, 'exclusions.mode.get', 'fresh snapshot must still trigger a mode request');
  assert.equal(rendered.mode.at(-1).value, 'selective', 'CLI mode must replace the saved mode');
  assert.match(app, /refreshInitialCachedData\('exclusions\.mode\.get', 'modeEpoch', renderMode\)/);
  assert.match(app, /refreshInitialCachedData\('locations\.list', 'locationsEpoch'/);
  assert.doesNotMatch(app, /if\s*\(!cacheFresh\(snapshot\?\.locations/);

  let attempts = 0;
  context.api = async (action, payload) => {
    calls.push({ action, payload });
    if (attempts++ === 0) { const error = new Error('busy'); error.code = 'OPERATION_IN_PROGRESS'; error.coalesceSince = 123; throw error; }
    return { connected:false };
  };
  await f.refreshInitialStatus();
  assert.equal(attempts, 2);
  assert.equal(calls.at(-1).payload.coalesce_since, 123);
  assert.equal(rendered.errors.length, 0);
  assert.equal(rendered.status.at(-1).connected, false);

  context.api = async () => { throw new Error('CLI unavailable'); };
  await f.refreshInitialStatus();
  assert.equal(rendered.status.at(-1), null);
  assert.equal(rendered.errors.at(-1), 'CLI unavailable');

  let resolveRequest;
  context.api = () => new Promise((resolve) => { resolveRequest = resolve; });
  const pending = f.refreshInitialStatus();
  await Promise.resolve();
  context.state.statusEpoch += 1;
  resolveRequest({ connected:true });
  await pending;
  assert.equal(rendered.status.at(-1), null, 'late background status must not replace a manual result');

  context.api = () => new Promise((resolve) => { resolveRequest = resolve; });
  const previousModeCount = rendered.mode.length;
  const pendingMode = f.refreshInitialCachedData('exclusions.mode.get', 'modeEpoch', context.renderMode);
  await Promise.resolve();
  context.state.modeEpoch += 1;
  resolveRequest({ value:'general' });
  await pendingMode;
  assert.equal(rendered.mode.length, previousModeCount, 'late background mode must not replace a manual result');
  console.log('Startup snapshot fixtures passed');
})().catch((error) => { console.error(error); process.exitCode = 1; });
