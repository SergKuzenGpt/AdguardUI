# Публикация AdguardUI

## Один раз до отправки первого тега

Открытый ключ хранится в [release-public.pem](release-public.pem). Закрытый ключ создан на ПК разработчика и сохранён как %LOCALAPPDATA%\AdguardUI-release-v1.dpapi вне репозитория. Он защищён Windows DPAPI текущего пользователя. Сохраните резервный экземпляр ключа в защищённом хранилище до смены профиля или переустановки Windows. Восстановить закрытый ключ по открытому невозможно.

Настройте правила GitHub для тегов v* и ограничьте создание и изменение тегов доверенными владельцами. Защитите основную ветку и проверяйте изменения workflow. Код, получающий секрет подписи, должен быть доверенным. Создайте секрет Actions **PANEL_SIGNING_KEY** со значением закрытого ключа PEM. Пример для владельца ключа в PowerShell 7 с авторизованным GitHub CLI. Команда передаёт ключ в секрет указанного репозитория через стандартный ввод. Не выводите ключ в терминал, чат или журнал.

~~~powershell
$path = Join-Path $env:LOCALAPPDATA 'AdguardUI-release-v1.dpapi'
$bytes = [Security.Cryptography.ProtectedData]::Unprotect(
  [IO.File]::ReadAllBytes($path), $null,
  [Security.Cryptography.DataProtectionScope]::CurrentUser)
try {
  [Text.Encoding]::ASCII.GetString($bytes) |
    gh secret set PANEL_SIGNING_KEY --repo SergKuzenGpt/AdguardUI
  if ($LASTEXITCODE) { throw 'GitHub secret was not configured' }
} finally {
  [Array]::Clear($bytes, 0, $bytes.Length)
}
~~~

Секрет требуется только GitHub Actions. Публичный репозиторий и роутер получают только открытый ключ. При компрометации ключа остановите публикацию, замените ключ и заново установите доверенный загрузчик через SSH.

## Каждый стабильный выпуск

1. Синхронизируйте VERSION, заголовок и параметры ресурсов в panel/web/index.html, PANEL_VERSION в app.js, первую запись и current_version в version-history.json, CHANGELOG, README и ROADMAP. Описание первой записи попадёт в GitHub Release.
2. Сохраняйте совместимость пользовательских данных и возможность отката. Релиз включает сам загрузчик и скрипт запуска cron. При изменении протокола сначала выпустите переходную версию в старом формате и обеспечьте путь обновления для пропускающих выпуски пользователей. Проверяйте поддержку восстановления из saved до подтверждения установки.
3. После проверки отправьте изменения и создайте тег на проверенном коммите. Например, для первого выпуска выполните из корня репозитория следующие команды.

~~~sh
git tag -a v4.1.0 -m "AdguardUI 4.1.0"
git push origin refs/tags/v4.1.0
~~~

[GitHub Actions](../.github/workflows/release.yml) проверит тесты Windows и совпадение стабильного тега с VERSION, соберёт пакет на Linux, выполнит локальную имитацию обновления и подпишет пакет. Перед публикацией подпись проверяется по открытому ключу репозитория. При отсутствии секрета или ошибке проверок публикация останавливается. Не переиспользуйте опубликованный номер.

В [списке релизов](https://github.com/SergKuzenGpt/AdguardUI/releases) должны появиться установочный ZIP, panel.json, panel.sig и пять архивов verify-*.gz. SHA-256 каждого архива входит в подписанный panel.json. Роутер автоматически скачивает только свой вариант. Для первой установки скачайте AdguardUI-v4.1.0.zip (номер меняется с выпуском), распакуйте и запустите install-panel-v4.cmd. Затем используйте только окно «Версия панели».

Если после отправки тега сборка не появилась, сначала убедитесь, что для этого номера нет активной сборки и публикации. В GitHub Actions откройте Publish AdguardUI, выберите Run workflow на main и укажите существующий тег в поле tag. Обе проверки используют файлы указанного тега. Так опубликован первый выпуск 4.1.0.

## Нативный модуль

Исходный код находится в verifier/main.go. Собранные для Linux исполняемые файлы в verifier/bin используют стандартную библиотеку Go без cgo. Обновляйте их при изменении модуля или обновлении Go. Для сборки запустите в отдельном процессе pwsh -File v4/verifier/build.ps1 с Go в PATH. Текущие файлы собраны Go 1.27.5. Включайте в коммит исходник и все пять архивов вместе. На компьютере пользователя компилятор не нужен. При компрометации ключа или повреждении самой среды Entware может понадобиться аварийное восстановление через SSH.

## Локальная проверка без публикации

Из корня репозитория на Linux с PowerShell 7, jq, OpenSSL, Node.js и стандартными shell-утилитами выполните команды ниже. Тест использует одноразовый ключ и временный каталог. Подключения к роутеру нет.

~~~sh
out=$(mktemp -d)
pwsh -File v4/build-release.ps1 -Tag "v$(cat v4/VERSION)" -OutputDirectory "$out"
sh v4/tests/cleanup-fixtures.sh
sh v4/tests/activity-pagination-fixtures.sh
sh v4/tests/resource-archive-fixtures.sh
sh v4/tests/cli-transaction-fixtures.sh
sh v4/tests/update-status-fixtures.sh
sh v4/tests/panel-update-fixtures.sh "$out/panel.json"
~~~

В Windows для shell-теста нужны Git Bash и переменные WINDOWS_JQ и WINDOWS_VERIFIER с путями Git Bash к jq.exe и тестовой сборке для Windows (go build -trimpath -ldflags "-s -w" -o check.exe v4/verifier/main.go). Обязательные проверки установщика выполняются из v4 командами node tests/installer-fixtures.js, ./tests/installer-build-fixtures.ps1 и ./tests/router-shell-mode-fixtures.ps1.
