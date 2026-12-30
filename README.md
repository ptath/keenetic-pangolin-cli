> 🤖 **AI-агентам:** скормите своему агенту файл [`AGENTS.md`](./AGENTS.md) (raw: `https://raw.githubusercontent.com/ptath/keenetic-pangolin-cli/main/AGENTS.md`) — там устройство репозитория, сборка opkg-пакета, ограничения KeeneticOS и правила безопасного обновления. Агент сам разберётся, как собрать пакет, обновить фид и не сломать роутер.

# keenetic-pangolin-cli

Пакет [Pangolin CLI](https://github.com/fosrl/cli) для роутеров **Keenetic / Netcraze** с Entware: готовый opkg-фид, интерактивные менеджеры `pangolin-site` и `pangolin-client` и установщик одной строкой.

Роутер может работать как:

- **site** (встроенный `newt`): вся сеть за роутером доступна другим клиентам Pangolin через ресурсы, настроенные в панели Pangolin;
- **client** (встроенный `olm`): сам роутер получает доступ к ресурсам других сетей Pangolin как machine client.

Пакет ставит бинарник CLI, менеджеры `pangolin-site` / `pangolin-client` и обезличенные шаблоны init-скриптов. Подключения создаются на роутере командами `pangolin-site add` / `pangolin-client add`.

## Поддержка архитектур

| Архитектура Entware | Устройства | Статус |
|---|---|---|
| `aarch64-k3.10` | Keenetic/Netcraze на ARM64 (например, Peak KN-1013) | поддерживается |
| `armv7sf-k3.2` | Keenetic/Netcraze ARMv7 (soft-float) | **экспериментально**: upstream бинарь `linux_arm32` собран под ARMv7 с FPU, на soft-float роутерах возможен `Illegal instruction` |
| `mipsel-k3.4`, `mipssf-k3.4`, `x86-*`, `x64-*` | MIPS/x86 роутеры | **не поддерживается**: Pangolin CLI не собирается под MIPS |

Нужен установленный **Entware** на USB-накопителе (`/opt`) и включённый запуск скриптов OPKG в веб-интерфейсе KeeneticOS.

Для HTTPS-фида (`raw.githubusercontent.com`) `opkg` нужен `wget` с поддержкой TLS. Если на роутере его нет (стандартный busybox `wget` не умеет HTTPS), `install.sh` сам поставит `wget-ssl` и `ca-bundle` из репозитория Entware.

## Быстрая установка

По SSH на роутере (от root):

```sh
curl -fsSL https://raw.githubusercontent.com/ptath/keenetic-pangolin-cli/main/install.sh | sh
```

Или скачать и запустить вручную:

```sh
curl -fsSL https://raw.githubusercontent.com/ptath/keenetic-pangolin-cli/main/install.sh -o /tmp/keenetic-pangolin-install.sh
sh /tmp/keenetic-pangolin-install.sh
```

Что делает `install.sh`:

1. Проверяет, что это Keenetic/Netcraze с Entware, и определяет архитектуру (`aarch64-k3.10` / `armv7sf-k3.2`); на MIPS и остальных сразу отказывается.
2. **Предупреждает о существующем и спрашивает, что делать:**
   - уже есть источник `pangolin` в `/opt/etc/opkg.conf` — оставить / перезаписать / отмена;
   - уже есть `/opt/bin/pangolin` не из пакета — заменить с бэкапом `pangolin.bak` / заменить без бэкапа / выйти;
   - уже есть init-скрипты `/opt/etc/init.d/S99pangolin*` — оставить как есть (пакет/менеджер установятся, мастер не запускается) / остановить и создать новое подключение через мастер (старые файлы останутся на диске) / отмена.
3. Добавляет opkg-фид `src/gz pangolin https://raw.githubusercontent.com/ptath/keenetic-pangolin-cli/gh-pages/<arch>` в `/opt/etc/opkg.conf`.
4. Делает `opkg update`, устанавливает `pangolin-cli` или обновляет его до последней версии из фида.
5. Предлагает выбрать, что настроить: **site** (`pangolin-site add`), **client** (`pangolin-client add`) или пропустить. Мастер спрашивает реквизиты (endpoint, client id, secret), создаёт env-файл (chmod 600) и init-скрипт, предлагает сразу запустить.

Повторный запуск `install.sh` идемпотентен: если подключения (site или client) уже настроены, он только обновит пакет до последней версии.

## Ручная установка (без install.sh)

```sh
# 1. Добавить фид (архитектура: aarch64-k3.10 или armv7sf-k3.2)
echo 'src/gz pangolin https://raw.githubusercontent.com/ptath/keenetic-pangolin-cli/gh-pages/aarch64-k3.10' >> /opt/etc/opkg.conf

# 2. Поставить пакет
opkg update
opkg install pangolin-cli

# 3. Настроить site или client
pangolin-site add              # или: pangolin-client add
```

## pangolin-site

```
pangolin-site add [name]             создать сайт (интерактивно спросит реквизиты)
pangolin-site edit <name>            изменить реквизиты/настройки
pangolin-site remove <name>          остановить и удалить сайт
pangolin-site list                   список сайтов и статусов
pangolin-site start|stop|restart [name]
pangolin-site status [name]
pangolin-site update                 обновить пакет pangolin-cli через opkg
pangolin-site help
```

Мастер `add` спрашивает:

- **имя сайта** — латиница/цифры/`-`/`_` (используется в именах файлов и сервиса: `S99pangolin-<имя>`, `sites/<имя>.env`);
- **Endpoint** Pangolin (например `https://app.pangolin.net` или ваш self-hosted);
- **Client ID** и **Client secret** (секрет вводится без эха);
- использовать ли kernel WireGuard (`-native-main`, по умолчанию `1` — меньше нагрузка на CPU роутера, чем userspace netstack);
- **MTU** (по умолчанию `1280`);
- имя kernel WireGuard-интерфейса (пусто — по умолчанию `pangolin`; задавайте своё, если на одном роутере несколько сайтов).

Сгенерированный init-скрипт `/opt/etc/init.d/S99pangolin-<name>` поддерживает `start | stop | restart | status` и запускается автоматически при загрузке роутера (KeeneticOS выполняет скрипты из `/opt/etc/init.d`, если включён запуск скриптов OPKG).

Пример нескольких сайтов на одном роутере:

```sh
pangolin-site add home      # задать INTERFACE=pangolin-home
pangolin-site add office    # задать INTERFACE=pangolin-office
pangolin-site list
pangolin-site restart home
```

> Как работает доступ к сети: роутер поднимает туннель до Pangolin-сервера как site, а конкретные LAN-хосты/порты клиенты получают через **ресурсы Pangolin** (в панели: private resource → target `192.168.x.x:port`, привязанный к сайту). На самом роутере дополнительно ничего открывать/настраивать не нужно.

## pangolin-client

Клиентское подключение (`pangolin up client`, встроенный `olm`): роутер получает доступ к ресурсам других сетей Pangolin как machine client. Доступны ресурсы, выданные этому клиенту в панели Pangolin.

По желанию клиент может быть **LAN-шлюзом**: тогда ресурсы доступны и устройствам в сети за роутером. На KeeneticOS ядро 4.9 не содержит nftables (встроенный `--subnet-router` у olm не работает), поэтому используется legacy iptables из Entware: `MASQUERADE` трафика LAN в туннельный интерфейс и `ACCEPT` forwarding в обе стороны. Правила добавляются при старте клиента и удаляются при остановке; пакет `iptables` ставится как зависимость `pangolin-cli`.

```
pangolin-client add [name]             создать клиент (интерактивно спросит реквизиты)
pangolin-client edit <name>            изменить реквизиты/настройки
pangolin-client remove <name>          остановить и удалить клиент
pangolin-client switch <name>          остановить текущий client и запустить указанный
                                       (он же выбирается для автозапуска; алиас: use)
pangolin-client list                   список клиентов и статусов (ACT * = активный)
pangolin-client start|stop|restart [name]
pangolin-client status [name]
pangolin-client update                 обновить пакет pangolin-cli через opkg
pangolin-client help
```

Мастер `add` спрашивает:

- **имя клиента** — латиница/цифры/`-`/`_` (файлы: `clients/<имя>.env`, `S99pangolin-client-<имя>`);
- **Endpoint** Pangolin, **Client ID** и **Client secret** (секрет вводится без эха) — реквизиты machine client из панели Pangolin;
- **имя TUN-интерфейса** (`--interface-name`, по умолчанию `pgc-<имя>`, до 15 символов; не может совпадать с `pangolin` — интерфейсом site — или другим подключением);
- **MTU** (по умолчанию `1280`);
- переопределять ли системный DNS (`--override-dns`, по умолчанию `1`; если на Keenetic мешает штатному DNS/ndm — поставьте `0`, тогда клиент не трогает системный резолв);
- добавлять ли `--prefer-local-routes` (по умолчанию `0`; поставьте `1`, если маршруты клиента пересекаются с локальными или site-маршрутами);
- включить ли **LAN-шлюз** (`SUBNET_ROUTER=1`, по умолчанию `0`): устройства в LAN за роутером смогут ходить в ресурсы клиента через iptables NAT/forward.

Init-скрипт `/opt/etc/init.d/S99pangolin-client-<name>` запускает

```sh
pangolin up client --id ... --secret ... --endpoint ... --attach --interface-name pgc-<name> ...
```

и поддерживает `start | stop | restart | status`, автозапуск при загрузке роутера.

**Site и client одновременно:** интерфейсы разные (`pangolin` у site с `-native-main`, `pgc-<name>` у client), pid/env/HOME раздельные, поэтому оба могут работать на одном роутере. При пересечении маршрутов включите клиенту `--prefer-local-routes`.

> **Один активный client на роутер.** Встроенный в Pangolin CLI клиент `olm` использует жёстко заданный unix-сокет `/var/run/olm.sock` и отказывается запускаться вторым экземпляром (`a client is already running`). Поэтому одновременно может работать только один client-профиль (site + один client — можно). Если создать несколько профилей (`pangolin-client add ...`), переключайтесь одной командой:
> ```sh
> pangolin-client switch teplo-test   # остановит текущий client и запустит teplo-test
> pangolin-client switch test         # обратно
> ```
> `switch` (алиас `use`) также запоминает выбранный профиль в `/opt/etc/pangolin/active-client` — именно он будет автоматически запускаться при загрузке роутера (остальные `S99pangolin-client-*` при старте пропускаются с сообщением «профиль не активен»). В `pangolin-client list` активный профиль отмечен `*` в колонке `ACT`. Прямой `pangolin-client start <name>` тоже делает профиль активным (если другой client не запущен). Если ресурсы нескольких сетей доступны в одной организации Pangolin — проще выдать одному machine client доступ к ним всем и держать один профиль.

> **После изменения прав/ресурсов в панели Pangolin** (выдачи клиенту доступа к новому ресурсу/подсети) перезапустите клиент — `pangolin-client restart <name>` или `pangolin-client switch <name>`, чтобы он перечитал конфигурацию с сервера. Без перезапуска новые ресурсы и маршруты через туннель не появятся.

Дополнительные параметры в `clients/<name>.env` (правятся вручную, затем `pangolin-client restart <name>`):

- `TUNNEL_DNS=1` — `--tunnel-dns` (DNS через туннель, требует DNS-сервер как ресурс и `UPSTREAM_DNS`);
- `UPSTREAM_DNS=1.1.1.1,8.8.8.8` — `--upstream-dns`;
- `SUBNET_ROUTER=1` — LAN-шлюз через iptables (см. выше и «Ограничения»). Правила:
  - `iptables -t nat -A POSTROUTING -o <интерфейс> -j MASQUERADE`
  - `iptables -I FORWARD 1 -o <интерфейс> -j ACCEPT`
  - `iptables -I FORWARD 1 -i <интерфейс> -j ACCEPT`
  Они не сохраняются между перезагрузками сами по себе, но init-скрипт клиента пересоздаёт их при каждом старте; при `stop` правила удаляются. KeeneticOS (`ndm`) может пересобирать цепочки iptables при изменении настроек firewall/интерфейсов, поэтому при `SUBNET_ROUTER=1` запускается лёгкий фоновый watchdog (`/opt/etc/pangolin/lan-nat-watch.sh`), который раз в 15 секунд возвращает пропавшие правила. Watchdog ничего не пишет на диск и завершается вместе с клиентом.

## Файлы на роутере

| Путь | Назначение |
|---|---|
| `/opt/bin/pangolin` | бинарь Pangolin CLI (из релизов `fosrl/cli`) |
| `/opt/bin/pangolin-site` | менеджер site-подключений |
| `/opt/bin/pangolin-client` | менеджер client-подключений |
| `/opt/etc/pangolin/templates/S99pangolin.template` | обезличенный шаблон init-скрипта site |
| `/opt/etc/pangolin/templates/S99pangolin-client.template` | обезличенный шаблон init-скрипта client |
| `/opt/etc/pangolin/pangolin.env.example` | пример настроек site (пустые значения) |
| `/opt/etc/pangolin/pangolin-client.env.example` | пример настроек client (пустые значения) |
| `/opt/etc/pangolin/sites/<name>.env` | реквизиты и настройки site, chmod 600 |
| `/opt/etc/pangolin/clients/<name>.env` | реквизиты и настройки client, chmod 600 |
| `/opt/etc/init.d/S99pangolin-<name>` | init-скрипт site |
| `/opt/etc/init.d/S99pangolin-client-<name>` | init-скрипт client |
| `/opt/etc/pangolin/lan-nat-watch.sh`, `wait-net-start.sh` | вспомогательные скрипты LAN-шлюза и ожидания сети при загрузке |
| `/tmp/pangolin-home/<name>/` | runtime HOME экземпляра site CLI (в RAM, не на NAND) |
| `/tmp/pangolin-home-client/<name>/` | runtime HOME экземпляра client CLI (в RAM) |
| `/tmp/pangolin-<name>.pid` | pid-файл site (tmpfs) |
| `/tmp/pangolin-client-<name>.pid` | pid-файл client (tmpfs) |

Демон пишет свой stdout/stderr в `/dev/null`, а runtime-файлы (HOME, pid, конфиг CLI, внутренние логи) размещаются в `/tmp` (tmpfs/RAM), чтобы не изнашивать внутреннюю NAND Keenetic. Для диагностики можно запустить вручную на переднем плане, посмотрев реквизиты в env-файле:

```sh
# site
export HOME=/tmp/pangolin-home/<name>
/opt/bin/pangolin up site --id <id> --secret <secret> --endpoint <endpoint> -native-main

# client
export HOME=/tmp/pangolin-home-client/<name>
/opt/bin/pangolin up client --id <id> --secret <secret> --endpoint <endpoint> --attach --interface-name pgc-<name>
```

## Где хранятся настройки

- Параметры подключения создаются мастерами `pangolin-site add` / `pangolin-client add` и хранятся на роутере в `/opt/etc/pangolin/sites/<name>.env` и `/opt/etc/pangolin/clients/<name>.env` с правами `600` (доступно только root).
- Init-скрипты `/opt/etc/init.d/S99pangolin-<name>` и `/opt/etc/init.d/S99pangolin-client-<name>` генерируются из общих шаблонов и секретов не содержат.
- `Client ID` и `Client secret` передаются бинарю в аргументах командной строки (`pangolin up site ...` / `pangolin up client ...`) — так же, как при штатном запуске Pangolin CLI.
- Пакет `pangolin-cli` не содержит настроек подключений: после установки в системе есть бинарник, менеджеры `pangolin-site` / `pangolin-client` и шаблоны.

## Обновление

Фид собирается автоматически из [релизов fosrl/cli](https://github.com/fosrl/cli/releases) (GitHub Actions: по расписанию, по кнопке и при изменении `packaging/`/`install.sh`).

```sh
pangolin-site update      # или pangolin-client update
# или:
opkg update && opkg upgrade pangolin-cli
```

При обновлении пакета запущенные site- и client-подключения останавливаются и затем перезапускаются с новым бинарём (это делает prerm/postinst). Повторный запуск `install.sh` тоже обновляет пакет до последней версии в фиде. Пользовательские `sites/*.env`, `clients/*.env`, `S99pangolin-<name>`, `S99pangolin-client-<name>` при обновлении не затираются.

Команду `pangolin update` на роутере использовать не нужно: ей требуется `bash`, которого нет в стандартном Entware; обновление делает opkg.

## Удаление

```sh
pangolin-site list
pangolin-site remove <name>     # остановит и удалит site (init/env/home)
pangolin-client list
pangolin-client remove <name>   # остановит и удалит client (init/env/home)
opkg remove pangolin-cli        # удалит бинарь, менеджеры и шаблоны
```

Строку `src/gz pangolin ...` из `/opt/etc/opkg.conf` при необходимости уберите вручную.

## Ограничения

- **site**: роутер отдаёт свою LAN другим клиентам Pangolin через ресурсы панели.
- **client**: сам роутер получает доступ к ресурсам других сетей Pangolin; с `SUBNET_ROUTER=1` — ещё и устройства LAN за роутером (iptables NAT/forward, только IPv4).
- Для LAN в режиме клиента DNS/alias-имена не настраиваются — доступ по IP ресурса (или пропишите DNS/alias вручную в Keenetic).
- Опциональный watchdog сервисов в планах.
- `armv7sf-k3.2` — эксперимент (см. таблицу архитектур).
- Для MIPS-роутеров Keenetic/Netcraze решений нет: upstream не собирает Pangolin CLI под MIPS.

## Для разработчиков

Структура:

```
install.sh                        # bootstrap-установщик (исходник в main, копия кладётся в gh-pages)
packaging/
  opkg-revision                   # ревизия opkg-пакета (версия = <upstream>-<revision>)
  builder/opt/bin/pangolin-site   # менеджер site, ставится в /opt/bin
  builder/opt/bin/pangolin-client # менеджер client, ставится в /opt/bin
  builder/opt/etc/pangolin/...    # шаблоны init и примеры env
  control/                        # postinst / prerm / postrm
  build-ipk.sh                    # сборка ipk
  make-index.sh                   # Packages + Packages.gz
.github/workflows/feed.yml        # сборка фида из релизов fosrl/cli -> gh-pages
```

Локальная сборка пакета:

```sh
VER=0.24.3-$(cat packaging/opkg-revision)
sh packaging/build-ipk.sh aarch64-k3.10 aarch64-3.10 "$VER" \
  dist/pangolin-cli_linux_arm64 feed/aarch64-k3.10
sh packaging/make-index.sh feed/aarch64-k3.10 aarch64-3.10 "$VER" \
  "feed/aarch64-k3.10/pangolin-cli_${VER}_aarch64-3.10.ipk"
```

Фид публикуется в ветку `gh-pages`: каталоги `<arch>/Packages`, `<arch>/Packages.gz`, `<arch>/*.ipk`, плюс `install.sh` и `README.md` в корне. Для opkg фид доступен по адресу `https://raw.githubusercontent.com/ptath/keenetic-pangolin-cli/gh-pages/<arch>`.

## Ссылки

- Pangolin CLI (upstream): https://github.com/fosrl/cli
- Документация Pangolin CLI: https://docs.pangolin.net/manage/clients/platforms/cli
- Документация Pangolin CLI (репозиторий): https://github.com/fosrl/cli/blob/main/docs/pangolin.md
