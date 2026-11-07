#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const app = fs.readFileSync(path.join(__dirname, '..', 'panel', 'web', 'app.js'), 'utf8');
const section = (start, end) => {
  const first = app.indexOf(start), last = app.indexOf(end, first);
  assert.ok(first >= 0 && last > first, `Missing app.js section: ${start}`);
  return app.slice(first, last);
};
const deferred = () => {
  let resolve, reject;
  const promise = new Promise((yes, no) => { resolve = yes; reject = no; });
  return { promise, resolve, reject };
};

(async () => {
  const apiResponse = deferred(), journal = deferred();
  const calls = [], notices = [], rendered = [];
  const execution = {
    state:{ busy:false },
    setBusy(value) { this.state.busy = value; calls.push(`busy:${value}`); },
    showToast(message, type) { notices.push({ message, type }); },
    refreshVisibleActivity(options) { calls.push('journal'); assert.equal(options.silent, true); return journal.promise; }
  };
  execution.setBusy = execution.setBusy.bind(execution);
  vm.createContext(execution);
  vm.runInContext(section('async function execute(', 'function updateClearFilterButton()') + '\nglobalThis.execute = execute;', execution);

  const pending = execution.execute('Работа...', 'Готово', () => apiResponse.promise, (data) => { rendered.push(data); }, null, { fastComplete:true });
  assert.equal(execution.state.busy, true, 'The main API request still blocks another VPN action');
  let secondStarted = false;
  await execution.execute('Вторая...', 'Готово', () => { secondStarted = true; });
  assert.equal(secondStarted, false);
  apiResponse.resolve({ value:'selective' });
  await pending;
  assert.equal(rendered[0].value, 'selective');
  assert.equal(execution.state.busy, false, 'Journal completion must not hold the busy state');
  assert.equal(notices.at(-1).message, 'Готово');
  assert.equal(calls.at(-1), 'journal');
  journal.reject(new Error('Journal unavailable'));
  await Promise.resolve();
  assert.equal(notices.at(-1).message, 'Готово', 'Journal failure must not replace the VPN result');

  const errorJournal = deferred(), recovery = deferred();
  execution.refreshVisibleActivity = () => errorJournal.promise;
  const failed = await execution.execute('Работа...', 'Готово', async () => { throw new Error('CLI failed'); }, null, () => recovery.promise, { fastComplete:true });
  assert.equal(failed, undefined);
  assert.equal(execution.state.busy, false);
  assert.equal(notices.at(-1).message, 'CLI failed', 'The API error appears before reconciliation');
  recovery.resolve(); errorJournal.resolve();

  const modeButtons = [new Set(), new Set()];
  const modeContext = {
    state:{ busy:true, currentMode:{ value:'selective' } },
    el:{ btnModeGeneral:{ classList:{ toggle(name, active) { if (active) modeButtons[0].add(name); else modeButtons[0].delete(name); } } },
         btnModeSelective:{ classList:{ toggle(name, active) { if (active) modeButtons[1].add(name); else modeButtons[1].delete(name); } } } }
  };
  vm.createContext(modeContext);
  vm.runInContext(section('function updateSmartButtons()', 'async function api(') + '\nglobalThis.updateSmartButtons = updateSmartButtons;', modeContext);
  modeContext.updateSmartButtons();
  assert.equal(modeButtons[0].has('active-mode'), false);
  assert.equal(modeButtons[1].has('active-mode'), true, 'Confirmed mode highlights while controls are busy');

  const statusResponse = deferred();
  const reconciled = [];
  const syncContext = {
    state:{ statusEpoch:1, locationsEpoch:0, locations:[], favorites:new Set() },
    api(action) { if (action === 'vpn.status.get') return statusResponse.promise; if (action === 'locations.list') return Promise.resolve({ locations:[{ city:'Riga' }] }); return Promise.resolve({ favorites:[] }); },
    renderStatus(value) { reconciled.push(value); },
    renderLocations() { reconciled.push('locations'); }
  };
  vm.createContext(syncContext);
  vm.runInContext(section('async function refreshLocations(', 'async function backgroundApi(') + '\nglobalThis.syncAfterFailedConnect = syncAfterFailedConnect;', syncContext);
  const stale = syncContext.syncAfterFailedConnect();
  syncContext.state.statusEpoch += 1;
  statusResponse.resolve({ connected:false });
  await stale;
  assert.deepEqual(reconciled, [], 'An older failed connection must not overwrite a newer action');
  syncContext.api = (action) => action === 'vpn.status.get' ? Promise.resolve({ connected:false }) : action === 'locations.list' ? Promise.resolve({ locations:[{ city:'Riga' }] }) : Promise.resolve({ favorites:[] });
  await syncContext.syncAfterFailedConnect();
  assert.equal(reconciled[0].connected, false, 'Current reconciliation updates the actual VPN state');
  assert.equal(reconciled[1], 'locations');
  const lateLocations = deferred();
  let locationsStarted = false;
  syncContext.api = (action) => {
    if (action === 'vpn.status.get') return Promise.resolve({ connected:false });
    if (action === 'locations.list') { locationsStarted = true; return lateLocations.promise; }
    return Promise.resolve({ favorites:[] });
  };
  const beforeLateLocations = reconciled.length;
  const pendingLocations = syncContext.syncAfterFailedConnect();
  for (let i = 0; i < 10 && !locationsStarted; i += 1) await Promise.resolve();
  assert.equal(locationsStarted, true);
  syncContext.state.locationsEpoch += 1;
  lateLocations.resolve({ locations:[{ city:'Vilnius' }] });
  await pendingLocations;
  assert.equal(reconciled.length, beforeLateLocations + 1, 'Late locations must not replace a newer list');

  const journalNotices = [];
  const diagnostics = { localDay:() => '2026-11-06', refreshActivityDays:async () => { throw new Error('Journal unavailable'); }, refreshActivity:async () => {}, showToast:(message) => journalNotices.push(message) };
  vm.createContext(diagnostics);
  vm.runInContext(section('async function refreshDiagnosticsJournal(', "el.btnDiagnostics.addEventListener") + '\nglobalThis.refreshDiagnosticsJournal = refreshDiagnosticsJournal;', diagnostics);
  await diagnostics.refreshDiagnosticsJournal({ silent:true });
  assert.deepEqual(journalNotices, []);
  await diagnostics.refreshDiagnosticsJournal();
  assert.deepEqual(journalNotices, ['Journal unavailable'], 'Explicit diagnostics still reports its error');

  console.log('VPN fast completion fixtures passed');
})().catch((error) => { console.error(error); process.exitCode = 1; });
