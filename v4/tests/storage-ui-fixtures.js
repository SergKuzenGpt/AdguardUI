'use strict';
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const app = fs.readFileSync(require.resolve('../panel/web/app.js'),'utf8');
const html = fs.readFileSync(require.resolve('../panel/web/index.html'),'utf8');
const nodes = {};
const q = id => {
  assert.ok(html.includes('id="' + id + '"'));
  return nodes[id] ??= {
    dataset:{}, addEventListener(_, cb){ this.click = cb; },
    classList:{add(){this.hidden=true;},remove(){this.hidden=false;},toggle(_,hide){this.hidden=hide;}}
  };
};
const calls = [];
let allow = false;
let data = {total:56424,free:20824,candidates:30720,previous:'4.2.0',freed:0};
const context = {q, API_URL:'/cgi', AbortSignal, confirm:()=>allow,
  fetch: async (url,options) => {calls.push({url,options});return {ok:true,json:async()=>data};}};
vm.runInNewContext(app.slice(app.indexOf('let storageLoading'),app.indexOf('function closeDiagnostics')),context);
(async()=>{
  await q('storageRefresh').click();
  assert.equal(q('storageMeter').value,35600);
  assert.match(q('storageEstimate').textContent,/30 МиБ/);
  assert.equal(q('storageClean').disabled,false);
  await q('storageDrop').click();
  await q('storageClean').click();
  assert.equal(calls.length,1);
  allow=true;
  data={...data,candidates:0,freed:16,free:20840};
  await q('storageClean').click();
  assert.equal(calls.at(-1).url,'/cgi?panel-clean');
  assert.match(q('storageInfo').textContent,/Освобождено 16 КиБ/);
  assert.equal(q('storageClean').disabled,true);
  assert.equal(q('storageDrop').classList.hidden,false);
  data={...data,previous:''};
  await q('storageDrop').click();
  assert.equal(calls.at(-1).options.headers['X-Panel-Version'],'4.2.0');
  assert.equal(q('storageDrop').classList.hidden,true);
  data={error:'busy'};
  await q('storageRefresh').click();
  assert.equal(q('storageClean').disabled,true);
  assert.equal(q('storageRefresh').disabled,false);
  console.log('Storage UI fixtures passed');
})().catch(err=>{console.error(err);process.exitCode=1;});
