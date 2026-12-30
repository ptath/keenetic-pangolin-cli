# AGENTS.md — инструкции для AI-агентов

Публичный репозиторий **keenetic-pangolin-cli**: opkg-пакет с Pangolin CLI и
менеджерами `pangolin-site` / `pangolin-client` для роутеров Keenetic/Netcraze
с Entware. Здесь же — установщик `install.sh` и CI, который собирает `ipk` из
релизов [fosrl/cli](https://github.com/fosrl/cli) и публикует opkg-фид в ветку
`gh-pages` (раздаётся через `raw.githubusercontent.com`).

## TL;DR для агента

- Целевая среда — **KeeneticOS / Netcraze**, Entware на **внутренней NAND**.
  Ничего не писать на NAND в runtime: логи/pid/HOME — в `/tmp` (tmpfs), stdout
  демонов — в `/dev/null`.
- Все shell-скрипты — **POSIX sh / busybox ash**, без bashisms.
- `packaging/opkg-revision` — ревизия пакета; версия = `<версия fosrl/cli>-<ревизия>`
  (например `0.24.3-18`). Меняешь `packaging/**` или `install.sh` — подними ревизию.
- После push в `main` GitHub Actions сам пересобирает `gh-pages`. Raw-кэш
  обновляется до ~5 минут; для проверки на роутере можно временно указать
  raw-URL с commit SHA вместо `gh-pages`.
- **Секреты и личные данные в репозиторий не коммитить никогда** (см. ниже).
- Перед push: `sh -n` на все скрипты + проверка на секреты/личные данные.
- Не запускать на Keenetic команды, читающие `/proc/kallsyms` (kernel oops на 4.9).

## Карта файлов

```
install.sh                              bootstrap-установщик (одной строкой):
                                        проверки, wget-ssl, фид, opkg, мастер
packaging/
  opkg-revision                         ревизия opkg-пакета (одно число)
  build-ipk.sh                          сборка .ipk (legacy gzip-tar, НЕ ar)
  make-index.sh                         генерация Packages + Packages.gz
  control/
    postinst                            regen init-скриптов из шаблонов, restart
                                        запущенных сервисов (marker), active-client
    prerm                               остановка сервисов + запись marker
    postrm                              на upgrade НЕ удаляет marker
  builder/                              то, что кладётся в пакет:
    opt/bin/pangolin-site               менеджер site-подключений
    opt/bin/pangolin-client             менеджер client-подключений (switch/use)
    opt/etc/pangolin/templates/
      S99pangolin.template              init site (newt), @SITE_NAME@
      S99pangolin-client.template       init client (olm), @CLIENT_NAME@,
                                        LAN-NAT, watchdog, active-client, wait-net
    opt/etc/pangolin/lan-nat-watch.sh   watchdog iptables-правил (tmpfs, без логов)
    opt/etc/pangolin/wait-net-start.sh  ожидание default route при загрузке
    opt/etc/pangolin/*.env.example      примеры конфигов (только плейсхолдеры)
.github/workflows/feed.yml              CI: сборка ipk из релизов fosrl/cli -> gh-pages
README.md                               пользовательская документация (русский)
AGENTS.md                               этот файл
```

## Сборка и проверка

Синтаксис:

```sh
for f in install.sh packaging/build-ipk.sh packaging/make-index.sh \
  packaging/control/* packaging/builder/opt/bin/* \
  packaging/builder/opt/etc/pangolin/*.sh \
  packaging/builder/opt/etc/pangolin/templates/*; do
    sh -n "$f" || exit 1
done
```

Локальная сборка пакета с фейковым бинарём (Linux/CI; на macOS GNU ar/tar
могут отличаться, но формат проверяется tar-ом):

```sh
printf '#!/bin/sh\necho fake\n' > /tmp/fake && chmod +x /tmp/fake
VER="0.24.3-$(cat packaging/opkg-revision)"
sh packaging/build-ipk.sh aarch64-k3.10 aarch64-3.10 "$VER" /tmp/fake /tmp/feed/aarch64-k3.10
sh packaging/make-index.sh /tmp/feed/aarch64-k3.10 aarch64-3.10 "$VER" \
  "/tmp/feed/aarch64-k3.10/pangolin-cli_${VER}_aarch64-3.10.ipk"
# внутри .ipk должны быть ./debian-binary, ./data.tar.gz, ./control.tar.gz:
tar -tzf "/tmp/feed/aarch64-k3.10/pangolin-cli_${VER}_aarch64-3.10.ipk"
tar -xzOf "/tmp/feed/aarch64-k3.10/pangolin-cli_${VER}_aarch64-3.10.ipk" ./data.tar.gz | tar -tzf -
```

Релиз: поднять `packaging/opkg-revision`, закоммитить в `main`, запушить.
Workflow `.github/workflows/feed.yml` (push/schedule/workflow_dispatch) соберёт
`aarch64-k3.10` и `armv7sf-k3.2`, обновит `gh-pages`. Фид:
`https://raw.githubusercontent.com/ptath/keenetic-pangolin-cli/gh-pages/<arch>/Packages.gz`.
GitHub API в workflow вызывается с `GITHUB_TOKEN` (иначе rate limit 403 на
shared runners).

## Ограничения KeeneticOS (важно!)

- **ipk-формат**: Entware opkg понимает legacy ipkg — gzip-tar с
  `./debian-binary`, `./data.tar.gz`, `./control.tar.gz`. Обычный `ar`-архив
  opkg молча устанавливает без файлов. Контроль: `file` показывает gzip.
- **BusyBox sh/ash**:
  - нет bash; `ps` без `-o`; busybox `start-stop-daemon` без `-R`;
  - `start-stop-daemon -S -b -m -p PIDFILE -x /bin/sh -- -c '...' args`
    НЕ передаёт args в `sh -c` (проверено: `$1..` пустые). Использовать файлы-
    хелперы: `-x /bin/sh -- /opt/etc/pangolin/script.sh args`;
  - Keenetic запускает OPKG-скрипты через `/opt/etc/init.d/rc.unslung`, который
    **source-ит** `S*` (`. $i start`): `$0` внутри не равен имени скрипта.
    Поэтому имя инстанса подставляется в шаблон при генерации (`sed s/@SITE_NAME@/.../`
    или `@CLIENT_NAME@`). Не делай `exit` в ветке, которая может выполниться при
    source (иначе оборвётся весь `rc.unslung`).
- **Не блокировать загрузку**: `rc.unslung` запускается на этапе boot; если
  скрипт спит дольше ~30 сек, аппаратный watchdog (`mt_wdt`, 30 сек) перезагрузит
  роутер. Ожидание сети для client сделано через отдельный detached helper
  (`wait-net-start.sh` через `start-stop-daemon -b`), а не синхронным sleep.
- **PATH**: на Keenetic в `/opt/usr/bin` лежит busybox `wget` без HTTPS, а
  HTTPS-`wget-ssl` — в `/opt/bin/wget`. Поэтому в скриптах/шаблонах:
  `PATH=/opt/sbin:/opt/bin:/opt/usr/sbin:/opt/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin`.
  `install.sh` при необходимости ставит `wget-ssl` и `ca-bundle`.
- **NAND**: Entware на внутренней NAND. Runtime-файлы (`HOME` CLI, pid-файлы,
  wait/nat pid) — в `/tmp` (tmpfs); stdout демонов > `/dev/null`; watchdog
  ничего не пишет на диск; pid-файлы создаются только при старте/остановке.
  Пакетные конфиги (`sites/`, `clients/`) и шаблоны — на NAND (редко меняются).
- **Kernel 4.9-ndm-6 (Keenetic)**: нет nf_tables (`nf_tables.ko`/`nft_*` нет) →
  флаг `olm --subnet-router` не работает. LAN-шлюз реализован через legacy
  iptables (`MASQUERADE` в tunnel interface + `FORWARD ACCEPT` в обе стороны) и
  watchdog `lan-nat-watch.sh`, т.к. `ndm` может пересобирать/чистить `FORWARD`.
  `ip_forward=1` уже включён. `iptables` ставится как зависимость пакета.
- **Не читать `/proc/kallsyms`** на этом ядре: был kernel oops в
  `module_get_kallsym` → watchdog → перезагрузка.
- **`pangolin update`** не работает (требует bash); обновление — только opkg.
- **Имена интерфейсов** ≤ 15 символов (IFNAMSIZ), валидируются; site использует
  kernel WG `pangolin` (или свой `-interface-main`), client — `--interface-name pgc-<name>`;
  два клиента с одинаковым интерфейсом/именем не допускаются.
- **Один активный `pangolin up client` на хост**: `olm` использует жёстко
  заданный `/var/run/olm.sock` и отказывается стартовать вторым экземпляром.
  Несколько `up site` (newt) — можно. Профиль активного client хранится в
  `/opt/etc/pangolin/active-client`; `pangolin-client switch <name>` (алиас `use`)
  останавливает текущий client, запускает указанный и сохраняет его для
  автозапуска. Init-скрипты неактивных client-профилей при старте пропускаются
  (без `exit`!). После изменения прав/ресурсов в панели Pangolin клиент нужно
  перезапустить (`restart`/`switch`).
- **upgrade-логика opkg**: при upgrade opkg вызывает старый `prerm` (пишет
  `/tmp/pangolin-cli.running` — список запущенных `S99pangolin-*` — и
  останавливает их), затем старый `postrm` **с аргументом `upgrade`** (не должен
  удалять marker!), затем новый `postinst`: регенерирует init-скрипты из
  текущих шаблонов, мигрирует `active-client` (если файла ещё нет), запускает
  сервисы из marker. Сервисы должны быть остановлены в `prerm` до замены
  бинаря; не полагаться на то, что `postinst` всегда вызывается при install.
- **Обновление конфигов**: пользовательские `sites/*.env`, `clients/*.env` и
  сгенерированные init-скрипты не удалять/не затирать (init-скрипты можно
  регенерировать из шаблонов, env — нет).

## Менеджеры

- `pangolin-site`: site-подключения (`up site`, newt): `add/edit/remove/list/start/stop/restart/status/update`.
  Env: `/opt/etc/pangolin/sites/<name>.env` (600), init `S99pangolin-<name>`.
- `pangolin-client`: client-подключения (`up client`, olm): те же команды +
  `switch|use <name>` (выбор активного профиля). Env:
  `/opt/etc/pangolin/clients/<name>.env` (600), init `S99pangolin-client-<name>`.
  Параметры env: endpoint, id, secret, MTU, INTERFACE, OVERRIDE_DNS,
  PREFER_LOCAL_ROUTES, TUNNEL_DNS, UPSTREAM_DNS, SUBNET_ROUTER.
- Оба менеджера ставят `PATH` с `/opt/bin` раньше `/opt/usr/bin`.

## Тестирование на роутере (общая процедура)

Живой роутер — только с разрешения пользователя; реквизиты (SSH-пароль/ключи,
client id/secret, адреса его сетей) **не коммитить и не вставлять в файлы репо**.

1. Доступ по SSH (порт/адрес/пароль спросить у пользователя, не хардкодить).
2. Убедиться, что установлена ожидаемая версия:
   `opkg list-installed | grep pangolin-cli`.
3. Для проверки обновления без ожидания raw-кэша можно временно добавить в
   `/opt/etc/opkg.conf` строку `src/gz pangolintest https://raw.githubusercontent.com/ptath/keenetic-pangolin-cli/<sha-gh-pages>/<arch>`,
   сделать `opkg update && opkg upgrade pangolin-cli`, затем удалить временную
   строку. (Не оставлять временный источник в конфиге.)
4. Проверки:
   - `pangolin-site status`, `pangolin-client list/status`;
   - `ip addr show <iface>`, `ip route`, `ip route get <test-ip>`;
   - `iptables -S FORWARD | grep <iface>`, `iptables -t nat -S POSTROUTING | grep <iface>`;
   - `ps w | grep '/opt/bin/pangolin'` (осторожно: длинные cmdline busybox ps может обрезать);
   - watchdog: удалить `FORWARD` правила и через ~15–18 сек убедиться, что вернулись.
5. Перезагрузка роутера — только предупредив пользователя (обрыв сети ~30–60 сек).
   После ребута проверить, что активный client и site поднялись сами, правила и
   watchdog на месте.
6. Если что-то падает — временный отладочный запуск только в RAM (`/tmp`), не
   создавать постоянных логов на NAND; после отладки удалить временные файлы.

## Правила безопасности (обязательно)

- Репозиторий **публичный**. Запрещено коммитить: пароли, SSH-ключи, client
  id/secret, реальные endpoint'ы/домены пользователей, приватные IP/имена сетей,
  токены, `.env`-файлы с реальными значениями.
- В примерах env — только пустые значения/плейсхолдеры.
- Перед push проверь `git diff` и поиск по репозиторию (включая новую строку в
  истории) на секреты/личные данные. При сомнении — не коммить.
- Не логировать секреты в stdout/файлы; в отладочных логах маскировать.

## Стиль

- Пользовательские тексты/сообщения и README — на русском; код и комментарии —
  как в окружающих файлах (смесь русского/английского допустима).
- Менять поведение минимально и обратно совместимо для уже установленных
  роутеров; проверять `sh -n`; обновлять README/AGENTS.md при изменении
  поведения или ограничений.
