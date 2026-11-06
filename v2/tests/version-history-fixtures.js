#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const root = path.join(__dirname, '..');
const read = (...parts) => fs.readFileSync(path.join(root, ...parts), 'utf8');
const version = read('VERSION').trim();
const html = read('panel', 'web', 'index.html');
const app = read('panel', 'web', 'app.js');
const changelog = read('CHANGELOG.md');
const history = JSON.parse(read('panel', 'web', 'version-history.json'));
const deploy = read('2-deploy-panel-v2.ps1');
const escapedVersion = version.replaceAll('.', '\\.');

assert.match(version, /^\d+\.\d+\.\d+$/, 'VERSION must use SemVer');
assert.equal(version, '2.9.2');
assert.match(app, new RegExp("const PANEL_VERSION = '" + escapedVersion + "';"));
assert.match(html, new RegExp('<title>AdGuard VPN Panel v' + escapedVersion + '</title>'));
assert.match(html, new RegExp('<h1>AdGuard VPN Panel v' + escapedVersion + '</h1>'));
assert.match(html, new RegExp('style\\.css\\?v=' + escapedVersion));
assert.match(html, new RegExp('app\\.js\\?v=' + escapedVersion));
assert.match(changelog, new RegExp('^## ' + escapedVersion + ' —', 'm'));
assert.equal(history.current_version, version);
assert.equal(history.releases.filter((entry) => entry.version === version).length, 1);
assert.ok(history.prehistory.some((entry) => entry.title.startsWith('v1')), 'v1 prehistory is required');
assert.deepEqual(history.releases.map((entry) => entry.version), ['2.9.2', '2.9.1', '2.9.0', '2.8.1', '2.8.0', '2.7.1', '2.7.0', '2.6.2', '2.6.1', '2.6.0', '2.5.0', '2.4.2', '2.4.1', '2.4.0', '2.3.2', '2.3.0', '2.1.5', '2.1.3', '2.0.0']);
assert.match(deploy, /web\/version-history\.json/);
assert.match(deploy, /cp "\$STAGE\/web\/version-history\.json" "\$WEB_DIR\/version-history\.json"/);
assert.match(deploy, /Join-Path \$root 'diagnostics\/exclusions-sync-verify-readonly\.sh'/);
assert.match(deploy, /backend\/snapshot-refresh\.sh/);
assert.match(deploy, /SNAPSHOT_CRON_JOB/);
assert.ok(fs.existsSync(path.join(root, 'diagnostics', 'exclusions-sync-verify-readonly.sh')));

const start = app.indexOf('function versionHistoryMarkup');
const end = app.indexOf('function renderVersionHistoryFallback');
assert.ok(start >= 0 && end > start, 'Version history markup helper not found');
const context = { PANEL_VERSION:version, escapeHtml:(value) => String(value ?? '').replace(/[&<>"']/g, (char) => ({ '&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;' }[char])) };
vm.createContext(context);
vm.runInContext(app.slice(start, end) + '\nglobalThis.versionHistoryMarkup = versionHistoryMarkup;', context);
const markup = context.versionHistoryMarkup(history);
assert.match(markup, new RegExp('Текущая версия: v' + escapedVersion));
assert.match(markup, /v1 — предыстория проекта/);
assert.match(markup, /Исправлен браузерный вход/);

console.log('Version history fixtures passed');
