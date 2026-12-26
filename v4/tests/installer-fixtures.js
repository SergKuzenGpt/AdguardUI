#!/usr/bin/env node
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.join(__dirname, '..');
const read = (...parts) => fs.readFileSync(path.join(root, ...parts), 'utf8');
const deploy = read('installer', 'deploy.ps1');
const prepare = read('installer', 'prepare.ps1');
const installer = read('install-panel-v4.ps1');
const transport = read('router-shell.ps1');
const manifest = [...deploy.matchAll(/^\s*'([^']+)' = @\{ Source = Join-Path \$root '([^']+)'; Target = '([^']+)'; Mode = (\d+) \}/gm)]
  .map((match) => ({stage:match[1], source:match[2], target:match[3], mode:Number(match[4])}));
assert.equal(manifest.length, 17, 'deployment manifest was not parsed');
assert.doesNotMatch(prepare, /openssl-util/);
assert.match(deploy, /backend\/panel-verify/);
for (const arch of ['mipsle','mips','arm','arm64','amd64']) {
  const elf = require('node:zlib').gunzipSync(fs.readFileSync(path.join(root,'verifier','bin',arch+'.gz')));
  assert.equal(elf.toString('hex',0,4),'7f454c46');
  assert.equal(elf[5],arch==='mips'?2:1);
  assert.equal(arch==='mips'?elf.readUInt16BE(18):elf.readUInt16LE(18),{mips:8,mipsle:8,arm:40,arm64:183,amd64:62}[arch]);
}
function allFiles(directory) {
  return fs.readdirSync(path.join(root, directory), {withFileTypes:true}).flatMap((entry) => {
    const name = path.posix.join(directory, entry.name);
    return entry.isDirectory() ? allFiles(name) : [name];
  });
}
const shippable = ['panel', 'diagnostics'].flatMap(allFiles).sort();
const preparationSources = ['panel/backend/adguard-vpn-panel-crond', 'panel/backend/adguard-vpn-panel-crontab'];
assert.deepEqual(manifest.map((entry) => entry.source).concat(preparationSources).sort(), shippable, 'every shippable file must be installed exactly once');
assert.equal(new Set(manifest.map((entry) => entry.target)).size, manifest.length, 'installation targets must be unique');
assert.ok(manifest.every((entry) => entry.target.startsWith('/opt/') && [644, 700, 755].includes(entry.mode)));
assert.match(prepare, /panel\/backend\/adguard-vpn-panel-crond/);
assert.match(prepare, /panel\/backend\/adguard-vpn-panel-crontab/);
assert.match(deploy, /foreach \(\$item in \$installFiles\.GetEnumerator\(\)\) \{/);
assert.match(deploy, /ALL_CURRENT=true/);
assert.match(deploy, /installed file differs from staged source/);
assert.match(prepare, /Managed scheduler is current; skipping configuration and restart/);
assert.match(prepare, /New package lighttpd configuration backup/);
assert.match(prepare, /\$PACKAGES_INSTALLED.*system configuration save/s);
assert.match(installer, /New-PrepareScript/);
assert.match(installer, /New-DeployScript/);
assert.equal((installer.match(/Invoke-RouterSingleSessionScript/g) || []).length, 1);
assert.equal((transport.match(/\$process\.Start\(\)/g) || []).length, 1);
assert.match(transport, /NumberOfPasswordPrompts=1/);
assert.match(transport, /ConnectionAttempts=1/);
assert.match(transport, /StandardInput\.Write\("exec sh`n"\)/);
assert.match(transport, /if \(-not \$ready\) \{/);
assert.match(transport, /New-RouterSingleSessionTransport -RemoteScript \$RemoteScript/);
assert.doesNotMatch(transport, /StrictHostKeyChecking=no|UserKnownHostsFile=\/dev\/null/);
assert.ok(!fs.existsSync(path.join(root, '1-prepare-panel-v2.cmd')));
assert.ok(!fs.existsSync(path.join(root, '2-deploy-panel-v2.cmd')));
console.log('Installer payload and one-session fixtures passed');
