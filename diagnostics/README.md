# SSH-диагностика

Скрипты в этой папке предназначены для ручного запуска пользователем на роутере через SSH. Это не часть web-панели и не способ удалённого доступа Codex к устройству.

`router-baseline.sh` выполняет только read-only проверки: не меняет конфигурацию, не устанавливает пакеты, не перезапускает службы и не меняет состояние VPN. Он может читать системные сведения, журналы, конфигурационные пути и запускать безопасные команды статуса.

`router-runtime-audit.sh` — следующий read-only этап. Он фиксирует фактические runtime-файлы панели, релевантные настройки `lighttpd` и boot-скрипты. Он не вызывает CGI, подключение/отключение VPN, не меняет режим исключений и не записывает favorites.

`test-cgi-json.ps1` запускается на Windows-компьютере в той же LAN. Он запрашивает только безопасные GET-endpoint'ы, проверяет `Content-Type`, разбирает JSON встроенным PowerShell-парсером и проверяет безопасные error-path'ы. На референсном роутере Entware `wget` завершался segmentation fault при HTTP-запросах, поэтому он не используется для проверки панели.

`apply-vpn-json-escape-fix.sh` — изменяющий скрипт для подтверждённого бага JSON-экранирования. Он предназначен только для версии `vpn.cgi`, зафиксированной runtime-аудитом 2026-08-18: сверяет SHA-256, сохраняет backup в `/opt/var`, синтаксически проверяет кандидат и заменяет только `json_escape()`. Не запускайте его, если SHA не совпал или если не готовы применить изменение.

`cli-contract-audit.sh` фиксирует фактический интерфейс `adguardvpn-cli` для проектирования новой панели. Он запускает только `--help-all`, help-подкоманды, `status`, `list-locations` и чтение текущего exclusion mode. Скрипт не использует текущий CGI и не меняет состояние VPN.

Полный последовательный процесс исследования дополнительных возможностей CLI,
классификация команд и правила обезличивания результатов описаны в
[`v2/CLI_RESEARCH_PROTOCOL.md`](../v2/CLI_RESEARCH_PROTOCOL.md). Результаты
фиксируются только после разбора в
[`v2/CLI_RESEARCH_REGISTER.md`](../v2/CLI_RESEARCH_REGISTER.md). До отдельной
контрольной точки изменяющего опыта этот скрипт остаётся read-only
диагностикой и не заменяет baseline или утверждённый пакет теста.

`backend-runtime-audit.sh` проверяет возможности Entware для нового backend: JSON-сериализацию, timeout, блокировки, временные файлы и доступные пакеты. Он не устанавливает пакеты и не обращается к CLI.

`locations-parser-probe-v2.sh` — короткая read-only диагностика дефекта `locations.list` в Panel v2. Она запускает только `list-locations`, выводит первые шесть строк и результаты трёх вариантов jq-разбора. Она не изменяет VPN, настройки или файлы панели.

`v2-startup-readonly.sh` после установки v2.8.0 пять раз измеряет время файлового ответа `panel.snapshot.get` через локальный CGI. Он не вызывает CLI и не выводит содержимое сохранённого состояния; печатает только HTTP-код, время, размер ответа и наличие файлов кэша. Время появления экрана дополнительно проверяется в браузере.

`v2-snapshot-scheduler-readonly.sh` после установки v2.9.0 проверяет наличие cron-задания и worker, срок следующей сверки и время последнего успешного получения режима и локаций. Он не вызывает CLI, не меняет срок и не выводит содержимое кэша.

## Запуск

Для отправки диагностического `.sh` с Windows используйте `invoke-entware-script.ps1`: он сам выбирает `exe sh` для native CLI Keenetic или прямой `/opt/bin/sh` для BusyBox/Entware SSH. Проверка read-only; при парольном входе возможен второй запрос пароля. Во всех примерах при необходимости замените `RouterHost`, `RouterUser` и `SshPort`.

Передать файл на роутер удобным способом, затем выполнить:

```sh
chmod 700 /tmp/router-baseline.sh
/tmp/router-baseline.sh > /tmp/router-baseline-output.txt 2>&1
cat /tmp/router-baseline-output.txt
```

Создание файлов в `/tmp` нужно только для передачи скрипта и сохранения его вывода; настройки роутера не изменяются. Передайте полный результат в чат. Не добавляйте его в репозиторий без необходимости: системный вывод может содержать локальные адреса и другие технические данные.

Если Codex подготовит другой диагностический файл, его имя и назначение будут явно привязаны к соответствующему этапу roadmap.

## Runtime-аудит

Запустить на роутере:

```sh
chmod 700 /tmp/router-runtime-audit.sh
/tmp/router-runtime-audit.sh > /tmp/router-runtime-audit-output.txt 2>&1
cat /tmp/router-runtime-audit-output.txt
```

Перед передачей вывода в чат проверьте, нет ли в нём нежелательных локальных адресов или других технических данных. Сам файл вывода не нужно добавлять в репозиторий.

## Проверка CGI JSON с Windows

На компьютере в той же локальной сети, из корня проекта:

```powershell
.\diagnostics\test-cgi-json.ps1
```

Если IP или порт изменились:

```powershell
.\diagnostics\test-cgi-json.ps1 -RouterAddress '192.168.7.7' -Port 8088
```

## Исправление JSON-экранирования

После явного решения применить исправление передать скрипт в shell роутера тем же способом, что и runtime-аудит:

```powershell
.\diagnostics\invoke-entware-script.ps1 `
  -ScriptPath .\diagnostics\apply-vpn-json-escape-fix.sh
```

Затем снова запустить `test-cgi-json.ps1`. Путь к backup будет напечатан скриптом. Для rollback использовать только этот напечатанный путь и сначала проверить его существование.

## Аудит контракта AdGuard VPN CLI

Передать скрипт в shell роутера без копирования файла на роутер:

```powershell
.\diagnostics\invoke-entware-script.ps1 `
  -ScriptPath .\diagnostics\cli-contract-audit.sh |
  Tee-Object -FilePath (Join-Path $env:TEMP 'adguardvpn-cli-contract.txt')
```

Передайте полный вывод в чат. Не добавляйте файл результата в репозиторий.

## Возможности среды нового backend

```powershell
.\diagnostics\invoke-entware-script.ps1 `
  -ScriptPath .\diagnostics\backend-runtime-audit.sh |
  Tee-Object -FilePath (Join-Path $env:TEMP 'adguardvpn-backend-runtime.txt')
```

Передайте полный вывод в чат. Это read-only проверка: она не запускает `opkg install` и не меняет VPN.

## Диагностика parser `locations.list` в Panel v2

```powershell
.\diagnostics\invoke-entware-script.ps1 `
  -ScriptPath .\diagnostics\locations-parser-probe-v2.sh |
  Tee-Object -FilePath (Join-Path $env:TEMP 'adguardvpn-locations-parser-v2.txt')
```

Передайте полный вывод в чат. Проверка read-only и не вызывает CGI: она изолирует поведение `jq` и вывод CLI на роутере.

## Проба runner v2

Если read-only API v2 сообщает `CLI_ERROR`, запустить сравнение прямого вызова CLI и вызова через GNU `timeout`:

```powershell
.\diagnostics\invoke-entware-script.ps1 `
  -ScriptPath .\diagnostics\runner-probe.sh
```

Скрипт вызывает только `status` и чтение режима исключений, ничего не меняет.

## Формат `site-exclusions show`

Если синхронизация URL-списков сообщает о нераспознанном формате `show`, передайте точный вывод CLI:

```powershell
.\diagnostics\invoke-entware-script.ps1 `
  -ScriptPath .\diagnostics\exclusions-show-probe.sh
```

Скрипт только читает General и Selective через `site-exclusions show`; он не меняет VPN, списки, настройки или файлы роутера.

После установки Panel v2.4.2 сверить опубликованные источники с фактическими
списками CLI без изменений на роутере:

```sh
/opt/bin/sh /opt/var/adguard-vpn-panel-v2/verify-lists.sh
```

`exclusions-sync-verify-readonly.sh` выводит число записей и `exact_match` для
каждого режима, не печатая домены. Он только скачивает сохранённые URL и читает
списки CLI в том же профиле, что и установленная панель. Штатный скрипт
развёртывания копирует его на роутер и задаёт нужный профиль. Вывод можно
передать в чат; сам результат не нужно сохранять в репозитории.

## Проверка установщика v3

`v3-single-session-readonly.ps1` — необязательная проверка SSH-доступа конкретного роутера без изменения его состояния. Она проверяет открытие Entware shell через native CLI Keenetic или прямой shell, ограничивает число запросов пароля одним и не сохраняет пароль. Результат одного роутера не подтверждает совместимость других.
