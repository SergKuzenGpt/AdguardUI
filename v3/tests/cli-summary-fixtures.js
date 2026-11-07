#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const app = fs.readFileSync(path.join(__dirname, '..', 'panel', 'web', 'app.js'), 'utf8');
const start = app.indexOf('function cleanCliText');
const end = app.indexOf('function rawCliOutput');
assert.ok(start >= 0 && end > start, 'CLI summary helpers not found in app.js');

const context = {};
vm.createContext(context);
vm.runInContext(`
  const modeLabel = (value) => value === 'general' ? 'General' : value === 'selective' ? 'Selective' : '—';
  const locationLabel = (value) => value || '—';
  ${app.slice(start, end)}
  globalThis.cliMode = cliMode;
  globalThis.cliSummary = cliSummary;
`, context);

const summary = (command, stdout) => context.cliSummary({ command, stdout, exit_code: 0 });

assert.equal(context.cliMode('Current exclusion mode is \x1b[1mGENERAL\x1b[0m'), 'General');
assert.equal(summary('/opt/bin/adguardvpn-cli site-exclusions mode', 'Current exclusion mode is GENERAL').label, 'Текущий режим: General');
assert.equal(summary('/opt/bin/adguardvpn-cli site-exclusions mode general', 'Exclusion mode is already set to GENERAL').label, 'Режим уже выбран: General');
assert.equal(summary('/opt/bin/adguardvpn-cli site-exclusions mode selective', 'Exclusion mode changed to SELECTIVE').label, 'Режим переключён: Selective');
assert.equal(summary('/opt/bin/adguardvpn-cli site-exclusions mode general', 'Exclusion mode is already set').label, 'Режим уже выбран');

console.log('CLI summary fixtures passed');
