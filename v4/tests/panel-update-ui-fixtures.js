'use strict';
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const app = fs.readFileSync(require.resolve('../panel/web/app.js'), 'utf8');
const html = fs.readFileSync(require.resolve('../panel/web/index.html'), 'utf8');
assert.match(html, /id="panelInstall"[^>]*>Обновить панель управления</);
assert.match(html, /id="btnConfirmCliUpdate"[^>]*>Обновить AdGuard VPN</);
assert.match(app, /Обновить AdGuard VPN на роутере до версии .*Версия панели управления не изменится/);
const nodes = {};
const q = id => {
  assert.ok(html.includes('id="' + id + '"'));
  return nodes[id] ??= {
    dataset:{}, classList:{toggle(_, active){ this.active = active; }},
    addEventListener(_, cb){ this.click = cb; }
  };
};
const calls = [], notices = [], storage = new Map();
let visibleHistory = false, toastBusy = false;
const dialog = q('panelNotice');
dialog.showModal = () => { dialog.open = true; notices.push(q('panelNoticeVersion').textContent); };
dialog.close = () => { dialog.open = false; };
const document = {hidden:true, querySelector:()=>null, addEventListener(name, fn){ this[name] = fn; }};
let response = {current:'4.1.0', previous:'4.0.1', release:{version:'4.10.0', notes:'<img onerror=alert()>'}};
const context = {
  q, document,
  localStorage:{getItem:k=>storage.get(k),setItem:(k,v)=>storage.set(k,v)},
  el:{btnVersionHistory:q('btnVersionHistory'),
    versionHistoryModal:{classList:{contains:()=>!visibleHistory}},
    toast:{classList:{contains:()=>!toastBusy}}}, API_URL:'/cgi-bin/vpn.cgi',
  PANEL_VERSION:'4.1.0', confirm:text=>{ context.question=text; return true; }, AbortSignal,
  setTimeout(cb){ context.poll = cb; }, clearTimeout(){},
  fetch: async (url, opts) => { calls.push({url, opts}); return {json:async()=>response}; }
};
vm.runInNewContext(app.slice(app.indexOf('function setupPanelUpdates()'),app.lastIndexOf("document.addEventListener('DOMContentLoaded'")) + '\nsetupPanelUpdates()',context);
const idle = () => new Promise(resolve=>setImmediate(resolve));
(async()=>{
  await idle();
  assert.equal(notices.length,0);
  document.hidden=false;
  document.visibilitychange();
  assert.equal(notices.length,1);
  assert.equal(notices[0],'4.10.0');
  assert.equal(storage.size,0);
  document.visibilitychange();
  assert.equal(dialog.open,true);
  q('dismissNotice').click();
  assert.equal(dialog.open,false);
  assert.equal(storage.get('adguard-panel.last-announced-version'),'4.10.0');
  assert.equal(calls.length,1);
  await context.poll();
  vm.runInNewContext('setupPanelUpdates()',context);
  await idle();
  assert.equal(notices.length,1);
  assert.equal(q('panelUpdateNotes').textContent,response.release.notes);
  assert.equal(q('panelInstall').hidden,false);
  assert.equal(q('panelRollback').hidden,false);
  response={accepted:true};
  q('panelInstall').click();
  assert.match(context.question,/Обновить панель управления до версии 4.10.0.*Версия AdGuard VPN на роутере не изменится/);
  await idle();
  const {url,opts}=calls.at(-1);
  assert.equal(url,'/cgi-bin/vpn.cgi?panel-install');
  assert.equal(opts.method,'POST');
  assert.equal(opts.headers['X-Panel-Version'],'4.10.0');
  assert.equal(q('panelRollback').disabled,true);
  response={current:'4.1.0',release:{version:'4.0.9'},status:'signature'};
  await context.poll();
  assert.equal(q('panelInstall').hidden,true);
  assert.match(q('panelUpdateMessage').textContent,/Подпись/);
  response={current:'4.1.0',release:{version:'4.1.0'},checked:new Date(2026,11,26,19,32,37).getTime()/1000};
  await context.poll();
  assert.equal(q('panelUpdateTitle').textContent,'Обновление панели управления');
  assert.equal(q('panelUpdateMessage').textContent,'Новых версий панели управления нет. Проверено 26.12.2026, 19:32:37');
  response={current:'4.1.0',status:'limited',api_reset:'1800000000',cooldown:Math.floor(Date.now()/1000)+60};
  await context.poll();
  assert.match(q('panelUpdateMessage').textContent,/GitHub временно ограничил.*Следующая проверка/);
  assert.equal(q('panelCheck').disabled,true);
  response={current:'4.1.0',status:'checked',api_reset:'1800000000',release:{version:'4.2.1'}};
  await context.poll();
  assert.equal(q('panelCheck').disabled,false);
  assert.equal(q('panelInstall').hidden,false);
  assert.match(q('panelUpdateMessage').textContent,/на GitHub/);
  assert.equal(notices.length,2);
  q('dismissNotice').click();
  visibleHistory=true;
  response.release.version='4.2.2';
  await context.poll();
  visibleHistory=false;
  await context.poll();
  assert.equal(notices.length,2);
  response.release.version='4.2.3';
  toastBusy=true;
  await context.poll();
  assert.equal(notices.length,2);
  toastBusy=false;
  context.localStorage.getItem=context.localStorage.setItem=()=>{throw Error('disabled')};
  await context.poll();
  await context.poll();
  assert.equal(notices.length,3);
  console.log('Panel update UI fixtures passed');
})().catch(err=>{ console.error(err); process.exitCode=1; });
