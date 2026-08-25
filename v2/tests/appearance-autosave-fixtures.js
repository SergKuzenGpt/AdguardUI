#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const app = fs.readFileSync(path.join(__dirname, '..', 'panel', 'web', 'app.js'), 'utf8');
const start = app.indexOf('const APPEARANCE_MAX_OPACITY');
const end = app.indexOf('const escapeHtml');
assert.ok(start >= 0 && end > start, 'Appearance autosave helpers not found in app.js');

const context = { setTimeout, clearTimeout, Set };
vm.createContext(context);
vm.runInContext(`
  ${app.slice(start, end)}
  globalThis.transparencyFromPanelOpacity = transparencyFromPanelOpacity;
  globalThis.panelOpacityFromTransparency = panelOpacityFromTransparency;
  globalThis.createAppearanceSaveController = createAppearanceSaveController;
`, context);

const tick = (milliseconds = 0) => new Promise((resolve) => setTimeout(resolve, milliseconds));

(async () => {
  assert.equal(context.transparencyFromPanelOpacity('0.00'), '0.90');
  assert.equal(context.transparencyFromPanelOpacity('0.90'), '0.00');
  assert.equal(context.panelOpacityFromTransparency('0.90'), '0.00');
  assert.equal(context.panelOpacityFromTransparency('0.00'), '0.90');
  assert.equal(context.panelOpacityFromTransparency('2'), '0.00');

  const debounced = [];
  const debounceController = context.createAppearanceSaveController({ save:async (batch) => debounced.push(batch), onError:assert.fail, delay:15 });
  debounceController.queue({ device:'desktop' });
  debounceController.queue({ device:'desktop' });
  debounceController.queue({ device:'desktop' });
  await tick(40);
  assert.deepEqual(JSON.parse(JSON.stringify(debounced)), [{ theme:false, devices:['desktop'] }]);

  const batches = [];
  const resolvers = [];
  let active = 0, maxActive = 0;
  const serialController = context.createAppearanceSaveController({
    save:(batch) => new Promise((resolve) => {
      active += 1;
      maxActive = Math.max(maxActive, active);
      batches.push(JSON.parse(JSON.stringify(batch)));
      resolvers.push(() => { active -= 1; resolve(); });
    }),
    onError:assert.fail,
    delay:15
  });
  serialController.queue({ device:'desktop' }, true);
  serialController.queue({ theme:true }, true);
  serialController.queue({ device:'mobile' }, true);
  await tick();
  assert.equal(batches.length, 1);
  resolvers.shift()();
  await tick();
  assert.deepEqual(batches[1], { theme:true, devices:['mobile'] });
  resolvers.shift()();
  await tick();
  assert.equal(maxActive, 1, 'appearance writes must be serialized');

  let errors = 0;
  const failedController = context.createAppearanceSaveController({ save:async () => { throw new Error('offline'); }, onError:() => { errors += 1; }, delay:1 });
  failedController.queue({ theme:true }, true);
  await tick();
  assert.equal(errors, 1);
  assert.deepEqual(JSON.parse(JSON.stringify(failedController.pending())), { theme:true, devices:[] }, 'failed changes stay pending for pagehide or the next interaction');

  console.log('appearance autosave fixtures passed');
})().catch((error) => { console.error(error); process.exitCode = 1; });
