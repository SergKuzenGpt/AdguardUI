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
const escapedVersion = version.replaceAll('.', '\\.');

assert.match(version, /^\d+\.\d+\.\d+$/, 'VERSION must use SemVer');
assert.equal(history.releases[0].version, version);
assert.match(app, new RegExp("const PANEL_VERSION = '" + escapedVersion + "';"));
assert.match(html, new RegExp('<title>AdGuard VPN Panel v' + escapedVersion + '</title>'));
assert.match(html, new RegExp('<h1>Панель управления v' + escapedVersion + '</h1>'));
assert.match(html, new RegExp('style\\.css\\?v=' + escapedVersion));
assert.match(html, new RegExp('app\\.js\\?v=' + escapedVersion));
assert.match(changelog, new RegExp('^## ' + escapedVersion + ' —', 'm'));
assert.equal(history.current_version, version);
assert.equal(history.releases.filter((entry) => entry.version === version).length, 1);
assert.ok(history.prehistory.some((entry) => entry.title.startsWith('v1')), 'v1 prehistory is required');
assert.deepEqual(history.releases.slice(history.releases.findIndex(x => x.version === "4.0.0")).map((entry) => entry.version), ['4.0.0', '3.1.0', '3.0.4', '3.0.3', '3.0.2', '3.0.1', '3.0.0', '2.9.2', '2.9.1', '2.9.0', '2.8.1', '2.8.0', '2.7.1', '2.7.0', '2.6.2', '2.6.1', '2.6.0', '2.5.0', '2.4.2', '2.4.1', '2.4.0', '2.3.2', '2.3.0', '2.1.5', '2.1.3', '2.0.0']);

const start = app.indexOf('function versionHistoryMarkup');
const end = app.indexOf('function renderVersionHistoryFallback');
assert.ok(start >= 0 && end > start, 'Version history markup helper not found');
const context = { PANEL_VERSION:version, escapeHtml:(value) => String(value ?? '').replace(/[&<>"']/g, (char) => ({ '&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;' }[char])) };
vm.createContext(context);
vm.runInContext(app.slice(start, end) + '\nglobalThis.versionHistoryMarkup = versionHistoryMarkup;', context);
const markup = context.versionHistoryMarkup(history);
assert.match(markup, new RegExp('Версия панели управления: v' + escapedVersion));
assert.match(markup, /v1 — первая версия панели/);
assert.match(markup, /История изменений/);
assert.equal(markup.split('v' + version + '<').length - 1, 1);
assert.ok(markup.includes('<h3>v' + history.releases[1].version + '<time'));
assert.ok(markup.includes('datetime="2026-08-19">19.08.2026</time>'));
assert.equal(markup.split(history.releases[0].summary).length - 1, 1);
assert.match(markup, /Начало проекта/);
assert.match(markup, /Вход через браузер показывает время ожидания/);

console.log('Version history fixtures passed');

