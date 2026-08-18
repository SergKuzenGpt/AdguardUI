const API_URL = '/cgi-bin/vpn.cgi';

const q = (id) => document.getElementById(id);

const countryTranslations = {
  'Ukraine': 'Украина', 'Lithuania': 'Литва', 'Moldova': 'Молдова', 'Estonia': 'Эстония',
  'Poland': 'Польша', 'Sweden': 'Швеция', 'Romania': 'Румыния', 'Czechia': 'Чехия',
  'Denmark': 'Дания', 'Austria': 'Австрия', 'Latvia': 'Латвия', 'Russia': 'Россия',
  'Slovakia': 'Словакия', 'Bulgaria': 'Болгария', 'Croatia': 'Хорватия', 'Germany': 'Германия',
  'Belgium': 'Бельгия', 'Italy': 'Италия', 'Switzerland': 'Швейцария', 'United Kingdom': 'Великобритания',
  'France': 'Франция', 'Netherlands': 'Нидерланды', 'Finland': 'Финляндия', 'Kazakhstan': 'Казахстан',
  'Spain': 'Испания', 'Norway': 'Норвегия', 'Luxembourg': 'Люксембург', 'Ireland': 'Ирландия',
  'Serbia': 'Сербия', 'Egypt': 'Египет', 'Hungary': 'Венгрия', 'Greece': 'Греция',
  'Turkey': 'Турция', 'Portugal': 'Португалия', 'Iceland': 'Исландия', 'Cyprus': 'Кипр',
  'Israel': 'Израиль', 'United States': 'США', 'Canada': 'Канада', 'Nepal': 'Непал',
  'Nigeria': 'Нигерия', 'UAE': 'ОАЭ', 'Mexico': 'Мексика', 'China': 'Китай',
  'South Korea': 'Южная Корея', 'Colombia': 'Колумбия', 'Thailand': 'Таиланд', 'Taiwan': 'Тайвань',
  'Singapore': 'Сингапур', 'Vietnam': 'Вьетнам', 'Cambodia': 'Камбоджа', 'South Africa': 'ЮАР',
  'Philippines': 'Филиппины', 'India': 'Индия', 'Chile': 'Чили', 'Brazil': 'Бразилия',
  'Indonesia': 'Индонезия', 'Argentina': 'Аргентина', 'Japan': 'Япония', 'Hong Kong': 'Гонконг',
  'New Zealand': 'Новая Зеландия', 'Peru': 'Перу', 'Australia': 'Австралия'
};

const cityTranslations = {
  'Vilnius': 'Вильнюс', 'Kyiv': 'Киев', 'Tallinn': 'Таллин', 'Warsaw': 'Варшава',
  'Chișinău': 'Кишинёв', 'Stockholm': 'Стокгольм', 'Copenhagen': 'Копенгаген', 'Bucharest': 'Бухарест',
  'Prague': 'Прага', 'Vienna': 'Вена', 'Riga': 'Рига', 'Moscow (Virtual)': 'Москва (Виртуально)',
  'Bratislava': 'Братислава', 'Sofia': 'София', 'Zagreb': 'Загреб', 'Frankfurt': 'Франкфурт',
  'Brussels': 'Брюссель', 'Milan': 'Милан', 'Zurich': 'Цюрих', 'London': 'Лондон',
  'Paris': 'Париж', 'Amsterdam': 'Амстердам', 'Helsinki': 'Хельсинки', 'Almaty': 'Алматы',
  'Madrid': 'Мадрид', 'Oslo': 'Осло', 'Luxembourg': 'Люксембург', 'Dublin': 'Дублин',
  'Belgrade': 'Белград', 'Cairo': 'Каир', 'Budapest': 'Будапешт', 'Athens': 'Афины',
  'Istanbul': 'Стамбул', 'Lisbon': 'Лиссабон', 'Reykjavik': 'Рейкьявик', 'Nicosia': 'Никосия',
  'Tel Aviv': 'Тель-Авив', 'New York': 'Нью-Йорк', 'Toronto': 'Торонто', 'Kathmandu': 'Катманду',
  'Atlanta': 'Атланта', 'Chicago': 'Чикаго', 'Miami': 'Майами', 'Dallas': 'Даллас',
  'Lagos': 'Лагос', 'Dubai': 'Дубай', 'Denver': 'Денвер', 'Mexico City': 'Мехико',
  'Seattle': 'Сиэтл', 'Phoenix': 'Финикс', 'Montreal': 'Монреаль', 'Los Angeles': 'Лос-Анджелес',
  'Shanghai (Virtual)': 'Шанхай (Виртуально)', 'Seoul': 'Сеул', 'Bogota': 'Богота', 'Bangkok': 'Бангкок',
  'Las Vegas': 'Лас-Вегас', 'Boston': 'Бостон', 'Taipei': 'Тайбэй', 'Singapore': 'Сингапур',
  'Hanoi': 'Ханой', 'Phnom Penh': 'Пномпень', 'Johannesburg': 'Йоханнесбург', 'Manila': 'Манила',
  'Vancouver': 'Ванкувер', 'Mumbai (Virtual)': 'Мумбаи (Виртуально)', 'Santiago': 'Сантьяго',
  'São Paulo': 'Сан-Паулу', 'Jakarta': 'Джакарта', 'Silicon Valley': 'Кремниевая долина',
  'Buenos Aires': 'Буэнос-Айрес', 'Tokyo': 'Токио', 'Hong Kong': 'Гонконг', 'Auckland': 'Окленд',
  'Lima': 'Лима', 'Sydney': 'Сидней', 
  // Новые города
  'Berlin': 'Берлин', 'Astana': 'Астана', 'Marseille': 'Марсель',
  'Palermo': 'Палермо', 'Rome': 'Рим', 'Manchester': 'Манчестер', 'Barcelona': 'Барселона'
};

const countryTranslationsLc = Object.fromEntries(
  Object.entries(countryTranslations).map(([k, v]) => [k.toLowerCase(), v])
);

const cityTranslationsLc = Object.fromEntries(
  Object.entries(cityTranslations).map(([k, v]) => [k.toLowerCase(), v])
);

const state = {
  locations: [], favorites: [], settings: {}, filter: '',
  toastTimer: null, toastHideTimer: null, currentStatus: null,
  currentMode: null, recentActions: []
};

const el = {
  statusBadge: q('statusBadge') || q('statusText'), locationBadge: q('locationBadge'),
  locationRow: q('locationRow'), modeText: q('modeText'), locationsBody: q('locationsBody'),
  recentActions: q('recentActions'), toast: q('toast'), btnRefreshStatus: q('btnRefreshStatus'),
  btnRefreshLocations: q('btnRefreshLocations'), btnConnectLast: q('btnConnectLast'),
  btnFastest: q('btnFastest'), btnDisconnect: q('btnDisconnect'), btnModeGeneral: q('btnModeGeneral'),
  btnModeSelective: q('btnModeSelective'), btnClearFilter: q('btnClearFilter'), filterInput: q('filterInput')
};

function escapeHtml(value) {
  return String(value).replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
}

function escapeAttr(value) {
  return escapeHtml(value).replaceAll("'", '&#39;');
}

function favoriteKey(city) {
  return String(city || '').trim();
}

function translateCountry(value) {
  const key = String(value || '').trim().toLowerCase();
  return countryTranslationsLc[key] || value || '—';
}

function translateCity(value) {
  const key = String(value || '').trim().toLowerCase();
  return cityTranslationsLc[key] || value || '—';
}

function translateLocationLabel(value) {
  const raw = String(value || '').trim();
  if (!raw) return '—';
  return translateCity(raw);
}

function normalizeLocation(value) {
  return String(value || '').trim().toUpperCase();
}

function normalizeLocationForConnect(value) {
  if (!value) return value;
  return String(value).replace(/\s+\(Virtual\)$/i, '');
}

function isFavorite(itemOrCity) {
  const city = typeof itemOrCity === 'string' ? itemOrCity : itemOrCity.city;
  return state.favorites.includes(favoriteKey(city));
}

function updateClearFilterButton() {
  if (!el.btnClearFilter || !el.filterInput) return;
  el.btnClearFilter.classList.toggle('hidden', !String(el.filterInput.value || '').trim());
}

function clearToastTimers() {
  if (state.toastTimer) { clearTimeout(state.toastTimer); state.toastTimer = null; }
  if (state.toastHideTimer) { clearTimeout(state.toastHideTimer); state.toastHideTimer = null; }
}

function hideToast() {
  if (!el.toast) return;
  clearToastTimers();
  el.toast.classList.remove('show');
  state.toastHideTimer = setTimeout(() => {
    el.toast.className = 'toast hidden';
    el.toast.textContent = '';
  }, 220);
}

function showToast(message, type = 'info', duration = 2200) {
  if (!el.toast) return;
  clearToastTimers();
  el.toast.textContent = message || '';
  el.toast.className = `toast ${type}`;
  el.toast.classList.remove('hidden');
  requestAnimationFrame(() => el.toast.classList.add('show'));
  if (duration > 0) state.toastTimer = setTimeout(hideToast, duration);
}

function showLoadingToast(message) { showToast(message || 'Загрузка...', 'loading', 0); }
function showSuccessToast(message) { showToast(message || 'Готово', 'success', 2200); }
function showErrorToast(message) { showToast(message || 'Ошибка', 'error-toast', 3200); }

function formatModeLabel(value) {
  if (!value) return '—';
  const lower = String(value).toLowerCase();
  if (lower === 'general') return 'General';
  if (lower === 'selective') return 'Selective';
  return value;
}

function addRecentAction(message, type = 'info') {
  const now = new Date();
  const time = `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`;
  state.recentActions.unshift({ text: message, time, type });
  state.recentActions = state.recentActions.slice(0, 3);
  renderRecentActions();
}

function renderRecentActions() {
  if (!el.recentActions) return;
  if (!state.recentActions.length) {
    el.recentActions.innerHTML = '<li class="recent-empty">Действий пока нет</li>';
    return;
  }
  el.recentActions.innerHTML = state.recentActions.map(item => `
    <li class="recent-item recent-${escapeAttr(item.type)}">
      <span class="recent-time">${escapeHtml(item.time)}</span>
      <span class="recent-text">${escapeHtml(item.text)}</span>
    </li>`).join('');
}

function setButtonsDisabled(disabled) {
  ['btnRefreshStatus', 'btnRefreshLocations', 'btnConnectLast', 'btnFastest', 'btnDisconnect', 'btnModeGeneral', 'btnModeSelective'].forEach((key) => {
    if (el[key]) el[key].disabled = !!disabled;
  });
  if (el.filterInput) el.filterInput.disabled = !!disabled;
  if (el.btnClearFilter) el.btnClearFilter.disabled = !!disabled;
  const settingsBtn = q('btnSaveSettings');
  if (settingsBtn) settingsBtn.disabled = !!disabled;
}

function updateSmartButtons() {
  const connected = !!(state.currentStatus && state.currentStatus.connected);
  const mode = state.currentMode && state.currentMode.value ? state.currentMode.value : null;
  if (el.btnDisconnect) el.btnDisconnect.disabled = !connected;
  if (el.btnModeGeneral) el.btnModeGeneral.classList.toggle('active-mode', mode === 'general');
  if (el.btnModeSelective) el.btnModeSelective.classList.toggle('active-mode', mode === 'selective');
}

function isCurrentLocation(item) {
  if (!state.currentStatus || !state.currentStatus.connected) return false;
  return normalizeLocation(state.currentStatus.location) === normalizeLocation(item.city);
}

function sortLocationsWithFavorites(items) {
  const favorites = [];
  const others = [];
  items.forEach(item => isFavorite(item) ? favorites.push(item) : others.push(item));
  return favorites.concat(others);
}

async function apiGet(action) {
  const res = await fetch(`${API_URL}?action=${encodeURIComponent(action)}`, { method: 'GET', cache: 'no-store' });
  const data = await res.json();
  if (!data.ok) throw new Error(data.message || 'Ошибка запроса');
  return data;
}

async function apiPost(params) {
  const body = new URLSearchParams(params).toString();
  const res = await fetch(API_URL, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body });
  const data = await res.json();
  if (!data.ok) throw new Error((data.message || 'Ошибка') + (data.error && data.error.details ? `: ${data.error.details}` : ''));
  return data;
}

function renderStatus(status) {
  state.currentStatus = status || null;
  if (!el.statusBadge) return;
  if (!status) {
    el.statusBadge.textContent = '—';
    el.statusBadge.className = 'status-badge status-offline';
    if (el.locationBadge) el.locationBadge.textContent = '—';
    if (el.locationRow) el.locationRow.style.display = 'none';
  } else if (status.connected) {
    el.statusBadge.textContent = 'Подключён';
    el.statusBadge.className = 'status-badge status-online';
    if (el.locationBadge) el.locationBadge.textContent = translateLocationLabel(status.location || '—');
    if (el.locationRow) el.locationRow.style.display = '';
  } else {
    el.statusBadge.textContent = 'Отключён';
    el.statusBadge.className = 'status-badge status-offline';
    if (el.locationBadge) el.locationBadge.textContent = '—';
    if (el.locationRow) el.locationRow.style.display = 'none';
  }
  updateSmartButtons();
}

function renderMode(mode) {
  state.currentMode = mode || null;
  if (el.modeText) el.modeText.textContent = mode && mode.value ? formatModeLabel(mode.value) : '—';
  updateSmartButtons();
}

function filteredLocations() {
  const ordered = sortLocationsWithFavorites(state.locations);
  const qv = state.filter.trim().toLowerCase();
  if (!qv) return ordered;
  return ordered.filter(item => {
    return item.country.toLowerCase().includes(qv) || item.city.toLowerCase().includes(qv) ||
           translateCountry(item.country).toLowerCase().includes(qv) || translateCity(item.city).toLowerCase().includes(qv);
  });
}

function renderLocations() {
  if (!el.locationsBody) return;
  const rows = filteredLocations();
  if (!rows.length) {
    el.locationsBody.innerHTML = '<tr><td colspan="5">Ничего не найдено</td></tr>';
    return;
  }
  let html = '', hadFavorites = false, dividerInserted = false;
  rows.forEach(item => {
    const current = isCurrentLocation(item), favorite = isFavorite(item);
    const locationValue = `${item.city}`;
    if (favorite) hadFavorites = true;
    else if (hadFavorites && !dividerInserted && !state.filter.trim()) {
      html += `<tr class="favorites-divider"><td colspan="5"><div class="favorites-divider-line"></div></td></tr>`;
      dividerInserted = true;
    }
    html += `
      <tr class="${current ? 'current-row' : ''}">
        <td class="col-country" title="${escapeHtml(translateCountry(item.country))}">${escapeHtml(translateCountry(item.country))}</td>
        <td class="col-city" title="${escapeHtml(translateCity(item.city))}">${escapeHtml(translateCity(item.city))}</td>
        <td class="col-ping">${item.ping} ms</td>
        <td class="col-fav"><button class="fav-btn ${favorite ? 'fav-active' : 'fav-idle'}" data-fav-location="${escapeAttr(locationValue)}">${favorite ? '★' : '☆'}</button></td>
        <td class="col-action"><button class="${current ? 'current-btn' : ''}" data-location="${escapeAttr(locationValue)}" ${current ? 'disabled' : ''}>${current ? 'Текущая' : 'Подкл.'}</button></td>
      </tr>`;
  });
  el.locationsBody.innerHTML = html;
  el.locationsBody.querySelectorAll('button[data-location]').forEach(btn => {
    if (!btn.disabled) btn.addEventListener('click', async () => await connectLocation(btn.getAttribute('data-location')));
  });
  el.locationsBody.querySelectorAll('button[data-fav-location]').forEach(btn => {
    btn.addEventListener('click', async () => await toggleFavorite(btn.getAttribute('data-fav-location')));
  });
}

async function toggleFavorite(location) {
  const currentFavorite = isFavorite(location);
  const translated = translateLocationLabel(location);
  showLoadingToast(currentFavorite ? `Удаление ${translated} из избранного...` : `Добавление ${translated} в избранное...`);
  setButtonsDisabled(true);
  try {
    const res = await apiPost({ action: currentFavorite ? 'favorites_remove' : 'favorites_add', location });
    state.favorites = Array.isArray(res.data.favorites) ? res.data.favorites : [];
    renderLocations();
    addRecentAction(currentFavorite ? `Удалено из избранного: ${translated}` : `Добавлено в избранное: ${translated}`, currentFavorite ? 'info' : 'success');
    showSuccessToast(currentFavorite ? `Удалено из избранного: ${translated}` : `Добавлено в избранное: ${translated}`);
  } catch (err) {
    addRecentAction(`Ошибка избранного: ${err.message}`, 'error');
    showErrorToast(err.message);
  } finally { setButtonsDisabled(false); updateSmartButtons(); }
}

async function refreshStatusAndMode() {
  showLoadingToast('Обновление статуса...');
  setButtonsDisabled(true);
  try {
    const [statusRes, modeRes] = await Promise.all([apiGet('status'), apiGet('mode_get')]);
    renderStatus(statusRes.data); renderMode(modeRes.data);
    addRecentAction('Статус и режим обновлены', 'info'); showSuccessToast('Статус и режим обновлены');
  } catch (err) {
    addRecentAction(`Ошибка обновления: ${err.message}`, 'error'); showErrorToast(err.message);
  } finally { setButtonsDisabled(false); updateSmartButtons(); }
}

async function refreshLocationsOnly() {
  showLoadingToast('Обновление списка локаций...');
  setButtonsDisabled(true);
  try {
    const [locationsRes, favoritesRes] = await Promise.all([apiGet('locations_get'), apiGet('favorites_get')]);
    state.locations = Array.isArray(locationsRes.data.locations) ? locationsRes.data.locations : [];
    state.favorites = Array.isArray(favoritesRes.data.favorites) ? favoritesRes.data.favorites : [];
    renderLocations(); addRecentAction('Список локаций обновлён', 'info'); showSuccessToast('Список локаций обновлён');
  } catch (err) {
    addRecentAction(`Ошибка списка: ${err.message}`, 'error'); showErrorToast(err.message);
  } finally { setButtonsDisabled(false); updateSmartButtons(); }
}

async function handleConnectAction(actionName, loadingMsg, successMsgFormatter) {
  showLoadingToast(loadingMsg); setButtonsDisabled(true);
  try {
    const res = await apiPost({ action: actionName });
    renderStatus(res.data.status); renderLocations();
    const translatedLocation = translateLocationLabel(res.data.status.location || 'локации');
    const msg = successMsgFormatter(translatedLocation);
    addRecentAction(msg, 'success'); showSuccessToast(msg);
  } catch (err) {
    addRecentAction(`Ошибка подключения: ${err.message}`, 'error'); showErrorToast(err.message);
  } finally { setButtonsDisabled(false); updateSmartButtons(); }
}

const connectLast = () => handleConnectAction('connect_last', 'Подключение к последней локации...', loc => `Подключено к ${loc}`);
const connectFastest = () => handleConnectAction('connect_fastest', 'Подключение к быстрой локации...', loc => `Подключено к ${loc}`);

async function connectLocation(location) {
  const connectValue = normalizeLocationForConnect(location);
  const translatedLocation = translateLocationLabel(location);
  showLoadingToast(`Подключение к ${translatedLocation}...`); setButtonsDisabled(true);
  try {
    const res = await apiPost({ action: 'connect_location', location: connectValue });
    renderStatus(res.data.status); renderLocations();
    addRecentAction(`Подключено к ${translatedLocation}`, 'success'); showSuccessToast(`Подключено к ${translatedLocation}`);
  } catch (err) {
    addRecentAction(`Ошибка подключения: ${err.message}`, 'error'); showErrorToast(err.message);
  } finally { setButtonsDisabled(false); updateSmartButtons(); }
}

async function disconnectVpn() {
  showLoadingToast('Отключение VPN...'); setButtonsDisabled(true);
  try {
    const res = await apiPost({ action: 'disconnect' });
    renderStatus(res.data.status); renderLocations();
    addRecentAction('VPN отключён', 'success'); showSuccessToast('VPN отключён');
  } catch (err) {
    addRecentAction(`Ошибка отключения: ${err.message}`, 'error'); showErrorToast(err.message);
  } finally { setButtonsDisabled(false); updateSmartButtons(); }
}

async function setMode(mode) {
  showLoadingToast(`Переключение режима на ${mode}...`); setButtonsDisabled(true);
  try {
    const res = await apiPost({ action: 'mode_set', mode });
    renderMode(res.data.mode); addRecentAction(`Режим переключён: ${formatModeLabel(mode)}`, 'success'); showSuccessToast(`Режим переключён: ${formatModeLabel(mode)}`);
  } catch (err) {
    addRecentAction(`Ошибка режима: ${err.message}`, 'error'); showErrorToast(err.message);
  } finally { setButtonsDisabled(false); updateSmartButtons(); }
}

// --- Оформление ---
function getActiveSettingsBranch() {
  const isMobile = window.innerWidth <= 640;
  if (!state.settings || Object.keys(state.settings).length === 0) return {};
  if (state.settings.desktop && state.settings.mobile) {
    return isMobile ? state.settings.mobile : state.settings.desktop;
  }
  return state.settings; 
}

function applyVisualSettings(s) {
  if (!s || s.panelOpacity === undefined) return;
  const root = document.documentElement;
  root.style.setProperty('--panel-opacity', s.panelOpacity);
  root.style.setProperty('--bg-size', s.bgSize + '%');
  root.style.setProperty('--bg-pos-x', s.bgPosX + '%');
  root.style.setProperty('--bg-pos-y', s.bgPosY + '%');

  const rOp = q('rangeOpacity'), rSz = q('rangeBgSize'), rX = q('rangeBgX'), rY = q('rangeBgY');
  if (rOp) rOp.value = s.panelOpacity;
  if (rSz) rSz.value = s.bgSize;
  if (rX) rX.value = s.bgPosX;
  if (rY) rY.value = s.bgPosY;
}

function bindSettingsEvents() {
  ['rangeOpacity', 'rangeBgSize', 'rangeBgX', 'rangeBgY'].forEach(id => {
    const input = q(id);
    if (input) input.addEventListener('input', () => {
      applyVisualSettings({
        panelOpacity: q('rangeOpacity').value, bgSize: q('rangeBgSize').value,
        bgPosX: q('rangeBgX').value, bgPosY: q('rangeBgY').value
      });
    });
  });

  const btnSave = q('btnSaveSettings');
  if (btnSave) {
    btnSave.addEventListener('click', async () => {
      showLoadingToast('Сохранение настроек...'); setButtonsDisabled(true);
      try {
        const isMobile = window.innerWidth <= 640;
        const res = await apiPost({
          action: 'settings_save', device: isMobile ? 'mobile' : 'desktop',
          opacity: q('rangeOpacity').value, bgSize: q('rangeBgSize').value,
          bgPosX: q('rangeBgX').value, bgPosY: q('rangeBgY').value
        });
        state.settings = res.data.settings;
        localStorage.setItem('vpnPanelSettings', JSON.stringify(state.settings));
        addRecentAction('Оформление сохранено', 'success'); showSuccessToast('Настройки сохранены');
      } catch (err) {
        addRecentAction(`Ошибка сохранения: ${err.message}`, 'error'); showErrorToast(err.message);
      } finally { setButtonsDisabled(false); updateSmartButtons(); }
    });
  }

  const uploadFile = async (type, inputId) => {
    const fileInput = q(inputId);
    if (!fileInput || !fileInput.files || fileInput.files.length === 0) return showErrorToast('Выберите файл');
    
    const file = fileInput.files[0];
    
    // --- ПРОВЕРКА РАЗМЕРА ФАЙЛА ---
    const maxBgSize = 2 * 1024 * 1024; // 2 МБ для фона
    const maxFavSize = 100 * 1024;     // 100 КБ для иконки
    
    if (type === 'background' && file.size > maxBgSize) {
      return showErrorToast('Файл слишком большой! Максимум 2 МБ.');
    }
    if (type === 'favicon' && file.size > maxFavSize) {
      return showErrorToast('Иконка слишком большая! Максимум 100 КБ.');
    }
    // -----------------------------

    const reader = new FileReader();
    reader.onload = async (e) => {
      showLoadingToast('Загрузка файла...'); setButtonsDisabled(true);
      try {
        await apiPost({ action: 'image_upload', type: type, data: e.target.result });
        addRecentAction('Фон обновлен', 'success'); showSuccessToast('Файл загружен. Обновляем...');
        setTimeout(() => location.reload(), 1500);
      } catch (err) {
        addRecentAction(`Ошибка загрузки: ${err.message}`, 'error'); showErrorToast(err.message); setButtonsDisabled(false);
      }
    };
    reader.onerror = () => showErrorToast('Ошибка чтения файла');
    reader.readAsDataURL(file);
  };

  const btnPoster = q('btnUploadPoster'); if (btnPoster) btnPoster.addEventListener('click', () => uploadFile('background', 'inputFilePoster'));
  const btnFavicon = q('btnUploadFavicon'); if (btnFavicon) btnFavicon.addEventListener('click', () => uploadFile('favicon', 'inputFileFavicon'));
}

async function loadBootstrap() {
  showLoadingToast('Загрузка данных...'); setButtonsDisabled(true);
  try {
    const res = await apiGet('bootstrap');
    const data = res.data || {};
    renderStatus(data.status || null); renderMode(data.mode || null);
    state.locations = Array.isArray(data.locations) ? data.locations : [];
    state.favorites = Array.isArray(data.favorites) ? data.favorites : [];
    
    state.settings = data.settings || {};
    localStorage.setItem('vpnPanelSettings', JSON.stringify(state.settings));
    applyVisualSettings(getActiveSettingsBranch());

    renderLocations(); hideToast();
  } catch (err) {
    addRecentAction(`Ошибка загрузки: ${err.message}`, 'error'); showErrorToast(err.message);
  } finally { setButtonsDisabled(false); updateSmartButtons(); }
}

function bindEvents() {
  if (el.btnRefreshStatus) el.btnRefreshStatus.addEventListener('click', refreshStatusAndMode);
  if (el.btnRefreshLocations) el.btnRefreshLocations.addEventListener('click', refreshLocationsOnly);
  if (el.btnConnectLast) el.btnConnectLast.addEventListener('click', connectLast);
  if (el.btnFastest) el.btnFastest.addEventListener('click', connectFastest);
  if (el.btnDisconnect) el.btnDisconnect.addEventListener('click', disconnectVpn);
  if (el.btnModeGeneral) el.btnModeGeneral.addEventListener('click', () => setMode('general'));
  if (el.btnModeSelective) el.btnModeSelective.addEventListener('click', () => setMode('selective'));
  if (el.filterInput) el.filterInput.addEventListener('input', () => { state.filter = el.filterInput.value || ''; updateClearFilterButton(); renderLocations(); });
  if (el.btnClearFilter) el.btnClearFilter.addEventListener('click', () => { if (!el.filterInput) return; el.filterInput.value = ''; state.filter = ''; updateClearFilterButton(); renderLocations(); el.filterInput.focus(); });
  bindSettingsEvents();
}

renderRecentActions();
bindEvents();
updateClearFilterButton();
loadBootstrap();
