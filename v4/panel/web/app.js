const API_URL = '/cgi-bin/vpn.cgi';
const PANEL_VERSION = '4.3.2';
const q = (id) => document.getElementById(id);

const countryTranslations = { Ukraine:'Украина', Lithuania:'Литва', Moldova:'Молдова', Estonia:'Эстония', Poland:'Польша', Sweden:'Швеция', Romania:'Румыния', Czechia:'Чехия', Denmark:'Дания', Austria:'Австрия', Latvia:'Латвия', Russia:'Россия', Slovakia:'Словакия', Bulgaria:'Болгария', Croatia:'Хорватия', Germany:'Германия', Belgium:'Бельгия', Italy:'Италия', Switzerland:'Швейцария', 'United Kingdom':'Великобритания', France:'Франция', Netherlands:'Нидерланды', Finland:'Финляндия', Kazakhstan:'Казахстан', Spain:'Испания', Norway:'Норвегия', Luxembourg:'Люксембург', Ireland:'Ирландия', Serbia:'Сербия', Egypt:'Египет', Hungary:'Венгрия', Greece:'Греция', Turkey:'Турция', Portugal:'Португалия', Iceland:'Исландия', Cyprus:'Кипр', Israel:'Израиль', 'United States':'США', Canada:'Канада', Nepal:'Непал', Nigeria:'Нигерия', UAE:'ОАЭ', Mexico:'Мексика', China:'Китай', 'South Korea':'Южная Корея', Colombia:'Колумбия', Thailand:'Таиланд', Taiwan:'Тайвань', Singapore:'Сингапур', Vietnam:'Вьетнам', Cambodia:'Камбоджа', 'South Africa':'ЮАР', Philippines:'Филиппины', India:'Индия', Chile:'Чили', Brazil:'Бразилия', Indonesia:'Индонезия', Argentina:'Аргентина', Japan:'Япония', 'Hong Kong':'Гонконг', 'New Zealand':'Новая Зеландия', Peru:'Перу', Australia:'Австралия' };
const cityTranslations = { Vilnius:'Вильнюс', Kyiv:'Киев', Tallinn:'Таллин', Warsaw:'Варшава', 'Chișinău':'Кишинёв', Stockholm:'Стокгольм', Copenhagen:'Копенгаген', Bucharest:'Бухарест', Prague:'Прага', Vienna:'Вена', Riga:'Рига', 'Moscow (Virtual)':'Москва (Виртуально)', Bratislava:'Братислава', Sofia:'София', Zagreb:'Загреб', Berlin:'Берлин', Frankfurt:'Франкфурт', Brussels:'Брюссель', Rome:'Рим', Milan:'Милан', Palermo:'Палермо', Zurich:'Цюрих', London:'Лондон', Manchester:'Манчестер', Paris:'Париж', Marseille:'Марсель', Amsterdam:'Амстердам', Helsinki:'Хельсинки', Almaty:'Алматы', Astana:'Астана', Madrid:'Мадрид', Barcelona:'Барселона', Oslo:'Осло', 'Luxembourg':'Люксембург', Dublin:'Дублин', Belgrade:'Белград', Cairo:'Каир', Budapest:'Будапешт', Athens:'Афины', Istanbul:'Стамбул', Lisbon:'Лиссабон', Reykjavik:'Рейкьявик', Nicosia:'Никосия', 'Tel Aviv':'Тель-Авив', 'New York':'Нью-Йорк', Toronto:'Торонто', Kathmandu:'Катманду', Atlanta:'Атланта', Chicago:'Чикаго', Miami:'Майами', Dallas:'Даллас', Lagos:'Лагос', Dubai:'Дубай', Denver:'Денвер', 'Mexico City':'Мехико', Seattle:'Сиэтл', Phoenix:'Финикс', Montreal:'Монреаль', 'Los Angeles':'Лос-Анджелес', 'Shanghai (Virtual)':'Шанхай (Виртуально)', Seoul:'Сеул', Bogota:'Богота', Bangkok:'Бангкок', 'Las Vegas':'Лас-Вегас', Boston:'Бостон', Taipei:'Тайбэй', 'Singapore':'Сингапур', Hanoi:'Ханой', 'Phnom Penh':'Пномпень', Johannesburg:'Йоханнесбург', Manila:'Манила', Vancouver:'Ванкувер', 'Mumbai (Virtual)':'Мумбаи (Виртуально)', Santiago:'Сантьяго', 'São Paulo':'Сан-Паулу', Jakarta:'Джакарта', 'Silicon Valley':'Кремниевая долина', 'Buenos Aires':'Буэнос-Айрес', Tokyo:'Токио', 'Hong Kong':'Гонконг', Auckland:'Окленд', Lima:'Лима', Sydney:'Сидней' };
const countriesLc = Object.fromEntries(Object.entries(countryTranslations).map(([key, value]) => [key.toLowerCase(), value]));
const citiesLc = Object.fromEntries(Object.entries(cityTranslations).map(([key, value]) => [key.toLowerCase(), value]));
const regionNames = typeof Intl.DisplayNames === 'function' ? new Intl.DisplayNames(['ru'], { type: 'region' }) : null;

const state = { locations: [], favorites: new Set(), filter: '', currentStatus: null, currentMode: null, renderedLocationsHtml:null, statusEpoch:0, modeEpoch:0, locationsEpoch:0, journalEntries: [], previewEvents: [], previewLoaded: false, previewError: false, previewRequestId: 0, activityOffset: 0, activityHasMore: false, healthExpanded: false, appearance: null, appearanceReady: false, busy: false, toastTimer: null, authRequired: false, loginTimer: null, loginClockTimer: null, loginData: null, exclusionsTimer: null, exclusionsJobId: null, exclusionsPollFailures: 0, exclusions: null, updateNotice: null, updateStatus: null, updateTimer: null };
const el = Object.fromEntries(['statusPanel','statusOrb','statusBadge','locationBadge','locationRow','locationLabel','modeText','locationsBody','recentPreview','recentActions','activityDay','btnDownloadActivity','btnClearActivity','btnLoadMoreActivity','toast','btnLogin','loginModal','btnCloseLogin','loginHint','loginLink','loginExpires','loginProgress','btnDiagnostics','diagnosticsModal','btnCloseDiagnostics','btnVersionHistory','versionHistoryModal','btnCloseVersionHistory','versionHistory','btnExclusions','exclusionsModal','btnCloseExclusions','btnExclusionsSync','exclusionsSchedule','btnSaveExclusionsSchedule','exclusionsSchedulerStatus','exclusionsSchedulerDecision','exclusionsSchedulerDetails','exclusionsTaskStatus','exclusionsTaskTitle','exclusionsTaskStats','exclusionsTaskMessage','exclusionsProgress','exclusionsProgressBar','generalExclusionsUrl','selectiveExclusionsUrl','btnSaveGeneralUrl','btnSaveSelectiveUrl','generalExclusionsState','selectiveExclusionsState','generalExclusionsSummary','selectiveExclusionsSummary','btnClearExclusions','btnRefreshStatus','btnRefreshLocations','btnRefreshHealth','healthStatus','btnConnectLast','btnFastest','btnDisconnect','btnModeGeneral','btnModeSelective','btnThemeEvening','btnThemeNight','btnThemeDay','btnClearFilter','filterInput','rangeOpacity','rangeBgSize','rangeBgX','rangeBgY','valueOpacity','valueBgSize','valueBgX','valueBgY','inputFilePoster','inputFileFavicon','posterFileName','faviconFileName','btnUploadPoster','btnUploadFavicon'].map((id) => [id, q(id)]));

el.btnLoginSpeed = q('btnLoginSpeed');
el.cliUpdateNotice = q('cliUpdateNotice'); el.cliUpdateMessage = q('cliUpdateMessage'); el.btnCliUpdate = q('btnCliUpdate'); el.cliUpdateModal = q('cliUpdateModal'); el.btnCloseCliUpdate = q('btnCloseCliUpdate'); el.cliUpdateConfirmText = q('cliUpdateConfirmText'); el.btnConfirmCliUpdate = q('btnConfirmCliUpdate');

const APPEARANCE_MAX_OPACITY = 0.9;
const clampAppearanceOpacity = (value) => Math.min(APPEARANCE_MAX_OPACITY, Math.max(0, Number(value) || 0));
const transparencyFromPanelOpacity = (value) => (APPEARANCE_MAX_OPACITY - clampAppearanceOpacity(value)).toFixed(2);
const panelOpacityFromTransparency = (value) => (APPEARANCE_MAX_OPACITY - clampAppearanceOpacity(value)).toFixed(2);

function createAppearanceSaveController({ save, onError, delay = 300, setTimer = setTimeout, clearTimer = clearTimeout }) {
  let timer = null, running = false, pendingTheme = false, pendingDevices = new Set();
  const hasPending = () => pendingTheme || pendingDevices.size > 0;
  const snapshot = () => ({ theme:pendingTheme, devices:[...pendingDevices] });
  const merge = (batch) => { pendingTheme ||= batch.theme; batch.devices.forEach((device) => pendingDevices.add(device)); };
  const take = () => { const batch = snapshot(); pendingTheme = false; pendingDevices = new Set(); return batch; };
  async function flush() {
    if (timer) { clearTimer(timer); timer = null; }
    if (running || !hasPending()) return;
    const batch = take(); running = true;
    try {
      await save(batch);
    } catch (error) {
      merge(batch);
      onError(error);
      return;
    } finally {
      running = false;
    }
    if (hasPending()) await flush();
  }
  function queue(change, immediate = false) {
    if (change.theme) pendingTheme = true;
    if (change.device) pendingDevices.add(change.device);
    if (timer) clearTimer(timer);
    timer = immediate ? null : setTimer(() => { timer = null; flush(); }, delay);
    if (immediate) flush();
  }
  return { queue, flush, pending: snapshot };
}

const escapeHtml = (value) => String(value ?? '').replace(/[&<>"']/g, (char) => ({ '&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;' }[char]));
const translateCountry = (value, iso) => countriesLc[String(value || '').trim().toLowerCase()] || regionNames?.of(iso || '') || value || '—';
const translateCity = (value) => { const normalized = String(value || '').trim().replace(/\s+/g, ' '); return citiesLc[normalized.toLowerCase()] || normalized || '—'; };
const locationLabel = (value) => translateCity(value);
const modeLabel = (value) => value === 'general' ? 'General' : value === 'selective' ? 'Selective' : '—';
const setButtonLabel = (button, text) => { const label = button?.querySelector('.btn-label'); if (label) label.textContent = text; else if (button) button.textContent = text; };
function updateAppearanceOutputs() {
  if (!el.rangeOpacity?.value) return;
  el.valueOpacity.textContent = Number(el.rangeOpacity.value).toFixed(2);
  el.valueBgSize.textContent = `${el.rangeBgSize.value}%`;
  el.valueBgX.textContent = `${el.rangeBgX.value}%`;
  el.valueBgY.textContent = `${el.rangeBgY.value}%`;
}
function updateFileName(input, output) { output.textContent = input.files?.[0]?.name || 'Файл не выбран'; }

function setAuthRequired(value) {
  state.authRequired = value === true;
  el.btnLogin.disabled = state.busy || state.updateStatus?.result === 'running' || !state.authRequired;
  el.btnLogin.title = state.authRequired ? 'Требуется вход в AdGuard VPN.' : 'Кнопка станет доступна, когда потребуется вход в AdGuard VPN.';
}
// Saved update and exclusions messages can come from older router versions.
function vpnMessage(message) {
  return String(message || '').replace(/\b(?:AdGuard VPN )?CLI\b/g, 'AdGuard VPN')
    .replace('AdGuard VPN обновлён; версия, списки и VPN проверены', 'AdGuard VPN обновлён. Версия, списки исключений и подключение проверены.')
    .replace('Откат AdGuard VPN не подтверждён, резерв сохранён', 'Не удалось подтвердить возврат к прежней версии AdGuard VPN. Резервная копия сохранена')
    .replace('Путь AdGuard VPN неизвестен', 'Не удалось найти AdGuard VPN на роутере');
}
function vpnUpdateMessage(status) {
  const message = vpnMessage(status?.message);
  if (status?.result === 'error') return ('Не удалось завершить обновление AdGuard VPN. ' + message).trim();
  if (status?.result === 'success') return message || 'AdGuard VPN обновлён';
  return message.includes('AdGuard VPN') ? message : ('Обновляем AdGuard VPN. ' + message).trim();
}
function renderUpdateNotice() {
  const available = /^\d+(?:\.\d+)+(?:[-+][A-Za-z0-9.-]+)?$/.test(state.updateNotice?.version || '');
  const running = state.updateStatus?.result === 'running';
  const failed = state.updateStatus?.result === 'error';
  el.cliUpdateNotice.classList.toggle('hidden', !available && !running);
  const status = state.updateStatus;
  el.cliUpdateMessage.textContent = running || failed
    ? vpnUpdateMessage(status)
    : `Доступно обновление AdGuard VPN на роутере до версии ${state.updateNotice?.version || ''}`;
  if (failed && status.backup) el.cliUpdateMessage.textContent += ` Резервная копия: ${status.backup}.`;
  if (failed && status.log_file) el.cliUpdateMessage.textContent += ` Журнал: ${status.log_file}`;
  if (failed && state.updateStatus.message?.startsWith('Недостаточно места:')) {
    el.cliUpdateMessage.textContent += ' Освободить место можно в разделе «Диагностика».';
  }
  el.btnCliUpdate.disabled = state.busy || !available || running;
}
function setUpdateNotice(notice) { state.updateNotice = notice?.version ? notice : null; renderUpdateNotice(); }
function renderUpdateStatus(status) {
  const previous = state.updateStatus?.result;
  state.updateStatus = status || null;
  renderUpdateNotice();
  updateSmartButtons(); renderLocationSelection(); setAuthRequired(state.authRequired);
  if (previous === 'running' && status?.result === 'success') showToast(vpnUpdateMessage(status), 'success', 4200);
  if (previous === 'running' && status?.result === 'error') showToast(vpnUpdateMessage(status), 'error-toast', 6000);
  if (previous === 'running' && (status?.result === 'success' || status?.result === 'error')) refreshVisibleActivity();
}
let pollFailures = 0, pollingUpdate = false;
async function pollCliUpdate() {
  if (pollingUpdate) return;
  pollingUpdate = true;
  window.clearTimeout(state.updateTimer);
  try { renderUpdateStatus(await api('cli.update.status')); pollFailures = 0; }
  catch (error) { if (!pollFailures++) showToast('Не удалось проверить ход обновления AdGuard VPN. ' + error.message, 'error-toast', 4200); }
  finally { pollingUpdate = false; }
  if (state.updateStatus?.result === 'running' || (pollFailures && pollFailures <= 3))
    state.updateTimer = window.setTimeout(pollCliUpdate, Math.min(30000, 2500 * 2 ** Math.min(pollFailures,4)));
}
function showToast(message, type = 'info', duration = 2200) {
  window.clearTimeout(state.toastTimer); el.toast.textContent = message; el.toast.className = `toast ${type}`; requestAnimationFrame(() => el.toast.classList.add('show'));
  if (duration) state.toastTimer = window.setTimeout(() => { el.toast.className = 'toast hidden'; }, duration);
}
function cleanCliText(value) { return String(value || '').replace(/\x1b\[[0-9;]*[A-Za-z]/g, ''); }
function cliMode(stdout) { const value = cleanCliText(stdout).match(/\b(GENERAL|SELECTIVE)\b/i)?.[1]; return value ? modeLabel(value.toLowerCase()) : null; }
function cliLocation(stdout) { return locationLabel(cleanCliText(stdout).match(/(?:Connected to|Reconnecting to)\s+([^\n]+?)\s+in /i)?.[1]?.trim()); }
function cliSummary(item) {
  const command = String(item.command || ''), stdout = String(item.stdout || ''), failed = Number(item.exit_code) !== 0;
  const kind = command.includes('list-locations') ? 'locations' : command.includes('site-exclusions mode') ? 'mode' : command.includes(' disconnect') ? 'disconnect' : command.includes(' connect') ? 'connect' : command.endsWith(' status') ? 'status' : command.endsWith(' login') ? 'login' : 'other';
  if (failed) {
    if (/not logged in|please log in/i.test(stdout)) return { label:'Требуется вход в AdGuard VPN', result:'error' };
    const generic = 'Возможна проблема с сетью или сервисом AdGuard VPN.';
    const label = kind === 'connect' ? `Не удалось подключить VPN. ${generic}` : kind === 'locations' ? `Не удалось обновить список локаций. ${generic}` : kind === 'status' ? `Не удалось получить статус VPN. ${generic}` : kind === 'mode' ? `Не удалось получить режим исключений. ${generic}` : kind === 'login' ? 'Не удалось выполнить вход в AdGuard VPN.' : `Команда VPN завершилась с ошибкой. ${generic}`;
    return { label, result:'error' };
  }
  if (kind === 'connect') return { label:`Подключение выполнено${cliLocation(stdout) !== '—' ? `: ${cliLocation(stdout)}` : ''}`, result:'success' };
  if (kind === 'disconnect') return { label:'VPN отключён', result:'success' };
  if (kind === 'login') return { label:'Вход в AdGuard VPN выполнен', result:'success' };
  if (kind === 'status') return { label:stdout.includes('VPN is disconnected') ? 'VPN отключён' : stdout.includes('Reconnecting to') ? 'VPN переподключается' : cliLocation(stdout) !== '—' ? `VPN подключён: ${cliLocation(stdout)}` : 'Статус VPN получен', result:'success' };
  if (kind === 'locations') { const count = stdout.split(/\r?\n/).filter((line) => /^[A-Z]{2}\s{2,}/.test(line.replace(/\x1b\[[0-9;]*[A-Za-z]/g, ''))).length; return { label:count ? `Получено локаций: ${count}` : 'Список локаций получен', result:'success' }; }
  if (kind === 'mode') { const mode = cliMode(stdout); return { label:stdout.includes('already set') ? (mode ? `Режим уже выбран: ${mode}` : 'Режим уже выбран') : command.trim().split(/\s+/).length > 3 ? `Режим переключён: ${mode || '—'}` : `Текущий режим: ${mode || '—'}`, result:'success' }; }
  return { label:'Команда VPN выполнена', result:'success' };
}
function rawCliOutput(item) { return ['command:', item.command || '', `exit=${item.exit_code}; duration_ms=${item.duration_ms}; truncated=${item.truncated}`, 'stdout:', item.stdout || '', 'stderr:', item.stderr || ''].join('\n'); }
function versionHistoryMarkup(history) {
  const releases = Array.isArray(history?.releases) ? history.releases : [];
  const prehistory = Array.isArray(history?.prehistory) ? history.prehistory : [];
  const current = releases.find(entry => entry.version === PANEL_VERSION);
  const displayDate = date => String(date).split('-').reverse().join('.');
  const releaseItems = releases.filter(entry => entry.version !== PANEL_VERSION).map((entry) => `<li class="version-history-item"><h3>v${escapeHtml(entry.version)}<time datetime="${escapeHtml(entry.date)}">${escapeHtml(displayDate(entry.date))}</time></h3><p>${escapeHtml(entry.summary)}</p></li>`).join('');
  const prehistoryItems = prehistory.map((entry) => `<li class="version-history-item"><h3>${escapeHtml(entry.title)}<time datetime="${escapeHtml(entry.date)}">${escapeHtml(displayDate(entry.date))}</time></h3><p>${escapeHtml(entry.summary)}</p></li>`).join('');
  return `<section class="version-current"><strong>Версия панели управления: v${escapeHtml(history?.current_version || PANEL_VERSION)}</strong><span>${escapeHtml(current?.summary || 'История обновлений панели управления.')}</span></section><p class="version-history-label">История изменений</p><ul class="version-history-list">${releaseItems}</ul><p class="version-history-label">Начало проекта</p><ul class="version-history-list">${prehistoryItems}</ul>`;
}
function renderVersionHistoryFallback() {
  el.versionHistory.innerHTML = `<section class="version-current"><strong>Версия панели управления: v${PANEL_VERSION}</strong><span>Панель управления продолжает работать.</span></section><p class="version-history-error">Не удалось загрузить историю версий панели управления.</p>`;
}
async function openVersionHistory() {
  el.versionHistoryModal.classList.remove('hidden');
  el.btnCloseVersionHistory.focus();
  el.versionHistory.innerHTML = '<p class="version-history-loading">Загружаем историю версий…</p>';
  try {
    const response = await fetch(`/vpn-panel/version-history.json?v=${PANEL_VERSION}`, { cache:'no-store' });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const history = await response.json();
    if (history?.current_version !== PANEL_VERSION || !Array.isArray(history.releases) || !Array.isArray(history.prehistory)) throw new Error('Invalid version history');
    el.versionHistory.innerHTML = versionHistoryMarkup(history);
  } catch (_) {
    renderVersionHistoryFallback();
  }
}
function activityEntryKey(item) {
  return [item.timestamp_ms, item.kind, item.job_id || '', item.action || item.event || item.stage || '', item.mode || '', item.label || item.message || ''].join('|');
}
function uniqueActivityEntries(entries) {
  const seen = new Set();
  return entries.filter((item) => {
    const key = activityEntryKey(item);
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}
function renderRecentPreview() {
  if (!state.previewLoaded) { el.recentPreview.innerHTML = '<li class="recent-empty">Загружаем действия…</li>'; return; }
  if (state.previewError) { el.recentPreview.innerHTML = '<li class="recent-empty">Не удалось загрузить действия</li>'; return; }
  const preview = uniqueActivityEntries(state.previewEvents).slice().sort((left, right) => Number(right.timestamp_ms) - Number(left.timestamp_ms)).slice(0, 3);
  el.recentPreview.innerHTML = preview.length ? preview.map((item) => { const suffix = item.location ? `: ${locationLabel(item.location)}` : ''; return `<li class="recent-${escapeHtml(item.result || 'success')}"><span class="recent-time">${escapeHtml(new Date(item.timestamp_ms).toLocaleTimeString('ru-RU', { hour:'2-digit', minute:'2-digit' }))}</span><span class="recent-text"><strong>${escapeHtml(vpnMessage(item.label))}${escapeHtml(suffix)}</strong></span></li>`; }).join('') : '<li class="recent-empty">Действий пока нет</li>';
}
function renderRecentActions() {
  const renderCli = (item) => {
    const time = new Date(item.timestamp_ms).toLocaleTimeString('ru-RU', { hour:'2-digit', minute:'2-digit' });
    const summary = cliSummary(item), duration = Number(item.duration_ms) > 0 ? ` · ${Math.ceil(Number(item.duration_ms) / 1000)} сек` : '';
    return `<li class="recent-${escapeHtml(summary.result)}"><span class="recent-time">${escapeHtml(time)}</span><span class="recent-text"><strong>${escapeHtml(summary.label)}</strong>${escapeHtml(duration)}<details class="cli-output"><summary>Вывод CLI</summary><pre>${escapeHtml(rawCliOutput(item))}</pre></details></span></li>`;
  };
  const renderSync = (item) => {
    const detail = Object.fromEntries(Object.entries({ stage:item.stage, job_id:item.job_id, type:item.type, trigger:item.trigger, mode:item.mode, result:item.result, exit_code:item.exit_code, duration_ms:item.duration_ms, bytes:item.bytes, source_lines:item.source_lines, cli_lines:item.cli_lines, add:item.add, remove:item.remove, added:item.added, removed:item.removed, failed:item.failed, mode_errors:item.mode_errors, warnings:item.warnings, command_errors:item.command_errors, batch_size:item.batch_size, stdout:item.stdout, stderr:item.stderr }).filter(([, value]) => value != null && value !== ''));
    const details = Object.keys(detail).length ? `<details class="cli-output"><summary>Детали</summary><pre>${escapeHtml(JSON.stringify(detail, null, 2))}</pre></details>` : '';
    return `<li class="recent-${escapeHtml(item.result === 'partial' || (item.exit_code != null && Number(item.exit_code) !== 0) ? 'error' : 'success')}"><span class="recent-time">${escapeHtml(new Date(item.timestamp_ms).toLocaleTimeString('ru-RU', { hour:'2-digit', minute:'2-digit' }))}</span><span class="recent-text"><strong>${escapeHtml(vpnMessage(item.message) || 'Синхронизация исключений')}</strong>${item.mode ? ` · ${escapeHtml(modeLabel(item.mode))}` : ''}${item.duration_ms ? ` · ${Math.ceil(Number(item.duration_ms) / 1000)} сек` : ''}${details}</span></li>`;
  };
  const renderSyncSummary = (item) => `<li class="recent-${escapeHtml(item.result === 'success' ? 'success' : 'error')}"><span class="recent-time">${escapeHtml(new Date(item.timestamp_ms).toLocaleTimeString('ru-RU', { hour:'2-digit', minute:'2-digit' }))}</span><span class="recent-text"><strong>${escapeHtml(vpnMessage(item.label))}</strong>${item.trigger ? ` · ${escapeHtml(item.trigger === 'scheduled' ? 'По расписанию' : item.trigger === 'manual' ? 'Вручную' : item.trigger)}` : ''}</span></li>`;
  const renderCliUpdate = (item) => `<li class="recent-${escapeHtml(item.result === 'error' ? 'error' : 'success')}"><span class="recent-time">${escapeHtml(new Date(item.timestamp_ms).toLocaleTimeString('ru-RU', { hour:'2-digit', minute:'2-digit' }))}</span><span class="recent-text"><strong>${escapeHtml(vpnMessage(item.label))}</strong>${item.log_file ? `<small> · Файловый журнал: ${escapeHtml(item.log_file)}</small>` : ''}</span></li>`;
  const renderScheduler = (item) => {
    const detail = Object.fromEntries(Object.entries({ schedule:item.schedule, previous_schedule:item.previous_schedule, last_scheduled_date:item.last_scheduled_date, decision:item.decision, next_attempt_at:item.next_attempt_at, trigger:item.trigger, daily_guard_reset:item.daily_guard_reset }).filter(([, value]) => value != null && value !== ''));
    const details = Object.keys(detail).length ? `<details class="cli-output"><summary>Детали планировщика</summary><pre>${escapeHtml(JSON.stringify(detail, null, 2))}</pre></details>` : '';
    return `<li class="recent-${escapeHtml(item.result === 'error' ? 'error' : 'success')}"><span class="recent-time">${escapeHtml(new Date(item.timestamp_ms).toLocaleTimeString('ru-RU', { hour:'2-digit', minute:'2-digit' }))}</span><span class="recent-text"><strong>${escapeHtml(item.label || 'Решение планировщика')}</strong>${details}</span></li>`;
  };
  const activityEntries = uniqueActivityEntries(state.journalEntries).slice().sort((left, right) => Number(right.timestamp_ms) - Number(left.timestamp_ms));
  const diagnosticEntries = activityEntries.map((item) => {
    if (item.kind === 'cli') return renderCli(item);
    if (item.kind === 'exclusions-sync') return renderSync(item);
    if (item.kind === 'event' && item.event === 'exclusions.sync') return renderSyncSummary(item);
    if (item.kind === 'event' && item.event === 'cli.update') return renderCliUpdate(item);
    if (item.kind === 'event' && (item.event === 'exclusions.scheduler' || item.event === 'exclusions.schedule.save')) return renderScheduler(item);
    if (item.kind === 'event' && item.event?.startsWith('vpn.recovery.')) return `<li class="recent-${escapeHtml(item.result === 'error' ? 'error' : 'success')}"><span class="recent-time">${escapeHtml(new Date(item.timestamp_ms).toLocaleTimeString('ru-RU', { hour:'2-digit', minute:'2-digit' }))}</span><span class="recent-text"><strong>${escapeHtml(vpnMessage(item.label) || 'Восстановление VPN')}</strong></span></li>`;
    return '';
  }).filter(Boolean);
  el.recentActions.innerHTML = diagnosticEntries.length ? diagnosticEntries.join('') : '<li class="recent-empty">В журнале AdGuard VPN пока нет записей</li>';
}
const exclusionsPhaseLabels = { queued:'В очереди', starting:'Запуск', downloading:'Загрузка', parsing_source:'Проверка источника', reading_cli:'Чтение списка AdGuard VPN', diffing:'Расчёт изменений', adding:'Добавление', removing:'Удаление', retrying_add:'Повтор добавлений', retrying_remove:'Повтор удалений', verifying:'Проверка результата', clearing:'Очистка', mode_complete:'Режим завершён', mode_failed:'Ошибка режима' };
const formatDateTime = (value) => value ? new Date(value).toLocaleString('ru-RU') : '';
const exclusionsTriggerLabel = (trigger) => trigger === 'scheduled' ? 'По расписанию' : trigger === 'manual' ? 'Вручную' : trigger === 'legacy' ? 'Предыдущая версия' : '';
const schedulerDecisionLabels = { awaiting_check:'Ожидание первой проверки cron', waiting_time:'Ожидание установленного времени', already_completed:'Плановый запуск сегодня уже выполнен', deferred_busy:'Worker занят — запуск отложен', start_accepted:'Плановый запуск принят', error:'Ошибка scheduler' };
function formatSchedulerAttempt(value) {
  if (!value) return '—';
  if (value === 'next-minute') return 'на следующей минуте';
  if (String(value).startsWith('tomorrowT')) return `завтра в ${String(value).slice(9, 14)}`;
  const match = String(value).match(/^(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2})/);
  return match ? `${match[1]} ${match[2]}` : String(value);
}
function renderScheduler(scheduler) {
  const decision = scheduler?.decision || 'awaiting_check';
  el.exclusionsSchedulerStatus.classList.toggle('error', decision === 'error');
  el.exclusionsSchedulerDecision.textContent = schedulerDecisionLabels[decision] || scheduler?.message || decision;
  const checked = scheduler?.checked_at ? formatDateTime(scheduler.checked_at) : '—';
  el.exclusionsSchedulerDetails.textContent = `Последняя проверка: ${checked} · Расписание: ${scheduler?.schedule || '—'} · Последний запуск: ${scheduler?.last_scheduled_date || '—'} · Следующая попытка: ${formatSchedulerAttempt(scheduler?.next_attempt_at)}`;
}
function setExclusionsControls(active) {
  const blocked = !!active || state.busy || state.updateStatus?.result === 'running';
  [el.btnExclusionsSync, el.btnClearExclusions, el.btnSaveGeneralUrl, el.btnSaveSelectiveUrl, el.btnSaveExclusionsSchedule].forEach((control) => { control.disabled = blocked; });
  [el.generalExclusionsUrl, el.selectiveExclusionsUrl, el.exclusionsSchedule].forEach((control) => { control.disabled = blocked; });
  setButtonLabel(el.btnExclusionsSync, active ? (active.state === 'queued' ? 'Запускаем…' : active.type === 'clear' ? 'Очистка…' : 'Обновление…') : 'Обновить списки');
}
function renderExclusionsTask(status) {
  const active = status?.active_job; const last = status?.last_job;
  setExclusionsControls(active);
  if (!active && !last) { el.exclusionsTaskStatus.className = 'exclusions-status hidden'; return; }
  el.exclusionsTaskStatus.className = 'exclusions-status';
  if (active) {
    const phase = exclusionsPhaseLabels[active.phase] || 'Выполнение'; const mode = active.mode ? modeLabel(active.mode) : '';
    el.exclusionsTaskStatus.classList.add('active');
    el.exclusionsTaskTitle.textContent = active.state === 'queued' ? 'Задача поставлена в очередь' : `${active.type === 'clear' ? 'Очистка' : 'Синхронизация'} выполняется`;
    el.exclusionsTaskMessage.textContent = [exclusionsTriggerLabel(active.trigger), mode, phase].filter(Boolean).join(' · ') || vpnMessage(active.message) || '';
    el.exclusionsTaskStats.textContent = `+${active.added || 0} · −${active.removed || 0} · не применено ${active.failed || 0}${active.mode_errors ? ` · ошибок режимов ${active.mode_errors}` : ''}${active.warnings ? ` · предупреждений ${active.warnings}` : ''}`;
    const total = Number(active.total) || 0; const processed = Math.min(Number(active.processed) || 0, total || 0);
    el.exclusionsProgress.className = `exclusions-progress${total ? '' : ' indeterminate'}`;
    el.exclusionsProgressBar.style.width = total ? `${Math.round((processed / total) * 100)}%` : '35%';
    el.exclusionsProgress.setAttribute('aria-label', total ? `${processed} из ${total}` : 'Выполняется');
    if (total) el.exclusionsTaskMessage.textContent += ` · ${processed} из ${total}`;
    return;
  }
  const success = last.result === 'success';
  el.exclusionsTaskStatus.classList.add(success ? 'success' : 'error');
  el.exclusionsTaskTitle.textContent = last.type === 'clear' ? (success ? 'Списки исключений AdGuard VPN очищены' : 'Очистка завершена не полностью') : (success ? 'Списки проверены и актуальны' : last.result === 'interrupted' ? 'Задача была прервана' : 'Синхронизация завершена с несовпадениями');
  el.exclusionsTaskStats.textContent = `+${last.added || 0} · −${last.removed || 0} · не применено ${last.failed || 0}${last.mode_errors ? ` · ошибок режимов ${last.mode_errors}` : ''}${last.warnings ? ` · предупреждений ${last.warnings}` : ''}`;
  el.exclusionsTaskMessage.textContent = [exclusionsTriggerLabel(last.trigger), vpnMessage(last.message), formatDateTime(last.finished_at)].filter(Boolean).join(' · ');
  el.exclusionsProgress.className = 'exclusions-progress hidden';
  el.exclusionsProgressBar.style.width = '0';
}
function renderExclusionsMode(data, mode) {
  const modeData = data?.status?.modes?.[mode] || {}; const item = modeData.last_attempt; const hasUrl = !!data?.[mode]?.url;
  const stateEl = mode === 'general' ? el.generalExclusionsState : el.selectiveExclusionsState;
  const summaryEl = mode === 'general' ? el.generalExclusionsSummary : el.selectiveExclusionsSummary;
  stateEl.className = 'exclusion-state';
  if (!item) {
    stateEl.classList.toggle('hidden', hasUrl);
    stateEl.textContent = hasUrl ? '' : 'Не настроен';
    summaryEl.textContent = hasUrl ? '' : 'URL не задан — режим пропускается.';
    return;
  }
  stateEl.classList.remove('hidden');
  const view = {
    synchronized:['Актуален','ready'],
    mismatch:['Есть несовпадения','error'],
    unverified:['Не удалось проверить','error'],
    cleared:['Список очищен','cleared']
  }[modeData.state] || ['Не удалось проверить','error'];
  stateEl.textContent = view[0]; stateEl.classList.add(view[1]);
  const counts = [];
  if (modeData.state !== 'synchronized' && item.message) counts.push(vpnMessage(item.message));
  if (item.source_lines != null) counts.push(`${item.source_lines} строк в источнике`);
  if (item.cli_lines_after != null) counts.push(`${item.cli_lines_after} в AdGuard VPN`);
  counts.push(`+${item.added || 0}`, `−${item.removed || 0}`);
  if (item.failed) counts.push(`не применено ${item.failed}`);
  if (item.warnings) counts.push(`предупреждений ${item.warnings}`);
  if (item.finished_at) counts.push(formatDateTime(item.finished_at));
  summaryEl.textContent = counts.join(' · ');
}
function renderExclusions(data) {
  state.exclusions = data;
  el.generalExclusionsUrl.value = data?.general?.url || ''; el.selectiveExclusionsUrl.value = data?.selective?.url || ''; el.exclusionsSchedule.value = data?.schedule || '05:00';
  renderExclusionsTask(data?.status);
  renderScheduler(data?.scheduler);
  renderExclusionsMode(data, 'general'); renderExclusionsMode(data, 'selective');
}
function stopExclusionsPolling() { window.clearTimeout(state.exclusionsTimer); state.exclusionsTimer = null; state.exclusionsJobId = null; state.exclusionsPollFailures = 0; }
function scheduleExclusionsPoll(delay = 1000) { window.clearTimeout(state.exclusionsTimer); state.exclusionsTimer = window.setTimeout(pollExclusions, delay); }
const exclusionsModalIsOpen = () => !el.exclusionsModal.classList.contains('hidden');
function startExclusionsPolling(jobId) { state.exclusionsJobId = jobId || state.exclusions?.status?.active_job?.job_id || null; state.exclusionsPollFailures = 0; scheduleExclusionsPoll(700); }
async function pollExclusions() {
  try {
    const current = await api('exclusions.sync.get'); renderExclusions(current); state.exclusionsPollFailures = 0;
    if (current.status?.active_job) { state.exclusionsJobId = current.status.active_job.job_id; scheduleExclusionsPoll(1000); return; }
    const completedJob = !!state.exclusionsJobId;
    state.exclusionsJobId = null;
    state.exclusionsPollFailures = 0;
    if (completedJob) await Promise.allSettled([refreshVisibleActivity(), refreshStatusAndMode()]);
    if (exclusionsModalIsOpen()) scheduleExclusionsPoll(15000); else stopExclusionsPolling();
  } catch (error) {
    state.exclusionsPollFailures += 1;
    if (el.exclusionsTaskStatus && !el.exclusionsTaskStatus.classList.contains('hidden')) el.exclusionsTaskMessage.textContent = `Нет связи с панелью, повторяем запрос… (${state.exclusionsPollFailures})`;
    scheduleExclusionsPoll(Math.min(5000, 1200 + state.exclusionsPollFailures * 500));
  }
}
async function refreshExclusions() {
  const data = await api('exclusions.sync.get'); renderExclusions(data);
  if (data.status?.active_job) startExclusionsPolling(data.status.active_job.job_id);
  else if (exclusionsModalIsOpen()) scheduleExclusionsPoll(15000);
  else if (state.exclusionsTimer) stopExclusionsPolling();
  return data;
}
function setBusy(value) {
  state.busy = value;
  document.querySelectorAll('button').forEach((button) => {
    button.disabled = value || button.hasAttribute('data-permanent-disabled');
  });
  if (!state.appearanceReady) setAppearanceControlsDisabled(true);
  if (!value) restoreIdleButtonStates();
}
function restoreIdleButtonStates() {
  if (state.busy) return;
  updateSmartButtons();
  renderLocationSelection();
  setAuthRequired(state.authRequired);
  renderUpdateNotice();
  el.btnLoginSpeed.disabled = !state.loginData?.speed_up_available;
  updateActivityLoadMore();
}
function updateSmartButtons() {
  el.btnModeGeneral.classList.toggle('active-mode', state.currentMode?.value === 'general');
  el.btnModeSelective.classList.toggle('active-mode', state.currentMode?.value === 'selective');
  if (state.busy) return;
  const updating = state.updateStatus?.result === 'running';
  el.btnDisconnect.disabled = updating || !(state.currentStatus && state.currentStatus.connected);
  [el.btnConnectLast, el.btnFastest, el.btnRefreshStatus, el.btnRefreshLocations, el.btnModeGeneral, el.btnModeSelective].forEach((button) => { button.disabled = updating; });
  setExclusionsControls(state.exclusions?.status?.active_job);
}
async function api(action, payload = {}, options = {}) {
  const response = await fetch(API_URL, { method:'POST', headers:{ 'Content-Type':'application/json' }, body:JSON.stringify({ action, ...payload }), keepalive:options.keepalive === true });
  const body = await response.text(); let result;
  try { result = JSON.parse(body); } catch { throw new Error(`Не удалось прочитать ответ панели управления (HTTP ${response.status})`); }
  setUpdateNotice(result?.update);
  if (result?.error?.code === 'NOT_LOGGED_IN') setAuthRequired(true);
  if (result?.error?.code === 'LOGIN_NOT_ACTIVE') result.error.message = 'Вход уже не ожидает подтверждения.';
  if (!response.ok || !result.ok) {
    const messages = {
      CLI_NOT_FOUND:'AdGuard VPN недоступен на роутере.',
      CLI_OUTPUT_UNRECOGNIZED:'Не удалось распознать ответ AdGuard VPN.',
      UPDATE_UNAVAILABLE:'Нет доступного обновления AdGuard VPN.',
      UPDATE_STORAGE_UNAVAILABLE:'Проверьте свободное место на роутере.',
      CLI_ERROR:'AdGuard VPN не смог выполнить команду.',
      CLI_TIMEOUT:'AdGuard VPN не ответил вовремя.',
      NOT_LOGGED_IN:'Требуется вход в AdGuard VPN. Нажмите «Войти».',
      LOGIN_START_FAILED:'Не удалось начать вход в AdGuard VPN.',
      OPERATION_IN_PROGRESS:'AdGuard VPN ещё выполняет другую операцию.',
      INTERNAL_ERROR:'Панель управления не смогла выполнить запрос.',
      DEPENDENCY_MISSING:'На роутере отсутствует компонент, необходимый для работы панели управления.',
      STORAGE_ERROR:'Панель управления не смогла получить доступ к данным на роутере.',
      LOCATION_NOT_FOUND:'Локация недоступна. Обновите список локаций.',
      LOCATION_AMBIGUOUS:'В списке несколько локаций с таким названием. Выберите другую.',
      INVALID_LOCATION:'Выберите локацию из списка.',
      INVALID_MODE:'Выберите режим исключений.',
      INVALID_SCHEDULE:'Проверьте расписание обновления списков.',
      INVALID_URL:'Проверьте адрес списка исключений.',
      INVALID_APPEARANCE:'Проверьте настройки оформления.',
      INVALID_ASSET:'Проверьте формат и размер изображения.'
    };
    const error = new Error(messages[result.error?.code] || vpnMessage(result.error?.message) || `Ошибка запроса (HTTP ${response.status})`);
    error.code = result.error?.code;
    error.coalesceSince = Number(result.error?.details) || 0;
    throw error;
  }
  return result.data;
}
function activeAppearanceDevice() { return window.innerWidth <= 640 ? 'mobile' : 'desktop'; }
let renderedAppearanceDevice = activeAppearanceDevice();
const normalizeTheme = (value) => ['night', 'day'].includes(value) ? value : 'evening';
function setAppearanceControlsDisabled(value) {
  [el.btnThemeEvening, el.btnThemeNight, el.btnThemeDay, el.rangeOpacity, el.rangeBgSize, el.rangeBgX, el.rangeBgY].forEach((control) => { control.disabled = value; });
}
function applyTheme(value) {
  const theme = normalizeTheme(value);
  document.documentElement.dataset.theme = theme;
  [el.btnThemeEvening, el.btnThemeNight, el.btnThemeDay].forEach((button) => {
    const active = button.dataset.themeOption === theme;
    button.classList.toggle('active-theme', active);
    button.setAttribute('aria-pressed', String(active));
  });
  return theme;
}
function applyTransparency(panelOpacity) {
  const root = document.documentElement;
  const opacity = clampAppearanceOpacity(panelOpacity);
  const transparency = APPEARANCE_MAX_OPACITY - opacity;
  const progress = transparency / APPEARANCE_MAX_OPACITY;
  const posterVariable = activeAppearanceDevice() === 'mobile' ? '--poster-mobile-opacity' : '--poster-opacity';
  const posterBase = Number(getComputedStyle(root).getPropertyValue(posterVariable)) || 0.2;
  root.style.setProperty('--panel-surface-opacity', (0.12 + opacity * (0.78 / APPEARANCE_MAX_OPACITY)).toFixed(3));
  root.style.setProperty('--page-overlay-opacity', Math.min(1, 0.1 + opacity).toFixed(3));
  root.style.setProperty('--poster-current-opacity', (posterBase + (1 - posterBase) * progress).toFixed(3));
}
function applyAppearance(settings, populateControls = true, refreshAssets = false) {
  if (!settings) return;
  const normalized = { ...settings, theme:normalizeTheme(settings.theme) };
  state.appearance = normalized;
  localStorage.setItem('adguardVpnPanelAppearance', JSON.stringify(normalized));
  applyTheme(normalized.theme);
  const current = normalized[activeAppearanceDevice()] || normalized.desktop;
  if (!current) return;
  const root = document.documentElement;
  root.style.setProperty('--panel-opacity', current.panelOpacity);
  applyTransparency(current.panelOpacity);
  root.style.setProperty('--bg-size', `${current.bgSize}%`);
  root.style.setProperty('--bg-pos-x', `${current.bgPosX}%`);
  root.style.setProperty('--bg-pos-y', `${current.bgPosY}%`);
  if (refreshAssets) {
    root.style.setProperty('--poster-url', `url("/vpn-panel/assets/anime-poster.webp?v=${Date.now()}")`);
    q('favicon').href = `/vpn-panel/favicon.ico?v=${Date.now()}`;
  }
  if (populateControls) { el.rangeOpacity.value = transparencyFromPanelOpacity(current.panelOpacity); el.rangeBgSize.value = current.bgSize; el.rangeBgX.value = current.bgPosX; el.rangeBgY.value = current.bgPosY; updateAppearanceOutputs(); }
}
function appearanceFromControls() { return { panelOpacity:panelOpacityFromTransparency(el.rangeOpacity.value), bgSize:el.rangeBgSize.value, bgPosX:el.rangeBgX.value, bgPosY:el.rangeBgY.value }; }
const wait = (milliseconds) => new Promise((resolve) => window.setTimeout(resolve, milliseconds));
async function saveAppearanceBatch(batch) {
  let lastError;
  for (let attempt = 0; attempt < 2; attempt += 1) {
    try {
      if (batch.theme) await api('appearance.theme.set', { theme:state.appearance.theme }, { keepalive:true });
      for (const device of batch.devices) await api('appearance.set', { device, settings:state.appearance[device] }, { keepalive:true });
      return;
    } catch (error) {
      lastError = error;
      if (attempt === 0) await wait(800);
    }
  }
  throw lastError;
}
const appearanceSaves = createAppearanceSaveController({ save:saveAppearanceBatch, onError:(error) => showToast(error.message, 'error-toast', 3200) });
function setTheme(theme) {
  if (!state.appearanceReady || !['evening', 'night', 'day'].includes(theme) || theme === state.appearance.theme) return;
  applyAppearance({ ...state.appearance, theme }, false);
  appearanceSaves.queue({ theme:true }, true);
}
async function uploadImage(type, input, maxBytes) {
  const file = input.files?.[0];
  if (!file) throw new Error('Сначала выберите файл.');
  if (file.size > maxBytes) throw new Error(`Размер файла больше ${maxBytes === 2097152 ? '2 МБ' : '100 КБ'}.`);
  const data = await new Promise((resolve, reject) => { const reader = new FileReader(); reader.onload = () => resolve(reader.result); reader.onerror = () => reject(new Error('Не удалось прочитать файл.')); reader.readAsDataURL(file); });
  const result = await api('appearance.upload', { type, data });
  applyAppearance({ ...state.appearance, assets:result.settings?.assets || state.appearance?.assets }, true, true);
}
function renderStatus(status) {
  if (JSON.stringify(state.currentStatus) === JSON.stringify(status || null)) return;
  state.currentStatus = status || null;
  el.statusPanel.dataset.state = status?.connected ? 'connected' : status ? 'disconnected' : 'unknown';
  if (status?.connected) { el.statusBadge.textContent = 'Подключён'; el.statusBadge.className = 'status-badge status-online'; el.locationLabel.textContent = 'Текущая локация:'; el.locationBadge.textContent = locationLabel(status.location); el.locationBadge.className = 'location-badge'; el.locationRow.style.display = ''; }
  else if (status?.reconnecting) { el.statusBadge.textContent = 'Переподключение'; el.statusBadge.className = 'status-badge status-offline'; el.locationLabel.textContent = 'Локация:'; el.locationBadge.textContent = locationLabel(status.location); el.locationBadge.className = 'location-badge'; el.locationRow.style.display = ''; }
  else { el.statusBadge.textContent = status ? 'Отключён' : '—'; el.statusBadge.className = 'status-badge status-offline'; el.locationLabel.textContent = 'Последняя локация:'; el.locationBadge.textContent = status?.last_location ? `${locationLabel(status.last_location)} (последняя)` : '—'; el.locationBadge.className = 'location-badge location-offline'; el.locationRow.style.display = status?.last_location ? '' : 'none'; }
  updateSmartButtons();
  renderLocationSelection();
}
function renderMode(mode) { if (state.currentMode?.value === mode?.value) return; state.currentMode = mode || null; el.modeText.textContent = modeLabel(mode?.value); updateSmartButtons(); }
function renderHealth(data) {
  const rows = [
    ['AdGuard VPN CLI', data.cli?.available, data.cli?.path],
    ['jq', data.jq?.available, data.jq?.version],
    ['timeout', data.timeout?.available, 'Доступен'],
    ['lighttpd', data.lighttpd?.running, data.lighttpd?.running ? `Запущен (PID: ${data.lighttpd.pids})` : 'Не запущен'],
    ['Хранилище', data.storage?.state_dir_exists, data.storage?.favorites_file_exists ? 'Избранное создано' : 'Будет создано при первом добавлении']
  ];
  el.healthStatus.innerHTML = rows.map(([name, ok, detail]) => `<div class="health-item"><span>${escapeHtml(name)}</span><span class="${ok ? 'health-ok' : 'health-error'}">${ok ? 'Готово' : 'Требует внимания'}${detail ? ` · ${escapeHtml(detail)}` : ''}</span></div>`).join('');
  state.healthExpanded = true;
  el.healthStatus.classList.remove('hidden');
  setButtonLabel(el.btnRefreshHealth, 'Свернуть');
}
function comparableLocation(value) { return String(value || '').trim().replace(/\s+\(Virtual\)$/i, '').toUpperCase(); }
function isCurrent(item) { return !!(state.currentStatus?.connected && comparableLocation(state.currentStatus.location) === comparableLocation(item.connect_target || item.city)); }
function isStatusLocation(item) { const status = state.currentStatus; const location = status?.connected ? status.location : status?.last_location; return !!(location && comparableLocation(location) === comparableLocation(item.connect_target || item.city)); }
function isFavorite(item) { return state.favorites.has(item.location_key); }
function filteredLocations() {
  const items = [...state.locations].sort((a, b) => Number(isFavorite(b)) - Number(isFavorite(a))); const filter = state.filter.trim().toLowerCase();
  return filter ? items.filter((item) => [item.country,item.city,translateCountry(item.country, item.iso),translateCity(item.city)].some((value) => String(value).toLowerCase().includes(filter))) : items;
}
function renderLocations() {
  const rows = filteredLocations(); if (!rows.length) { const html = '<tr><td colspan="5">Ничего не найдено</td></tr>'; if (state.renderedLocationsHtml !== html) { el.locationsBody.innerHTML = html; state.renderedLocationsHtml = html; } return; }
  let hadFavorite = false; let divider = false;
  const html = rows.map((item) => {
    const favorite = isFavorite(item), current = isCurrent(item), selected = isStatusLocation(item); let separator = '';
    if (favorite) hadFavorite = true; else if (hadFavorite && !divider && !state.filter.trim()) { divider = true; separator = '<tr class="favorites-divider"><td colspan="5"><div class="favorites-divider-line"></div></td></tr>'; }
    const country = translateCountry(item.country, item.iso), city = translateCity(item.city), ping = item.ping_ms == null ? '—' : `${item.ping_ms} ms`;
    return `${separator}<tr class="${selected ? 'current-row' : ''}"><td class="col-country" title="${escapeHtml(country)}">${escapeHtml(country)}</td><td class="col-city" title="${escapeHtml(city)}">${escapeHtml(city)}</td><td class="col-ping">${escapeHtml(ping)}</td><td class="col-fav"><button class="fav-btn ${favorite ? 'fav-active' : 'fav-idle'}" data-favorite="${escapeHtml(item.location_key)}">${favorite ? '★' : '☆'}</button></td><td class="col-action"><button class="${current ? 'current-btn' : ''}" data-location="${escapeHtml(item.location_key)}" ${current ? 'disabled' : ''}>${current ? 'Текущая' : 'Подкл.'}</button></td></tr>`;
  }).join('');
  if (state.renderedLocationsHtml !== html) { el.locationsBody.innerHTML = html; state.renderedLocationsHtml = html; }
}
function renderLocationSelection() {
  document.querySelectorAll('[data-location]').forEach((button) => {
    const item = state.locations.find((candidate) => candidate.location_key === button.dataset.location);
    if (!item) return;
    const current = isCurrent(item), row = button.closest('tr');
    row?.classList.toggle('current-row', isStatusLocation(item));
    button.classList.toggle('current-btn', current);
    setButtonLabel(button, current ? 'Текущая' : 'Подкл.');
    button.disabled = current || state.busy || state.updateStatus?.result === 'running';
  });
}
async function refreshStatusAndMode() {
  state.statusEpoch += 1; state.modeEpoch += 1;
  const statusResult = await Promise.resolve().then(() => api('vpn.status.get')).then((value) => ({ status:'fulfilled', value }), (reason) => ({ status:'rejected', reason }));
  if (statusResult.status === 'fulfilled') renderStatus(statusResult.value);
  const modeResult = await Promise.resolve().then(() => api('exclusions.mode.get')).then((value) => ({ status:'fulfilled', value }), (reason) => ({ status:'rejected', reason }));
  if (modeResult.status === 'fulfilled') renderMode(modeResult.value);
  const failed = [statusResult, modeResult].find((result) => result.status === 'rejected');
  if (failed) throw failed.reason;
}
async function refreshLocations(isCurrent = () => true) { const [locations, favorites] = await Promise.all([api('locations.list'), api('favorites.list')]); if (!isCurrent()) return; state.locations = Array.isArray(locations.locations) ? locations.locations : []; state.favorites = new Set(favorites.favorites || []); renderLocations(); }
async function syncAfterFailedConnect() {
  const statusEpoch = state.statusEpoch;
  const locationsEpoch = ++state.locationsEpoch;
  const isCurrent = () => statusEpoch === state.statusEpoch && locationsEpoch === state.locationsEpoch;
  try { const status = await api('vpn.status.get'); if (isCurrent()) renderStatus(status); } catch { /* Keep the original connection error visible. */ }
  if (isCurrent()) await refreshLocations(isCurrent).catch(() => {});
}
async function backgroundApi(action) {
  let lastError;
  let coalesceSince = 0;
  for (const delay of [0, 1000, 2000, 4000, 8000, 16000, 16000, 16000, 16000]) {
    if (delay) await wait(delay);
    if (state.busy) { lastError = new Error('AdGuard VPN ещё выполняет другую операцию.'); lastError.code = 'OPERATION_IN_PROGRESS'; continue; }
    try { return await api(action, { background:true, ...(coalesceSince ? { coalesce_since:coalesceSince } : {}) }); }
    catch (error) { if (error.code !== 'OPERATION_IN_PROGRESS') throw error; lastError = error; if (!coalesceSince) coalesceSince = error.coalesceSince; }
  }
  throw lastError;
}
function loadSnapshot(data) {
  applyAppearance(data.appearance);
  state.appearanceReady = true;
  setAppearanceControlsDisabled(false);
  if (data.status) renderStatus(data.status);
  if (data.mode) renderMode(data.mode);
  if (Array.isArray(data.locations?.locations)) state.locations = data.locations.locations;
  state.favorites = new Set(data.favorites || []);
  if (Array.isArray(data.locations?.locations)) renderLocations();
}
async function refreshInitialStatus() {
  const epoch = state.statusEpoch;
  try { const status = await backgroundApi('vpn.status.get'); if (epoch === state.statusEpoch) renderStatus(status); }
  catch (error) { if (epoch === state.statusEpoch) { renderStatus(null); showToast(error.message, 'error-toast', 4200); } }
}
async function refreshInitialCachedData(action, epochKey, apply) {
  const epoch = state[epochKey];
  try { const data = await backgroundApi(action); while (state.busy && epoch === state[epochKey]) await wait(100); if (epoch === state[epochKey]) apply(data); }
  catch (error) { if (epoch === state[epochKey]) showToast(error.message, 'error-toast', 4200); }
}
const localDay = () => new Date().toLocaleDateString('sv-SE');
async function refreshRecentPreview() {
  const requestId = ++state.previewRequestId;
  try {
    const data = await api('activity.recent');
    if (requestId !== state.previewRequestId) return;
    state.previewEvents = uniqueActivityEntries(Array.isArray(data.entries) ? data.entries.filter((item) => item?.kind === 'event') : []);
    state.previewLoaded = true;
    state.previewError = false;
    renderRecentPreview();
  } catch (error) {
    if (requestId === state.previewRequestId && !state.previewLoaded) {
      state.previewLoaded = true;
      state.previewError = true;
      renderRecentPreview();
    }
    throw error;
  }
}
async function refreshActivityDays(selected = el.activityDay.value || localDay()) { const data = await api('activity.days'); const days = Array.from(new Set([localDay(), ...(Array.isArray(data.days) ? data.days : [])])).sort().reverse(); el.activityDay.innerHTML = days.map((day) => `<option value="${escapeHtml(day)}">${escapeHtml(day)}</option>`).join(''); el.activityDay.value = days.includes(selected) ? selected : localDay(); return days; }
function updateActivityLoadMore() { el.btnLoadMoreActivity.classList.toggle('hidden', !state.activityHasMore); el.btnLoadMoreActivity.disabled = false; }
async function refreshActivity(day = el.activityDay.value) { const data = await api('activity.list', day ? { date: day, offset:0 } : { offset:0 }); state.journalEntries = uniqueActivityEntries(Array.isArray(data.entries) ? data.entries : []); state.activityOffset = Number(data.next_offset) || 0; state.activityHasMore = data.has_more === true; renderRecentActions(); updateActivityLoadMore(); }
async function loadMoreActivity() { if (!state.activityHasMore) return; el.btnLoadMoreActivity.disabled = true; try { const data = await api('activity.list', { date:el.activityDay.value, offset:state.activityOffset }); const entries = Array.isArray(data.entries) ? data.entries : []; state.journalEntries = uniqueActivityEntries([...entries, ...state.journalEntries]); state.activityOffset = Number(data.next_offset) || state.activityOffset; state.activityHasMore = data.has_more === true; renderRecentActions(); } finally { updateActivityLoadMore(); } }
async function refreshVisibleActivity({ silent = false } = {}) {
  const requests = [refreshRecentPreview()];
  if (!el.diagnosticsModal.classList.contains('hidden')) requests.push(refreshDiagnosticsJournal({ silent }));
  await Promise.allSettled(requests);
}
async function execute(loading, success, operation, after, onError, { fastComplete = false } = {}) {
  if (state.busy) return; showToast(loading, 'loading', 0); setBusy(true);
  let reconcile = null;
  try {
    const data = await operation();
    const successMessage = await after?.(data);
    if (!fastComplete) await refreshVisibleActivity();
    showToast(successMessage || success, 'success');
  } catch (error) {
    if (fastComplete) reconcile = onError;
    else { await onError?.().catch(() => {}); await refreshVisibleActivity(); }
    showToast(error.message, 'error-toast', 3200);
  } finally {
    setBusy(false);
    if (fastComplete) {
      if (reconcile) void Promise.resolve().then(reconcile).catch(() => {});
      void refreshVisibleActivity({ silent:true }).catch(() => {});
    }
  }
}
function updateClearFilterButton() { el.btnClearFilter.classList.toggle('hidden', !el.filterInput.value.trim()); }

el.btnRefreshStatus.addEventListener('click', () => { state.statusEpoch += 1; state.modeEpoch += 1; execute('Обновление статуса...', 'Статус и режим обновлены', () => api('panel.status.refresh'), async (data) => { renderStatus(data.status); renderMode(data.mode); renderLocations(); }, null, { fastComplete:true }); });
el.btnRefreshLocations.addEventListener('click', () => { state.locationsEpoch += 1; execute('Обновление списка локаций...', 'Список локаций обновлён', () => api('panel.locations.refresh'), async (data) => { state.locations = Array.isArray(data.locations) ? data.locations : []; renderLocations(); }, null, { fastComplete:true }); });
el.btnRefreshHealth.addEventListener('click', () => {
  if (state.healthExpanded) {
    state.healthExpanded = false;
    el.healthStatus.classList.add('hidden');
    setButtonLabel(el.btnRefreshHealth, 'Проверить');
    return;
  }
  execute('Проверка диагностики...', 'Диагностика завершена', () => api('panel.diagnostics.run'), async (health) => renderHealth(health));
});
async function refreshDiagnosticsJournal({ silent = false } = {}) {
  const today = localDay();
  try {
    await refreshActivityDays(today);
    await refreshActivity(today);
  } catch (error) {
    if (!silent) showToast(error.message, 'error-toast', 3200);
  }
}
el.btnDiagnostics.addEventListener('click', () => { refreshStorage(); el.diagnosticsModal.classList.remove('hidden'); el.btnCloseDiagnostics.focus(); refreshDiagnosticsJournal(); });
let storageLoading = false;
function formatStorage(kib) {
  return kib < 1024 ? kib + ' КиБ' : (kib / 1024).toLocaleString('ru-RU', {maximumFractionDigits:2}) + ' МиБ';
}
async function refreshStorage(action = 'storage') {
  if (storageLoading) return;
  const info = q('storageInfo'), meter = q('storageMeter'), estimate = q('storageEstimate');
  const clean = q('storageClean'), drop = q('storageDrop'), refresh = q('storageRefresh');
  if (action === 'clean' && !confirm('Удалить старые архивы, лишние копии планировщика и ротированные журналы VPN? Если нужны журналы, сначала скачайте их. Активные журналы и версия для отката сохранятся.')) return;
  if (action === 'drop-previous' && !confirm('Удалить резервную копию панели управления ' + drop.dataset.version + '? Вернуться к этой версии из панели будет невозможно.')) return;
  storageLoading = true;
  clean.disabled = drop.disabled = refresh.disabled = true;
  info.textContent = action === 'storage' ? 'Получаем данные…' : 'Освобождаем место…';
  estimate.textContent = '';
  meter.classList.add('hidden');
  drop.classList.add('hidden');
  try {
    const response = await fetch(API_URL + '?panel-' + action, {
      method:'POST', cache:'no-store', signal:AbortSignal.timeout(60000),
      headers:{'X-Panel-Update':'1','X-Panel-Version':drop.dataset.version || ''}
    });
    const data = await response.json();
    if (data.error === 'busy') { info.textContent = 'Идёт другая операция. Обновите данные позже.'; return; }
    if (!response.ok || !(data.total > 0) || !(data.free >= 0)) throw new Error();
    info.textContent = 'Свободно ' + formatStorage(data.free) + ' из ' + formatStorage(data.total);
    if (action !== 'storage') info.textContent += ' · Освобождено ' + formatStorage(data.freed);
    meter.max = data.total;
    meter.value = data.total - data.free;
    meter.classList.remove('hidden');
    estimate.textContent = data.candidates ? 'Файлы для очистки ≈ ' + formatStorage(data.candidates) : 'Нет файлов для очистки';
    clean.disabled = !data.candidates;
    drop.dataset.version = data.previous;
    drop.textContent = 'Удалить копию ' + data.previous;
    drop.classList.toggle('hidden', !data.previous);
    drop.disabled = false;
  } catch {
    info.textContent = 'Не удалось подтвердить состояние хранилища. Обновите данные.';
  } finally { storageLoading = refresh.disabled = false; }
}
q('storageClean').addEventListener('click', () => refreshStorage('clean'));
q('storageDrop').addEventListener('click', () => refreshStorage('drop-previous'));
q('storageRefresh').addEventListener('click', () => refreshStorage());
q('storageFromUpdate').addEventListener('click', () => { closeVersionHistory(); el.btnDiagnostics.click(); });
function closeDiagnostics() { el.diagnosticsModal.classList.add('hidden'); el.btnDiagnostics.focus(); }
el.btnCloseDiagnostics.addEventListener('click', closeDiagnostics);
el.diagnosticsModal.querySelector('[data-close-diagnostics]').addEventListener('click', closeDiagnostics);
document.addEventListener('keydown', (event) => { if (event.key === 'Escape' && !el.diagnosticsModal.classList.contains('hidden')) closeDiagnostics(); });
function closeVersionHistory() { el.versionHistoryModal.classList.add('hidden'); el.btnVersionHistory.focus(); }
el.btnVersionHistory.addEventListener('click', () => { openVersionHistory(); });
el.btnCloseVersionHistory.addEventListener('click', closeVersionHistory);
el.versionHistoryModal.querySelector('[data-close-version-history]').addEventListener('click', closeVersionHistory);
document.addEventListener('keydown', (event) => { if (event.key === 'Escape' && !el.versionHistoryModal.classList.contains('hidden')) closeVersionHistory(); });
function closeCliUpdate() { el.cliUpdateModal.classList.add('hidden'); el.btnCliUpdate.focus(); }
el.btnCliUpdate.addEventListener('click', () => {
  if (!state.updateNotice?.version || state.updateStatus?.result === 'running') return;
  el.cliUpdateConfirmText.textContent = `Обновить AdGuard VPN на роутере до версии ${state.updateNotice.version}? Версия панели управления не изменится. Перед установкой панель временно сохранит копию приложения и оба списка исключений. Затем проверит результат и при необходимости восстановит подключение.`;
  el.cliUpdateModal.classList.remove('hidden'); el.btnConfirmCliUpdate.focus();
});
el.btnCloseCliUpdate.addEventListener('click', closeCliUpdate);
el.cliUpdateModal.querySelector('[data-close-cli-update]').addEventListener('click', closeCliUpdate);
document.addEventListener('keydown', (event) => { if (event.key === 'Escape' && !el.cliUpdateModal.classList.contains('hidden')) closeCliUpdate(); });
el.btnConfirmCliUpdate.addEventListener('click', async () => {
  if (!state.updateNotice?.version || state.updateStatus?.result === 'running') return;
  el.btnConfirmCliUpdate.disabled = true;
  try {
    await api('cli.update.start');
    closeCliUpdate();
    renderUpdateStatus({ result:'running', message:'Запускаем обновление AdGuard VPN…' });
    await pollCliUpdate();
  } catch (error) { showToast('Не удалось запустить обновление AdGuard VPN. ' + error.message, 'error-toast', 5000); }
  finally { el.btnConfirmCliUpdate.disabled = false; }
});
function closeExclusions() { el.exclusionsModal.classList.add('hidden'); stopExclusionsPolling(); el.btnExclusions.focus(); }
el.btnExclusions.addEventListener('click', async () => { el.exclusionsModal.classList.remove('hidden'); el.btnCloseExclusions.focus(); try { await refreshExclusions(); } catch (error) { showToast(error.message, 'error-toast', 3200); } });
el.btnCloseExclusions.addEventListener('click', closeExclusions);
el.exclusionsModal.querySelector('[data-close-exclusions]').addEventListener('click', closeExclusions);
document.addEventListener('keydown', (event) => { if (event.key === 'Escape' && !el.exclusionsModal.classList.contains('hidden')) closeExclusions(); });
async function saveExclusionsUrl(mode) { const input = mode === 'general' ? el.generalExclusionsUrl : el.selectiveExclusionsUrl; await api('exclusions.sync.url.set', { mode, url:input.value.trim() }); await refreshExclusions(); showToast(`URL ${modeLabel(mode)} сохранён`, 'success'); }
el.btnSaveGeneralUrl.addEventListener('click', () => saveExclusionsUrl('general').catch((error) => showToast(error.message, 'error-toast', 3200)));
el.btnSaveSelectiveUrl.addEventListener('click', () => saveExclusionsUrl('selective').catch((error) => showToast(error.message, 'error-toast', 3200)));
el.btnSaveExclusionsSchedule.addEventListener('click', async () => { try { const result = await api('exclusions.sync.schedule.set', { schedule:el.exclusionsSchedule.value }); await refreshExclusions(); showToast(result.changed ? 'Время изменено — плановый запуск сегодня снова разрешён' : 'Время не изменилось', 'success'); } catch (error) { showToast(error.message, 'error-toast', 3200); } });
async function startExclusionsTask(action, type) {
  el.btnExclusionsSync.disabled = true; el.btnClearExclusions.disabled = true;
  if (type === 'sync') setButtonLabel(el.btnExclusionsSync, 'Запускаем…');
  try {
    const queued = await api(action);
    if (state.exclusions && queued.status) renderExclusions({ ...state.exclusions, status:queued.status });
    startExclusionsPolling(queued.job_id || queued.status?.active_job?.job_id);
    showToast(queued.already_running ? 'Задача исключений уже выполняется' : type === 'clear' ? 'Очистка поставлена в очередь' : 'Синхронизация поставлена в очередь', queued.already_running ? 'info' : 'success');
  } catch (error) {
    setExclusionsControls(state.exclusions?.status?.active_job);
    showToast(error.message, 'error-toast', 3200);
  }
}
el.btnExclusionsSync.addEventListener('click', () => startExclusionsTask('exclusions.sync.start', 'sync'));
el.btnClearExclusions.addEventListener('click', () => { if (window.confirm('Будут очищены списки исключений General и Selective в AdGuard VPN. Адреса списков и расписание сохранятся.')) startExclusionsTask('exclusions.clear.start', 'clear'); });
function formatLoginDuration(milliseconds) { const seconds = Math.max(0, Math.ceil(milliseconds / 1000)); return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`; }
function loginIsPending(data) { return data?.running || data?.exit_code == null; }
function renderLoginTiming() {
  const data = state.loginData; if (!data || !loginIsPending(data)) return;
  const now = Date.now(), details = [];
  if (Number.isFinite(data.expires_at_ms)) details.push(`Ссылка действует ещё ${formatLoginDuration(data.expires_at_ms - now)}.`);
  if (Number.isFinite(data.next_check_at_ms)) details.push(data.next_check_at_ms > now ? `Следующая проверка через ${formatLoginDuration(data.next_check_at_ms - now)}.` : 'Проверяем подтверждение…');
  el.loginExpires.textContent = details.join(' ');
}
function renderLogin(data) {
  state.loginData = data || null; renderLoginTiming();
  const pending = loginIsPending(data), url = data?.login_url;
  el.btnLoginSpeed.classList.toggle('hidden', !data?.speed_up_available); el.btnLoginSpeed.disabled = !data?.speed_up_available;
  if (url && pending) { el.loginHint.textContent = 'Откройте ссылку и подтвердите вход в браузере. Панель продолжает ждать результат.'; el.loginLink.href = url; el.loginLink.textContent = url; el.loginLink.classList.remove('hidden'); el.loginProgress.classList.remove('hidden'); }
  else if (pending) { el.loginHint.textContent = 'Получаем ссылку для входа…'; el.loginLink.classList.add('hidden'); el.loginProgress.classList.remove('hidden'); }
  else if (data?.outcome === 'failed') { el.loginHint.textContent = 'Не удалось выполнить вход. Попробуйте начать его заново.'; el.loginLink.classList.add('hidden'); el.loginProgress.classList.add('hidden'); }
  else { el.loginLink.classList.add('hidden'); el.loginProgress.classList.add('hidden'); }
}
function scheduleLoginPoll(delay = 1200) { window.clearTimeout(state.loginTimer); state.loginTimer = window.setTimeout(pollLogin, delay); }
async function pollLogin() {
  try { const data = await api('auth.login.status'); renderLogin(data); if (loginIsPending(data)) { scheduleLoginPoll(); return; } if (data.outcome === 'authenticated' || data.outcome === 'already_authenticated') await completeLogin(data.outcome); }
  catch (error) { el.loginHint.textContent = error.message; if (loginIsPending(state.loginData)) scheduleLoginPoll(1500); }
}
async function completeLogin(outcome = 'authenticated') {
  setAuthRequired(false);
  await refreshStatusAndMode().catch(() => {});
  state.locationsEpoch += 1;
  await refreshLocations().catch(() => {});
  await refreshVisibleActivity();
  closeLogin();
  showToast(outcome === 'already_authenticated' ? 'Вход в AdGuard VPN уже выполнен' : 'Вход в AdGuard VPN выполнен', 'success');
}
function openLoginModal() {
  el.loginModal.classList.remove('hidden'); el.loginHint.textContent = 'Получаем ссылку для входа…'; el.loginLink.classList.add('hidden'); el.loginExpires.textContent = ''; el.loginProgress.classList.remove('hidden');
  window.clearInterval(state.loginClockTimer); state.loginClockTimer = window.setInterval(renderLoginTiming, 1000);
}
function closeLogin() { window.clearTimeout(state.loginTimer); window.clearInterval(state.loginClockTimer); state.loginTimer = null; state.loginClockTimer = null; state.loginData = null; el.loginModal.classList.add('hidden'); if (!el.btnLogin.disabled) el.btnLogin.focus(); }
el.btnLogin.addEventListener('click', async () => {
  if (!state.authRequired) return; openLoginModal();
  try { const data = await api('auth.login.start'); renderLogin(data); if (loginIsPending(data)) scheduleLoginPoll(500); else if (data.outcome === 'authenticated' || data.outcome === 'already_authenticated') await completeLogin(data.outcome); }
  catch (error) { el.loginHint.textContent = error.message; }
});
el.btnLoginSpeed.addEventListener('click', async () => {
  el.btnLoginSpeed.disabled = true;
  try { const data = await api('auth.login.speed'); renderLogin(data); if (loginIsPending(data)) scheduleLoginPoll(250); }
  catch (error) { el.loginHint.textContent = error.message; }
  finally { if (state.loginData?.speed_up_available) el.btnLoginSpeed.disabled = false; }
});
el.btnCloseLogin.addEventListener('click', closeLogin);
el.loginModal.querySelector('[data-close-login]').addEventListener('click', closeLogin);
document.addEventListener('keydown', (event) => { if (event.key === 'Escape' && !el.loginModal.classList.contains('hidden')) closeLogin(); });
el.btnConnectLast.addEventListener('click', () => { state.statusEpoch += 1; execute('Подключение к последней локации...', 'VPN подключён', () => api('vpn.connect.last'), async (status) => { renderStatus(status); renderLocations(); }, syncAfterFailedConnect, { fastComplete:true }); });
el.btnFastest.addEventListener('click', () => { state.statusEpoch += 1; execute('Подключение к быстрой локации...', 'VPN подключён', () => api('vpn.connect.fastest'), async (status) => { renderStatus(status); renderLocations(); }, syncAfterFailedConnect, { fastComplete:true }); });
el.btnDisconnect.addEventListener('click', () => { state.statusEpoch += 1; execute('Отключение VPN...', 'VPN отключён', () => api('vpn.disconnect'), async (status) => { renderStatus(status); renderLocations(); }, null, { fastComplete:true }); });
function setMode(mode) {
  state.modeEpoch += 1;
  const label = modeLabel(mode);
  return execute(`Переключение режима на ${label}...`, `Режим переключён: ${label}`, () => api('exclusions.mode.set', { mode }), async (result) => {
    renderMode(result);
    return result.outcome === 'already_selected' ? `${label} уже выбран` : undefined;
  }, null, { fastComplete:true });
}
el.btnModeGeneral.addEventListener('click', () => setMode('general'));
el.btnModeSelective.addEventListener('click', () => setMode('selective'));
el.btnThemeEvening.addEventListener('click', () => setTheme('evening'));
el.btnThemeNight.addEventListener('click', () => setTheme('night'));
el.btnThemeDay.addEventListener('click', () => setTheme('day'));
['rangeOpacity','rangeBgSize','rangeBgX','rangeBgY'].forEach((id) => el[id].addEventListener('input', () => {
  const base = state.appearance || {};
  const device = activeAppearanceDevice();
  applyAppearance({ ...base, [device]:appearanceFromControls() }, false);
  updateAppearanceOutputs();
  appearanceSaves.queue({ device });
}));
['rangeOpacity','rangeBgSize','rangeBgX','rangeBgY'].forEach((id) => el[id].addEventListener('change', () => appearanceSaves.flush()));
el.btnUploadPoster.addEventListener('click', () => execute('Загрузка фона...', 'Фон загружен', () => uploadImage('background', el.inputFilePoster, 2097152)));
el.btnUploadFavicon.addEventListener('click', () => execute('Загрузка иконки...', 'Иконка загружена', () => uploadImage('favicon', el.inputFileFavicon, 102400)));
el.inputFilePoster.addEventListener('change', () => updateFileName(el.inputFilePoster, el.posterFileName));
el.inputFileFavicon.addEventListener('change', () => updateFileName(el.inputFileFavicon, el.faviconFileName));
window.addEventListener('resize', () => {
  const nextDevice = activeAppearanceDevice();
  if (nextDevice === renderedAppearanceDevice) return;
  renderedAppearanceDevice = nextDevice;
  applyAppearance(state.appearance);
});
window.addEventListener('pagehide', () => {
  const batch = appearanceSaves.pending();
  if (batch.theme) fetch(API_URL, { method:'POST', headers:{ 'Content-Type':'application/json' }, body:JSON.stringify({ action:'appearance.theme.set', theme:state.appearance.theme }), keepalive:true }).catch(() => {});
  batch.devices.forEach((device) => fetch(API_URL, { method:'POST', headers:{ 'Content-Type':'application/json' }, body:JSON.stringify({ action:'appearance.set', device, settings:state.appearance[device] }), keepalive:true }).catch(() => {}));
});
el.filterInput.addEventListener('input', () => { state.filter = el.filterInput.value; updateClearFilterButton(); renderLocations(); });
el.btnClearFilter.addEventListener('click', () => { el.filterInput.value = ''; state.filter = ''; updateClearFilterButton(); renderLocations(); el.filterInput.focus(); });
el.activityDay.addEventListener('change', () => { refreshActivity().catch((error) => showToast(error.message, 'error-toast', 3200)); });
el.btnLoadMoreActivity.addEventListener('click', () => loadMoreActivity().catch((error) => showToast(error.message, 'error-toast', 3200)));
el.btnDownloadActivity.addEventListener('click', async () => {
  el.btnDownloadActivity.disabled = true;
  try {
    const day = el.activityDay.value || localDay();
    const response = await fetch(API_URL, { method:'POST', headers:{ 'Content-Type':'application/json', 'X-Panel-Journal':'1' }, body:JSON.stringify({ action:'journal.download', date:day }) });
    if (!response.ok) throw new Error(`Не удалось скачать журнал (HTTP ${response.status})`);
    if (!response.headers.get('Content-Type')?.startsWith('application/gzip')) throw new Error('Не удалось получить архив журналов. Проверьте наличие журналов и утилит tar и gzip.');
    const url = URL.createObjectURL(await response.blob()); const link = document.createElement('a'); link.href = url; link.download = `adguard-vpn-full-${day}.tar.gz`; link.click(); window.setTimeout(() => URL.revokeObjectURL(url), 60000);
  } catch (error) { showToast(error.message, 'error-toast', 4200); }
  finally { el.btnDownloadActivity.disabled = false; }
});
el.btnClearActivity.addEventListener('click', () => {
  if (!window.confirm('Удалить историю на странице? Полный журнал AdGuard VPN сохранится. Это действие нельзя отменить.')) return;
  execute('Очистка журнала...', 'Журнал очищен', () => api('activity.clear'), async () => { state.journalEntries = []; state.previewEvents = []; state.previewLoaded = true; state.previewError = false; state.previewRequestId += 1; state.activityOffset = 0; state.activityHasMore = false; renderRecentActions(); renderRecentPreview(); updateActivityLoadMore(); });
});
el.locationsBody.addEventListener('click', (event) => {
  const favorite = event.target.closest('[data-favorite]'); const location = event.target.closest('[data-location]');
  if (favorite) { const key = favorite.dataset.favorite; const exists = state.favorites.has(key); const city = locationLabel(key.split('|').pop()); execute(exists ? `Удаление ${city} из избранного...` : `Добавление ${city} в избранное...`, exists ? `Удалено из избранного: ${city}` : `Добавлено в избранное: ${city}`, () => api(exists ? 'favorites.remove' : 'favorites.add', { location_key:key }), async (data) => { state.favorites = new Set(data.favorites || []); renderLocations(); }); }
  if (location) { state.statusEpoch += 1; const city = locationLabel(location.dataset.location.split('|').pop()); execute(`Подключение к ${city}...`, `Подключено к ${city}`, () => api('vpn.connect.location', { location_key:location.dataset.location }), async (data) => { renderStatus(data.status); if (Array.isArray(data.locations)) { state.locationsEpoch += 1; state.locations = data.locations; renderLocations(); } else renderLocationSelection(); }, syncAfterFailedConnect, { fastComplete:true }); }
});

renderRecentActions(); renderRecentPreview(); updateClearFilterButton(); applyTheme(document.documentElement.dataset.theme); setAppearanceControlsDisabled(true); setAuthRequired(false);
let renderedDay = localDay();
async function syncJournalDate() { const today = localDay(); if (today === renderedDay) return; renderedDay = today; await refreshVisibleActivity(); }
function scheduleMidnightSync() { const now = new Date(); const next = new Date(now); next.setHours(24, 0, 1, 0); window.setTimeout(async () => { await syncJournalDate().catch(() => {}); scheduleMidnightSync(); }, next - now); }
document.addEventListener('visibilitychange', () => {
  if (document.hidden) return;
  syncJournalDate().catch(() => {});
  if (state.updateNotice || pollFailures || state.updateStatus?.result === 'running') pollCliUpdate();
});
refreshRecentPreview().catch((error) => showToast(error.message, 'error-toast', 3200));
(async () => {
  let snapshot;
  try { snapshot = await api('panel.snapshot.get'); loadSnapshot(snapshot); }
  catch (error) {
    showToast(error.message, 'error-toast', 3200);
    try { const appearance = await api('appearance.get'); applyAppearance(appearance.settings); state.appearanceReady = true; setAppearanceControlsDisabled(false); } catch { /* Existing error is already visible. */ }
    api('favorites.list').then((data) => { state.favorites = new Set(data.favorites || []); renderLocations(); }).catch(() => {});
  }
  refreshInitialStatus();
  refreshInitialCachedData('exclusions.mode.get', 'modeEpoch', renderMode);
  refreshInitialCachedData('locations.list', 'locationsEpoch', (data) => { state.locations = Array.isArray(data.locations) ? data.locations : []; renderLocations(); });
  refreshExclusions().catch((error) => showToast(error.message, 'error-toast', 3200));
  scheduleMidnightSync();
  pollCliUpdate();
})();

// Panel releases are independent of CLI updates.
function setupPanelUpdates() {
  const title = q('panelUpdateTitle'), message = q('panelUpdateMessage');
  const install = q('panelInstall'), rollback = q('panelRollback'), check = q('panelCheck');
  const buttons = [install, rollback, check];
  const messages = {
    restored: 'Установка прервана. Рабочая версия панели управления восстановлена.',
    recovery: 'Панель управления ещё не восстановлена. Повторим попытку автоматически.',
    interrupted: 'Обновление панели управления прервано. Повторите попытку.',
    limited: 'GitHub временно ограничил проверку обновлений панели управления.',
    network: 'Не удалось загрузить обновление панели управления. Проверьте доступ к GitHub.',
    metadata: 'Не удалось прочитать сведения об обновлении панели управления на GitHub.',
    no_key: 'Нет ключа для проверки обновления. Переустановите панель управления с компьютера.',
    signature: 'Подпись обновления панели управления не подтверждена. Установка отменена.',
    invalid: 'Эта версия панели управления не подходит для установки. Проверьте обновления.',
    busy: 'Панель управления занята. Повторите позже.',
    failed: 'Не удалось завершить операцию с панелью управления.',
    space: 'Проверьте, достаточно ли места для обновления панели управления и сохранения предыдущей версии.',
    denied: 'Откройте панель управления по IP-адресу роутера на порту 8088.'
  };
  let timer, loading = false;
  let pendingVersion = '', announcedVersion = '';
  const noticeKey = 'adguard-panel.last-announced-version';
  const notice = q('panelNotice');
  function acknowledge(version) {
    announcedVersion = version;
    try { localStorage.setItem(noticeKey, version); } catch { /* Once per page. */ }
  }
  function dismiss() {
    acknowledge(q('panelNoticeVersion').textContent);
    notice.close();
  }
  q('dismissNotice').addEventListener('click', dismiss);
  notice.addEventListener('cancel', event => { event.preventDefault(); dismiss(); });
  q('viewNotice').addEventListener('click', () => {
    dismiss();
    el.btnVersionHistory.click();
  });
  function announceUpdate() {
    const version = pendingVersion;
    if (notice.open) {
      if (version) q('panelNoticeVersion').textContent = version;
      return;
    }
    if (!version || document.hidden || version === announcedVersion) return;
    try {
      if (localStorage.getItem(noticeKey) === version) {
        announcedVersion = version;
        return;
      }
    } catch { /* Storage may be disabled. */ }
    if (!el.versionHistoryModal.classList.contains('hidden')) return acknowledge(version);
    if (document.querySelector('.modal:not(.hidden)') || !el.toast.classList.contains('hidden')) return;
    q('panelNoticeVersion').textContent = version;
    notice.showModal();
  }
  document.addEventListener('visibilitychange', announceUpdate);
  async function refresh(action = 'status', version = '') {
    if (loading) return;
    loading = true;
    clearTimeout(timer);
    buttons.forEach(b => b.disabled = true);
    let delay = 60000, cooldown = 0;
    try {
      const post = action !== 'status';
      const response = await fetch(API_URL + '?panel-' + action, {
        cache: 'no-store', signal: AbortSignal.timeout(12000),
        ...(post ? {method:'POST', headers:{'X-Panel-Update':'1','X-Panel-Version':version}} : {})
      });
      const data = await response.json();
      if (data.error) { message.textContent = messages[data.error] || messages.failed; return; }
      if (data.accepted || data.busy) {
        message.textContent = data.status === "recovery" ? messages.recovery : 'Панель управления обрабатывает запрос…';
        delay = 1800;
        return;
      }
      if (!data.current) throw new Error();
      if (data.current !== PANEL_VERSION) { location.replace(location.pathname + '?v=' + encodeURIComponent(data.current)); return; }
      const latest = data.release?.version;
      const available = latest && latest.localeCompare(PANEL_VERSION, 'en', {numeric:true}) > 0;
      el.btnVersionHistory.classList.toggle('has-update', !!available);
      el.btnVersionHistory.title = available ? 'Доступна версия панели управления ' + latest : 'Версия панели управления и история изменений';
      title.textContent = available ? 'Доступна версия панели управления ' + latest : 'Обновление панели управления';
      q('panelUpdateNotes').textContent = available ? data.release.notes : '';
      message.textContent = messages[data.status] || (data.checked
        ? (available ? 'Проверено ' : 'Новых версий панели управления нет. Проверено ') + new Date(data.checked * 1000).toLocaleString('ru-RU', {
            day:'2-digit', month:'2-digit', year:'numeric', hour:'2-digit', minute:'2-digit', second:'2-digit', hour12:false
          })
        : 'Обновления панели управления ещё не проверялись.');
      cooldown = Number(data.cooldown) * 1000 - Date.now();
      if (cooldown > 0 && cooldown <= 60000) delay = Math.min(delay, cooldown + 250);
      else cooldown = 0;
      if (data.api_reset && ['checked','limited'].includes(data.status)) {
        const time = new Date(Number(data.api_reset) * 1000).toLocaleString('ru-RU');
        message.textContent += (data.status === 'limited' ? ' Следующая проверка ' : ' Обновления проверены на GitHub. Ограничение запросов действует до ') + time + '.';
      }
      q('storageFromUpdate').classList.toggle('hidden', data.status !== 'space');
      install.hidden = !available;
      install.dataset.version = latest || '';
      rollback.hidden = !data.previous;
      rollback.dataset.version = data.previous;
      pendingVersion = available ? latest : '';
      announceUpdate();
      rollback.textContent = 'Вернуть версию панели управления ' + data.previous;
    } catch {
      message.textContent = 'Нет ответа от панели управления. Повторяем запрос…';
      delay = 5000;
    } finally {
      loading = false;
      buttons.forEach(b => b.disabled = delay === 1800);
      if (cooldown > 0) check.disabled = true;
      timer = setTimeout(refresh, delay);
    }
  }
  for (const [button, action] of [[install,'install'], [rollback,'rollback']]) {
    button.addEventListener('click', () => {
      const version = button.dataset.version;
      const question = action === 'install' ? 'Обновить панель управления до версии ' : 'Вернуть версию панели управления ';
      if (confirm(question + version + '? Страница перезагрузится. Версия AdGuard VPN на роутере не изменится.')) refresh(action, version);
    });
  }
  check.addEventListener('click', () => refresh('check'));
  el.btnVersionHistory.addEventListener('click', () => refresh());
  refresh();
}
document.addEventListener('DOMContentLoaded', setupPanelUpdates);
