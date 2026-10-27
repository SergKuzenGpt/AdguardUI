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

console.log('Activity render fixtures passed');
