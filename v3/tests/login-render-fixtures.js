#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const app = fs.readFileSync(path.join(__dirname, '..', 'panel', 'web', 'app.js'), 'utf8');
const start = app.indexOf('function formatLoginDuration');
const end = app.indexOf('function renderLoginTiming');
assert.ok(start >= 0 && end > start, 'Login timing helpers not found in app.js');

const context = {};
vm.createContext(context);
vm.runInContext(app.slice(start, end) + '\nglobalThis.formatLoginDuration = formatLoginDuration; globalThis.loginIsPending = loginIsPending;', context);

assert.equal(context.formatLoginDuration(0), '0:00');
assert.equal(context.formatLoginDuration(61001), '1:02');
assert.equal(context.loginIsPending({ running:true, exit_code:null }), true);
assert.equal(context.loginIsPending({ running:false, exit_code:null }), true, 'start race must keep polling');
assert.equal(context.loginIsPending({ running:false, exit_code:0 }), false);
assert.match(app, /result\?\.error\?\.code === 'NOT_LOGGED_IN'\) setAuthRequired\(true\)/);
assert.match(app, /refreshInitialStatus\(\)/);
assert.match(app, /auth\.login\.speed/);

const authStart = app.indexOf('function setAuthRequired');
const authEnd = app.indexOf('function showToast');
const busyStart = app.indexOf('function setBusy');
const busyEnd = app.indexOf('async function api', busyStart);
assert.ok(authStart >= 0 && authEnd > authStart && busyStart >= 0 && busyEnd > busyStart, 'Button state helpers not found in app.js');

const button = () => ({ disabled:false, hasAttribute:() => false, classList:{ toggle:() => {} } });
const loginButton = button();
const busyContext = {
  state:{ busy:false, authRequired:false, appearanceReady:true, currentStatus:null, currentMode:null, exclusions:null, loginData:null },
  el:{ btnLogin:loginButton, btnLoginSpeed:button(), btnDisconnect:button(), btnConnectLast:button(), btnFastest:button(), btnRefreshStatus:button(), btnRefreshLocations:button(), btnModeGeneral:button(), btnModeSelective:button(), btnCliUpdate:button(), cliUpdateNotice:button(), cliUpdateMessage:{} },
  document:{ querySelectorAll:() => [loginButton] },
  setAppearanceControlsDisabled:() => {},
  setExclusionsControls:() => {},
  renderLocationSelection:() => {},
  updateActivityLoadMore:() => {}
};
vm.createContext(busyContext);
vm.runInContext(app.slice(authStart, authEnd) + '\n' + app.slice(busyStart, busyEnd) + '\nglobalThis.setBusy = setBusy; globalThis.setAuthRequired = setAuthRequired;', busyContext);

busyContext.setAuthRequired(false);
busyContext.setBusy(true);
busyContext.setBusy(false);
assert.equal(loginButton.disabled, true, 'Finishing an unrelated operation must not enable login');
busyContext.setBusy(true);
busyContext.setAuthRequired(true);
assert.equal(loginButton.disabled, true, 'Login stays temporarily blocked while another operation is running');
busyContext.setBusy(false);
assert.equal(loginButton.disabled, false, 'A real login-required state must survive busy-state restoration');
busyContext.setAuthRequired(false);
assert.equal(loginButton.disabled, true, 'Successful login must disable the button again');

console.log('Login render fixtures passed');
