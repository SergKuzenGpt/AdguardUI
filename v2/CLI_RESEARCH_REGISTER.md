# Реестр исследования AdGuard VPN CLI

Реестр содержит обезличенные контракты профиля CLI. Полные выводы, большие
списки exclusions, данные учётной записи и архивы остаются вне Git.

## Профиль и источники

| Профиль | Версия CLI | Среда | Дата | Статус |
| --- | --- | --- | --- | --- |
| `reference-v1.7.12` | `v1.7.12` | референсный Keenetic + Entware | 2026-09-01 | активный |

| ID | URL | Область | Статус |
| --- | --- | --- | --- |
| `official-readme` | https://github.com/AdguardTeam/AdGuardVPNCLI/blob/master/README.md | Общая поверхность CLI | справка; контракт подтверждает CLI |
| `official-kb-linux` | https://adguard-vpn.com/kb/adguard-vpn-for-linux/ | Эксплуатация Linux CLI | справка |
| `official-kb-settings-ru` | https://adguard-vpn.com/kb/ru/adguard-vpn-for-linux/settings/ | TUN/SOCKS, DNS, routing | справка |

## Подтверждённая карта help

Все перечисленные `--help-all` завершились с `exit=0`. Верхний уровень:
`login`, `logout`, `list-locations`, `connect`, `disconnect`, `status`,
`license`, `config`, `check-update`, `export-logs`, `update`,
`site-exclusions`; глобальные опции: `-h`/`--help`, `--help-all`,
`-v`/`--version`.

| Ветка | Подтверждённая поверхность |
| --- | --- |
| `connect` | `-l`/`--location`, `-f`/`--fastest`, `-v`/`--verbose`, `--no-fork`, `--ppid-file`, `--pid-file`, `-y`/`--yes`, `-4`/`--ipv4only`, `-6`/`--ipv6only`, `--log-to-file`, `--no-progress`, `--boot`. Без location — последняя локация. |
| `list-locations [count]` | `count` сортируется по ping; `--bash-completion`. |
| `disconnect`, `status`, `license`, `check-update`, `login`, `logout` | Дополнительных рабочих параметров help не выявил. |
| `export-logs` | `-o`/`--output`, `-f`/`--force`. |
| `update` | `-v`/`--verbose`, `-y`/`--yes`, `-n`/`--no`. |
| `config` | `set-mode socks|tun`; `set-dns <upstream|default>`; `set-socks-port <uint>`; `set-socks-host <address> [-u user] [-p password]`; `set-socks-username`; `set-socks-password`; `clear-socks-auth`; `set-change-system-dns on|off`; `set-tun-routing-mode auto|none|script`; `create-route-script`; `set-crash-reporting on|off`; `set-telemetry on|off`; `set-update-channel release|beta|nightly`; `set-protocol auto|http2|quic`; `set-post-quantum on|off`; `set-show-hints on|off`; `set-debug-logging on|off`; `set-show-notifications on|off`; `set-bound-if-override <value|"">`; `show`. |
| `site-exclusions` | `add`, `remove`, `show`, `clear`, `mode`; `add`/`remove` принимают домены, wildcard-домены, IPv4/IPv6, IP с портом и CIDR; `--for-mode general|selective` выбирает список. `mode [general|selective]`; `show` и `clear` также имеют `--for-mode`. |

`*.example.com` совпадает с поддоменами, но не с `example.com`; обычный
домен сопоставляется с `www`, но не с произвольным поддоменом. Внешний SOCKS
host требует username/password согласно help. Значения help не являются
подтверждением фактического поведения команд изменения.

## Read-only наблюдения 2026-09-01

| ID | Команда | VPN / вход | Exit | Обезличенный контракт | Статус |
| --- | --- | --- | --- | --- | --- |
| `E1-001` | `--version` | — / — | 0 | `AdGuard VPN CLI v1.7.12`. | confirmed |
| `E1-002` | `--help-all` и help веток | — / — | 0 | Карта выше полностью раскрыта. | confirmed |
| `E1-003` | `status` | on / yes | 0 | Подключён к `KYIV` в `TUN` на `tun0`; отдельное предупреждение System DNS не сконфигурирован; путь к локальному resolv.conf не хранится в реестре. | confirmed |
| `E1-004` | `config show` | on / yes | 0 | TUN; SOCKS `127.0.0.1:1080`, без username; DNS Default; routing auto; system DNS on; crash/telemetry off; release; protocol/PQ/hints/debug/notifications показывают `Default (…)`; outbound interface не задан. | confirmed |
| `E1-005` | `license` | on / yes | 0 | Авторизация есть, план Premium, до 10 устройств; точная дата подписки не хранится. | confirmed |
| `E1-006` | `check-update` | on / yes | 17 | Текст «latest version» при `exit=17`: это нормальный результат именно этой команды. | confirmed |
| `E1-007` | `site-exclusions mode` | on / yes | 0 | `GENERAL`. | confirmed |
| `E1-008` | `site-exclusions show --for-mode general/selective` | on / yes | 0 | Оба списка большие и непустые; включают домены, wildcard, IPv4/IPv6 и CIDR. | confirmed |
| `E1-009` | `list-locations 10` | on / yes | 0 | Таблица `ISO / COUNTRY / CITY / PING ESTIMATE`, после неё отдельный hint подключения. Ping и состав локаций динамические. | confirmed |

Исторический [`router-baseline-output.txt`](../diagnostics/router-baseline-output.txt)
с Belgrade относится к более раннему runtime-аудиту и не противоречит этому
snapshot: локация и ping динамические. Он не является источником
восстановления.

## Известные правила разбора и границы

| Функция | Подтверждённое правило | Граница |
| --- | --- | --- |
| `status` | `exit=0` совместим с warning; warning — отдельная часть ответа, не ошибка подключения. | Disconnected-формат ещё не проверен в этом исследовании. |
| `check-update` | Успех определяется семантикой команды: «latest version» наблюдался при `exit=17`. | Другие результаты и коды не исследованы. |
| `list-locations` | Парсер отделяет таблицу от заключительного hint; ping не является стабильным значением. | Другие размеры/состояния не исследованы. |
| `config show` | `Default (…)` — отдельное наблюдаемое состояние отображения. | Нельзя считать явный `on`/`off`/`auto` эквивалентом Default без опыта. |
| exclusions | Большие списки обрабатываются построчно; canonical restore source не хранится в Markdown. | Изменение/очистка не тестировались в этом исследовании. |

Не подтверждены `disconnect`, повторный `disconnect`, восстановительный
`connect`, ответы любых `config set-*`, негативные случаи и различия VPN on/off.
Settings UI/API не проектируются до завершения контрактов.

## Текущий checkpoint

```text
HELP COMPLETE → READ-ONLY BASE STATE CAPTURED → /tmp BASELINE NOT YET CREATED
→ NO MUTATING TESTS RUN
```

Перед любым изменяющим опытом пользователь должен отдельно подтвердить
намерение. Тогда первым пакетом будет создание свежего baseline на роутере:

```sh
BASE=/tmp/adguardvpn-cli-baseline
rm -rf "$BASE"
mkdir -p "$BASE"

adguardvpn-cli status > "$BASE/status.txt" 2>&1
adguardvpn-cli config show > "$BASE/config.txt" 2>&1
adguardvpn-cli site-exclusions mode > "$BASE/exclusion-mode.txt" 2>&1
adguardvpn-cli site-exclusions show --for-mode general > "$BASE/general.txt" 2>&1
adguardvpn-cli site-exclusions show --for-mode selective > "$BASE/selective.txt" 2>&1

tar -czf "$BASE/data-directory.tar.gz" \
  /opt/home/admin/.local/share/adguardvpn-cli 2>/dev/null

ls -lh "$BASE"
echo "[exit=$?]"
```

Это **state-changing** пакет: он создаёт и заменяет только временную папку
`/tmp/adguardvpn-cli-baseline`, но не должен менять настройки CLI. Пользователь
возвращает вывод `ls -lh` и `[exit=…]`. Архив data directory — страховка и
эталон; восстановление из него не проверено и не применяется вслепую.

После успешного baseline, при отдельном согласовании, первый опыт:
`disconnect → status → повторный disconnect → status → connect к Kyiv → status`.
Для каждого изменения фиксируются stdout, stderr, exit code, состояние до/после,
повтор операции, rollback и проверка восстановления.

## Продолжение между сессиями

Фраза **«Продолжаем работу»** требует прочитать этот реестр и сообщить
последний checkpoint, подтверждённое и непроверенное. Она не даёт разрешения
выполнять или автоматически выдавать baseline либо иной изменяющий пакет.
