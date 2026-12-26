# keenetic-pangolin-cli

Пакет [Pangolin CLI](https://github.com/fosrl/cli) для роутеров **Keenetic / Netcraze** с Entware: готовый opkg-фид, интерактивный менеджер `pangolin-site` и установщик одной строкой.

Роутер становится **site**-клиентом Pangolin (встроенный `newt`): вся сеть за роутером доступна другим клиентам Pangolin через ресурсы, настроенные в панели Pangolin.

Пакет ставит бинарник CLI, менеджер `pangolin-site` и обезличенный шаблон init-скрипта. Подключения создаются на роутере командой `pangolin-site add`.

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
   - уже есть init-скрипты `/opt/etc/init.d/S99pangolin*` — оставить как есть (пакет/менеджер установятся, мастер не запускается) / остановить и пройти мастер нового сайта (старые файлы останутся на диске) / отмена.
3. Добавляет opkg-фид `src/gz pangolin https://raw.githubusercontent.com/ptath/keenetic-pangolin-cli/gh-pages/<arch>` в `/opt/etc/opkg.conf`.
4. Делает `opkg update`, устанавливает `pangolin-cli` или обновляет его до последней версии из фида.
5. Запускает интерактивный мастер `pangolin-site add`: спрашивает реквизиты сайта (endpoint, client id, secret), создаёт `/opt/etc/pangolin/sites/<name>.env` (chmod 600) и `/opt/etc/init.d/S99pangolin-<name>`, предлагает сразу запустить.

Повторный запуск `install.sh` идемпотентен: если сайты уже настроены, он только обновит пакет до последней версии.

## Ручная установка (без install.sh)

```sh
# 1. Добавить фид (архитектура: aarch64-k3.10 или armv7sf-k3.2)
echo 'src/gz pangolin https://raw.githubusercontent.com/ptath/keenetic-pangolin-cli/gh-pages/aarch64-k3.10' >> /opt/etc/opkg.conf

# 2. Поставить пакет
opkg update
opkg install pangolin-cli

# 3. Настроить site
pangolin-site add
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

## Файлы на роутере

| Путь | Назначение |
|---|---|
| `/opt/bin/pangolin` | бинарь Pangolin CLI (из релизов `fosrl/cli`) |
| `/opt/bin/pangolin-site` | менеджер сайтов |
| `/opt/etc/pangolin/templates/S99pangolin.template` | обезличенный шаблон init-скрипта |
| `/opt/etc/pangolin/pangolin.env.example` | пример настроек (с пустыми значениями) |
| `/opt/etc/pangolin/sites/<name>.env` | реквизиты и настройки сайта, chmod 600 |
| `/opt/etc/init.d/S99pangolin-<name>` | init-скрипт сайта |
| `/opt/etc/pangolin/home/<name>/` | HOME для экземпляра CLI (конфиг/внутренние логи CLI) |
| `/opt/var/run/pangolin-<name>.pid` | pid-файл |

Демон пишет свой stdout/stderr в `/dev/null` (роутер работает с флеш-накопителя, постоянная запись логов не нужна). Для диагностики можно запустить вручную на переднем плане, посмотрев реквизиты в env-файле:

```sh
export HOME=/opt/etc/pangolin/home/<name>
/opt/bin/pangolin up site --id <id> --secret <secret> --endpoint <endpoint> -native-main
```

## Где хранятся настройки

- Параметры подключения создаются мастером `pangolin-site add` и хранятся на роутере в `/opt/etc/pangolin/sites/<name>.env` с правами `600` (доступно только root).
- Init-скрипт `/opt/etc/init.d/S99pangolin-<name>` генерируется из общего шаблона и секретов не содержит.
- `Client ID` и `Client secret` передаются бинарю в аргументах командной строки (`pangolin up site --id ... --secret ... --endpoint ...`) — так же, как при штатном запуске Pangolin CLI.
- Пакет `pangolin-cli` не содержит настроек подключений: после установки в системе есть бинарник, менеджер `pangolin-site` и шаблоны.

## Обновление

Фид собирается автоматически из [релизов fosrl/cli](https://github.com/fosrl/cli/releases) (GitHub Actions: по расписанию, по кнопке и при изменении `packaging/`/`install.sh`).

```sh
pangolin-site update
# или:
opkg update && opkg upgrade pangolin-cli
```

При обновлении пакета запущенные сайты останавливаются и затем перезапускаются с новым бинарём (это делает prerm/postinst). Повторный запуск `install.sh` тоже обновляет пакет до последней версии в фиде. Пользовательские `sites/*.env` и `S99pangolin-<name>` при обновлении не затираются.

Команду `pangolin update` на роутере использовать не нужно: ей требуется `bash`, которого нет в стандартном Entware; обновление делает opkg.

## Удаление

```sh
pangolin-site list
pangolin-site remove <name>     # остановит и удалит сайт (init/env/home)
opkg remove pangolin-cli        # удалит бинарь, менеджер и шаблон
```

Строку `src/gz pangolin ...` из `/opt/etc/opkg.conf` при необходимости уберите вручную.

## Ограничения

- Пока поддерживается только роль **site**. Роль client и опциональный watchdog в планах.
- `armv7sf-k3.2` — эксперимент (см. таблицу архитектур).
- Для MIPS-роутеров Keenetic/Netcraze решений нет: upstream не собирает Pangolin CLI под MIPS.

## Для разработчиков

Структура:

```
install.sh                        # bootstrap-установщик (исходник в main, копия кладётся в gh-pages)
packaging/
  builder/opt/bin/pangolin-site  # менеджер, ставится в /opt/bin
  builder/opt/etc/pangolin/...   # шаблон init и пример env
  control/                       # postinst / prerm / postrm
  build-ipk.sh                   # сборка ipk
  make-index.sh                  # Packages + Packages.gz
.github/workflows/feed.yml       # сборка фида из релизов fosrl/cli -> gh-pages
```

Локальная сборка пакета:

```sh
sh packaging/build-ipk.sh aarch64-k3.10 aarch64-3.10 0.24.3-1 \
  dist/pangolin-cli_linux_arm64 feed/aarch64-k3.10
sh packaging/make-index.sh feed/aarch64-k3.10 aarch64-3.10 0.24.3-1 \
  feed/aarch64-k3.10/pangolin-cli_0.24.3-1_aarch64-3.10.ipk
```

Фид публикуется в ветку `gh-pages`: каталоги `<arch>/Packages`, `<arch>/Packages.gz`, `<arch>/*.ipk`, плюс `install.sh` и `README.md` в корне. Для opkg фид доступен по адресу `https://raw.githubusercontent.com/ptath/keenetic-pangolin-cli/gh-pages/<arch>`.

## Ссылки

- Pangolin CLI (upstream): https://github.com/fosrl/cli
- Документация Pangolin CLI: https://docs.pangolin.net/manage/clients/platforms/cli
- Документация Pangolin CLI (репозиторий): https://github.com/fosrl/cli/blob/main/docs/pangolin.md
