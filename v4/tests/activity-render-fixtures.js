#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const app = fs.readFileSync(path.join(__dirname, '..', 'panel', 'web', 'app.js'), 'utf8');
const start = app.indexOf('function activityEntryKey');
const end = app.indexOf('function renderRecentActions');
assert.ok(start >= 0 && end > start, 'Activity de-duplication helpers not found in app.js');

const context = {};
vm.createContext(context);
vm.runInContext(`${app.slice(start, end)}\nglobalThis.activityEntryKey = activityEntryKey; globalThis.uniqueActivityEntries = uniqueActivityEntries;`, context);

const accepted = { timestamp_ms:1000, kind:'event', event:'exclusions.scheduler', label:'Плановый запуск принят' };
const sameAccepted = { ...accepted };
const laterAccepted = { ...accepted, timestamp_ms:1001 };
const syncStart = { timestamp_ms:1000, kind:'exclusions-sync', job_id:'job-1', stage:'start', message:'Запуск фоновой задачи исключений' };

assert.equal(context.activityEntryKey(accepted), context.activityEntryKey(sameAccepted));
assert.equal(context.uniqueActivityEntries([accepted, sameAccepted, laterAccepted, syncStart]).length, 3);
assert.deepEqual(context.uniqueActivityEntries([syncStart, accepted, syncStart]), [syncStart, accepted]);

const renderEnd = app.indexOf('const exclusionsPhaseLabels');
assert.ok(renderEnd > end, 'Activity renderers not found in app.js');
const preview = { timestamp_ms:1002, kind:'event', event:'vpn.connect', label:'Подключено', result:'success' };
const renderContext = {
  state: { previewEvents:[], previewLoaded:false, previewError:false, journalEntries:[] },
  el: { recentPreview:{ innerHTML:'' }, recentActions:{ innerHTML:'' } },
  escapeHtml: (value) => String(value ?? ''),
  locationLabel: (value) => value,
  cliSummary: () => ({ label:'Служебная проверка', result:'success' }),
  rawCliOutput: () => '',
};
vm.createContext(renderContext);
vm.runInContext(app.slice(app.indexOf('function vpnMessage'), app.indexOf('function renderUpdateNotice')), renderContext);
assert.equal(renderContext.vpnUpdateMessage({result:'running', message:'Обновляем AdGuard VPN CLI'}), 'Обновляем AdGuard VPN');
assert.match(renderContext.vpnUpdateMessage({result:'success', message:'CLI обновлён; версия, списки и VPN проверены'}), /^AdGuard VPN обновлён\./);
assert.match(renderContext.vpnUpdateMessage({result:'error', message:'Недостаточно места: 1 КиБ'}), /обновление AdGuard VPN.*Недостаточно места/);
vm.runInContext(app.slice(start, renderEnd), renderContext);
renderContext.renderRecentPreview();
assert.match(renderContext.el.recentPreview.innerHTML, /Загружаем действия/);
assert.doesNotMatch(renderContext.el.recentPreview.innerHTML, /Действий пока нет/);
renderContext.state.previewLoaded = true;
renderContext.renderRecentPreview();
assert.match(renderContext.el.recentPreview.innerHTML, /Действий пока нет/);
renderContext.state.previewEvents = [{...preview, label:'Обновление CLI начато'}];
renderContext.renderRecentPreview();
assert.match(renderContext.el.recentPreview.innerHTML, /Обновление AdGuard VPN начато/);
renderContext.state.previewEvents = [preview];
renderContext.renderRecentPreview();
const previewMarkup = renderContext.el.recentPreview.innerHTML;
assert.match(previewMarkup, /Подключено/);
renderContext.state.journalEntries = [{ timestamp_ms:1, kind:'event', event:'exclusions.sync', label:'История другого дня', result:'success' }];
renderContext.renderRecentActions();
assert.equal(renderContext.el.recentPreview.innerHTML, previewMarkup, 'Journal rendering changed the main preview');
assert.match(renderContext.el.recentActions.innerHTML, /История другого дня/);
for (let refresh = 0; refresh < 5; refresh++) {
  renderContext.state.journalEntries = Array.from({ length:(refresh + 1) * 20 }, (_, timestamp_ms) => ({ timestamp_ms, kind:'cli', command:'adguardvpn-cli status', exit_code:0 }));
  renderContext.renderRecentActions();
  assert.equal(renderContext.el.recentPreview.innerHTML, previewMarkup, 'Technical records displaced the main preview');
}

const startup = app.slice(app.indexOf('renderRecentActions(); renderRecentPreview();'));
assert.ok(startup.indexOf('refreshRecentPreview().catch') < startup.indexOf("api('panel.snapshot.get')"), 'Recent events must start before the snapshot request');
assert.ok(!startup.includes('await refreshActivityDays(); await refreshActivity();'), 'Startup must not load the full journal');

console.log('Activity render fixtures passed');
