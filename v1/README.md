# AdGuard VPN Panel v1

v1 — первая рабочая web-панель для `adguardvpn-cli` на Keenetic/Entware. Она использует CGI `/cgi-bin/vpn.cgi` и открывается по адресу:

```text
http://ROUTER_IP:8088/vpn-panel/
```

В этой папке находятся исходники панели, два запускаемых шага и вся документация v1.

```text
v1/
├─ 1-prepare-panel-v1.*  # однократная подготовка нового роутера
├─ 2-deploy-panel-v1.*   # развёртывание/обновление панели
├─ router-shell.ps1       # автоопределение SSH-оболочки
└─ panel/                # CGI и frontend, отправляемые на роутер
```

Скрипты подготовки и deploy автоматически определяют тип SSH-сеанса: native CLI Keenetic с `exe sh` или прямой BusyBox/Entware shell. Поэтому для автоматического запуска вручную переходить в `exec sh` не требуется. Проверка read-only и при парольном входе может вызвать второй запрос пароля.

## Что нужно сделать вручную до первого запуска

1. Подготовить Entware/OPKG на роутере и обеспечить ему доступ в интернет с рабочим DNS.
2. Установить `adguardvpn-cli` и авторизоваться в нём. Типовой порядок для известной Keenetic-конфигурации:

   ```sh
   opkg update
   opkg install curl ca-certificates iptables gpg
   cd /opt
   curl -fsSL https://raw.githubusercontent.com/AdguardTeam/AdGuardVPNCLI/master/scripts/release/install.sh | sh -s -- -v
   ln -s /opt/adguardvpn_cli/adguardvpn-cli /opt/bin/adguardvpn-cli
   adguardvpn-cli login
   ```

   Команда `login` выдаст ссылку. Откройте её в браузере и завершите вход. Этот шаг остаётся ручным, потому что требует подтверждения пользователя.
3. При необходимости настроить маршрутизацию устройств локальной сети через VPN. Это системное правило выполняется вручную и не меняется скриптами панели:

   ```sh
   mkdir -p /opt/etc/ndm/netfilter.d
   cat > /opt/etc/ndm/netfilter.d/001-adguardvpn.sh <<'EOF'
   #!/opt/bin/sh
   for ipt in /opt/sbin/iptables /opt/sbin/ip6tables; do
       [ -x "$ipt" ] || continue
       $ipt -D FORWARD -j ADGUARD_FORWARD 2>/dev/null || true
       $ipt -F ADGUARD_FORWARD 2>/dev/null || true
       $ipt -X ADGUARD_FORWARD 2>/dev/null || true
       $ipt -N ADGUARD_FORWARD
       $ipt -I FORWARD -j ADGUARD_FORWARD
       $ipt -A ADGUARD_FORWARD -i br0 -o tun0 -j ACCEPT
   done
   EOF
   chmod +x /opt/etc/ndm/netfilter.d/001-adguardvpn.sh
   sh /opt/etc/ndm/netfilter.d/001-adguardvpn.sh
   ```

## Порядок запуска панели

### 1. Подготовка нового роутера

Запустите `1-prepare-panel-v1.cmd` двойным щелчком. Он спросит IPv4-адрес роутера, SSH-пользователя и порт.

Первый шаг устанавливает отсутствующие `lighttpd` и `lighttpd-mod-cgi`, создаёт недостающие каталоги, конфиг lighttpd и init-скрипт только при их отсутствии и запускает сервер. Если пакеты уже установлены, `opkg update` не запускается. Если конфиг lighttpd или init-скрипт уже существуют, они не перезаписываются. При существующем конфиге без CGI скрипт остановится и попросит вручную добавить обработчик `.cgi` через `/opt/bin/sh`.

Если первый шаг создал `lighttpd.conf` или init-скрипт, после его завершения откройте native CLI Keenetic (не `exec sh`) и выполните:

```text
system configuration save
```

Это сохраняет новые файлы Entware в постоянной конфигурации роутера. На уже подготовленном роутере команда не нужна.

### 2. Развёртывание и обновление v1

После успешного первого шага — и при каждом обновлении v1 — запустите `2-deploy-panel-v1.cmd`.

PowerShell-вариант:

```powershell
.\2-deploy-panel-v1.ps1 -RouterHost 192.168.1.1 -RouterUser admin -SshPort 1992
```

Второй шаг создаёт архив текущей v1 в `/opt/var/adguard-vpn-panel-v1-backups/` и заменяет только:

- `/opt/share/www/vpn-panel/index.html`;
- `/opt/share/www/vpn-panel/style.css`;
- `/opt/share/www/vpn-panel/app.js`;
- `/opt/share/www/cgi-bin/vpn.cgi`.

Для `adguardvpn-cli` CGI использует профиль выбранного SSH-пользователя: `/opt/root` для `root` и `/opt/home/<user>` для остальных. Поэтому в окне запуска нужно указывать пользователя, под которым была выполнена авторизация CLI.

Второй шаг заменяет v2, если она была опубликована на этом же сайте `/vpn-panel/`; это нормальный способ вернуться на v1. При этом он не трогает состояние v2, `lighttpd.conf`, автозапуск, избранное, настройки оформления, фон или favicon.

## Работа с v1

Панель умеет показывать статус, подключать к последней или быстрой локации, выбирать локацию из списка, отключать VPN, переключать General/Selective, искать и сохранять избранное. Фон и favicon загружаются из блока «Оформление» в самой панели; передавать их через временный HTTP-сервер не нужно.

Режимы исключений:

- **General** — VPN используется для всего, кроме сайтов из списка исключений.
- **Selective** — VPN используется только для сайтов из списка.

Полезные ручные команды в SSH (в native CLI сначала выполните `exec sh`; при прямом BusyBox-входе это не нужно):

```sh
adguardvpn-cli status
adguardvpn-cli list-locations 10
adguardvpn-cli connect
adguardvpn-cli connect -f
adguardvpn-cli connect -l "Tokyo"
adguardvpn-cli disconnect
adguardvpn-cli site-exclusions mode
adguardvpn-cli site-exclusions mode general
adguardvpn-cli site-exclusions mode selective
adguardvpn-cli site-exclusions show
adguardvpn-cli site-exclusions add "example.com"
adguardvpn-cli site-exclusions remove "example.com"
adguardvpn-cli login
adguardvpn-cli logout
```

Если страница не открывается, проверьте `lighttpd`:

```sh
/opt/etc/init.d/S80lighttpd status
```
