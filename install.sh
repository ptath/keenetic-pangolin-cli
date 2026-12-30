#!/bin/sh
# Keenetic/Netcraze Pangolin CLI installer (Entware opkg feed bootstrap).
#
# One-liner:
#   curl -fsSL https://raw.githubusercontent.com/ptath/keenetic-pangolin-cli/main/install.sh | sh
#
# What it does:
#   1. checks Keenetic/Netcraze + Entware + supported architecture (aarch64 / armv7sf)
#   2. warns about existing opkg source / manual binary / existing init scripts
#      and asks what to do with them
#   3. adds the opkg feed to /opt/etc/opkg.conf
#   4. installs or upgrades the pangolin-cli package (binary + pangolin-site + pangolin-client managers)
#   5. runs the "pangolin-site add" or "pangolin-client add" wizard
#
# Idempotent: safe to re-run to update pangolin-cli to the latest version.
#
# Environment overrides (for non-interactive/scripted use are intentionally not
# provided: the script always asks before touching existing installations).

set -u

REPO=ptath/keenetic-pangolin-cli
RAW_BASE=https://raw.githubusercontent.com/ptath/keenetic-pangolin-cli
OPKG_CONF=/opt/etc/opkg.conf
PKG=pangolin-cli
DAEMON=/opt/bin/pangolin
SITE_BIN=/opt/bin/pangolin-site
CLIENT_BIN=/opt/bin/pangolin-client
SITES_DIR=/opt/etc/pangolin/sites
CLIENTS_DIR=/opt/etc/pangolin/clients
INIT_DIR=/opt/etc/init.d

PATH=/opt/sbin:/opt/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH
export PATH

say() { printf '==> %s\n' "$*"; }
warn() { printf 'ВНИМАНИЕ: %s\n' "$*" >&2; }
die() { printf 'ОШИБКА: %s\n' "$*" >&2; exit 1; }

# --- interactive helpers -------------------------------------------------
# When the script is piped into sh (curl | sh), stdin is the script itself,
# so all prompts are read from /dev/tty explicitly.
TTY=""
if [ -r /dev/tty ] && [ -w /dev/tty ]; then TTY=/dev/tty; fi

read_line() {
    if [ -n "$TTY" ]; then
        IFS= read -r _ans < "$TTY" || die "ввод прерван (EOF)"
    else
        IFS= read -r _ans || die "ввод прерван (EOF)"
    fi
}

ask() { # ask VAR "Label" [default]
    _var=$1; _label=$2; _def=${3:-}
    if [ -n "$_def" ]; then
        printf '%s [%s]: ' "$_label" "$_def"
    else
        printf '%s: ' "$_label"
    fi
    read_line
    [ -n "$_ans" ] || _ans=$_def
    eval "$_var=\$_ans"
}

ask_yes() { # ask_yes "Question" [default y|n]
    _def=${2:-y}
    printf '%s ' "$1"
    read_line
    [ -n "$_ans" ] || _ans=$_def
    case "$_ans" in
        [YyДд]*) return 0 ;;
        *) return 1 ;;
    esac
}

choose() { # choose "Prompt" "option 1" "option 2" ...  -> sets CHOICE to the selected number
    _prompt=$1; shift
    {
        printf '\n%s\n' "$_prompt"
        _i=1
        for _opt in "$@"; do
            printf '  %s) %s\n' "$_i" "$_opt"
            _i=$((_i + 1))
        done
        _last=$#
        printf 'Выбор [1-%s, по умолчанию 1]: ' "$_last"
    } >&2
    read_line
    [ -n "$_ans" ] || _ans=1
    case "$_ans" in
        ''|*[!0-9]*) die "неверный выбор: $_ans" ;;
    esac
    if [ "$_ans" -lt 1 ] || [ "$_ans" -gt "$_last" ]; then
        die "неверный выбор: $_ans"
    fi
    CHOICE=$_ans
}

# --- environment checks --------------------------------------------------
[ "$(uname -s)" = "Linux" ] || die "скрипт предназначен для роутера (Keenetic/Netcraze, Linux)"

if [ ! -t 0 ] && [ -z "$TTY" ]; then
    die "нужен интерактивный терминал (SSH). Скачайте скрипт и запустите вручную: sh install.sh"
fi

[ "$(id -u)" = "0" ] || die "запустите от root (например: ssh root@192.168.2.1)"

if [ ! -d "$INIT_DIR" ] || [ ! -f "$OPKG_CONF" ]; then
    die "Entware не установлен (нет $INIT_DIR или $OPKG_CONF). Установите Entware на USB-накопитель и повторите."
fi
command -v opkg >/dev/null 2>&1 || [ -x /opt/bin/opkg ] || die "opkg не найден — проверьте установку Entware"

looks_like_keenetic() {
    if [ -x /usr/sbin/ndm ] || [ -x /usr/bin/ndmc ] || [ -x /bin/ndmc ] || [ -d /etc/ndm ] || [ -d /lib/ndm ]; then
        return 0
    fi
    if ps w 2>/dev/null | grep -qE '(^|[ /])ndm($| )'; then
        return 0
    fi
    if grep -qiE 'keenetic|netcraze' /proc/version 2>/dev/null; then
        return 0
    fi
    return 1
}

if ! looks_like_keenetic; then
    warn "не удалось определить KeeneticOS/NetcrazeOS по признакам системы."
    ask_yes "Продолжить всё равно? [y/N]" "n" || die "установка отменена"
fi

# --- architecture detection ----------------------------------------------
arch=$(uname -m)
case "$arch" in
    aarch64)
        FEED_ARCH=aarch64-k3.10
        ARCH_DESC="ARM64 (aarch64)"
        ;;
    armv7l|armv7*)
        FEED_ARCH=armv7sf-k3.2
        ARCH_DESC="ARMv7 (armv7sf-k3.2, экспериментально)"
        ;;
    mips|mips64|mipsel|mips64el|mips*)
        die "архитектура '$arch' (MIPS) не поддерживается: Pangolin CLI не собирается под MIPS. Нужен Keenetic/Netcraze на ARM (aarch64 или armv7)."
        ;;
    x86_64|i386|i486|i586|i686|riscv64)
        die "архитектура '$arch' не поддерживается: фид только для ARM Keenetic/Netcraze (aarch64-k3.10, armv7sf-k3.2)."
        ;;
    *)
        die "неизвестная архитектура '$arch' — поддерживаются только aarch64-k3.10 и armv7sf-k3.2."
        ;;
esac
say "архитектура: $arch -> $FEED_ARCH ($ARCH_DESC)"
if [ "$FEED_ARCH" = "armv7sf-k3.2" ]; then
    warn "сборка для armv7sf-k3.2 экспериментальная (upstream arm32 бинарь собран под ARMv7 с FPU; на soft-float роутерах возможен 'Illegal instruction')."
fi

feed_url="$RAW_BASE/gh-pages/$FEED_ARCH"

# --- HTTPS-capable wget for opkg ------------------------------------------
# opkg downloads feeds through wget from PATH. On a clean Entware that is the
# busybox wget without HTTPS support, so the raw.githubusercontent.com feed
# cannot be fetched. Install wget-ssl + ca-bundle from the Entware HTTP mirror.
ensure_wget_https() {
    _test_url="$RAW_BASE/gh-pages/$FEED_ARCH/Packages.gz"
    if wget -q -O /dev/null "$_test_url" >/dev/null 2>&1; then
        return 0
    fi
    warn "wget не умеет скачивать HTTPS (нужен opkg для фида); ставлю wget-ssl и ca-bundle из Entware..."
    _attempt=1
    while [ "$_attempt" -le 3 ]; do
        _to_install=""
        for _p in wget-ssl ca-bundle; do
            if ! opkg list-installed 2>/dev/null | awk -v p="$_p" '$1==p {f=1} END {exit !f}'; then
                _to_install="$_to_install $_p"
            fi
        done
        [ -n "$_to_install" ] || break
        if ! opkg install $_to_install; then
            say "обновляю списки пакетов Entware (opkg update)..."
            opkg update || true
        fi
        _attempt=$((_attempt + 1))
    done
    hash -r 2>/dev/null || true
    if wget -q -O /dev/null "$_test_url" >/dev/null 2>&1; then
        say "HTTPS для opkg готов (wget-ssl)"
        return 0
    fi
    die "не удалось включить HTTPS для opkg. Установите вручную 'opkg install wget-ssl ca-bundle' и повторите."
}
ensure_wget_https

# --- detect existing state ------------------------------------------------
say "проверяю существующую установку..."

# Existing opkg source
FEED_LINES=$(grep -nE "^[[:space:]]*src/gz[[:space:]]+pangolin([[:space:]]|$)" "$OPKG_CONF" 2>/dev/null || true)
FEED_ANY=$(grep -nF "$RAW_BASE/gh-pages" "$OPKG_CONF" 2>/dev/null || true)
HAS_FEED=0
if [ -n "$FEED_LINES" ] || [ -n "$FEED_ANY" ]; then HAS_FEED=1; fi

# Existing init scripts (the package does not ship any, so these are user-managed)
INIT_FOUND=""
for _f in "$INIT_DIR"/S99pangolin*; do
    [ -f "$_f" ] || continue
    INIT_FOUND="$INIT_FOUND $_f"
done

# Existing package/binary
PKG_INSTALLED=0
if opkg list-installed 2>/dev/null | awk -v p="$PKG" '$1==p {found=1} END {exit !found}'; then
    PKG_INSTALLED=1
fi
HAS_CONFIGS=0
for _dir in "$SITES_DIR" "$CLIENTS_DIR"; do
    if [ -d "$_dir" ] && [ -n "$(ls -A "$_dir" 2>/dev/null | grep '\.env$' || true)" ]; then
        HAS_CONFIGS=1
    fi
done

# --- decisions before touching anything -----------------------------------
SKIP_WIZARD=0
STOP_OLD_INITS=0
DO_BACKUP=0

if [ -n "$INIT_FOUND" ]; then
    warn "найдены существующие init-скрипты Pangolin:"
    for _f in $INIT_FOUND; do printf '    %s\n' "$_f" >&2; done
    warn "пакет $PKG не ставит и не изменяет init-скрипты; файлы выше будут затронуты только по вашему выбору."
    choose "Что сделать с существующими init-скриптами?" \
        "Оставить как есть: установить/обновить пакет и выйти без мастера" \
        "Остановить их и создать новое подключение через мастер (файлы останутся на диске)" \
        "Отмена (ничего не менять)"
    case "$CHOICE" in
        1) SKIP_WIZARD=1 ;;
        2) STOP_OLD_INITS=1 ;;
        *) say "Отменено"; exit 0 ;;
    esac
fi

if [ "$HAS_CONFIGS" = "1" ]; then
    say "уже настроены подключения Pangolin ($SITES_DIR, $CLIENTS_DIR) — мастер не запускаю, только обновление."
    SKIP_WIZARD=1
fi

if [ -x "$DAEMON" ] && [ "$PKG_INSTALLED" = "0" ]; then
    _v=$("$DAEMON" version 2>/dev/null | grep -o '[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*' | head -1 || true)
    warn "найден бинарник $DAEMON вне пакета (версия: ${_v:-неизвестна})."
    choose "Что сделать с существующим бинарником? (будет заменён на пакетный из фида)" \
        "Заменить пакетным, сохранить копию как ${DAEMON}.bak" \
        "Заменить пакетным без резервной копии" \
        "Выйти, ничего не менять"
    case "$CHOICE" in
        1) DO_BACKUP=1 ;;
        2) DO_BACKUP=0 ;;
        *) say "Отменено"; exit 0 ;;
    esac
fi

if [ "$HAS_FEED" = "1" ]; then
    say "в $OPKG_CONF уже есть источник pangolin:"
    { printf '%s\n' "$FEED_LINES"; [ -n "$FEED_ANY" ] && printf '%s\n' "$FEED_ANY"; } 2>/dev/null | sed '/^$/d; s/^/    /' >&2
    choose "Что сделать с источником opkg?" \
        "Оставить как есть и продолжить" \
        "Перезаписать строки pangolin на $feed_url" \
        "Отмена (ничего не менять)"
    case "$CHOICE" in
        1) ;;
        2)
            _tmp=$(mktemp /tmp/opkg.conf.XXXXXX)
            grep -vE "^[[:space:]]*src/gz[[:space:]]+pangolin([[:space:]]|$)" "$OPKG_CONF" | grep -vF "$RAW_BASE/gh-pages" > "$_tmp" || true
            mv "$_tmp" "$OPKG_CONF"
            printf 'src/gz pangolin %s\n' "$feed_url" >> "$OPKG_CONF"
            say "источник обновлён: src/gz pangolin $feed_url"
            ;;
        *) say "Отменено"; exit 0 ;;
    esac
else
    printf 'src/gz pangolin %s\n' "$feed_url" >> "$OPKG_CONF"
    say "добавлен источник opkg: src/gz pangolin $feed_url"
fi

# --- apply decisions ------------------------------------------------------
if [ "$STOP_OLD_INITS" = "1" ]; then
    for _f in $INIT_FOUND; do
        say "останавливаю $_f..."
        if [ -x "$_f" ]; then
            "$_f" stop || true
        else
            sh "$_f" stop || true
        fi
    done
    warn "старые init-скрипты оставлены на диске: $INIT_FOUND (удалите их вручную, если они больше не нужны)"
fi

if [ -x "$DAEMON" ] && [ "$PKG_INSTALLED" = "0" ]; then
    _bak="$DAEMON.bak"
    if [ "$DO_BACKUP" = "1" ]; then
        if [ -e "$_bak" ]; then _bak="$DAEMON.bak.$(date +%Y%m%d%H%M%S)"; fi
        mv "$DAEMON" "$_bak"
        say "старый бинарник сохранён: $_bak"
    else
        rm -f "$DAEMON"
    fi
fi

# --- install / upgrade via opkg ------------------------------------------
say "opkg update..."
opkg update || die "opkg update завершился с ошибкой (проверьте интернет и $OPKG_CONF)"

avail=$(opkg list "$PKG" 2>/dev/null | awk -v p="$PKG" '$1==p {print $3}' | head -1)
inst=$(opkg list-installed 2>/dev/null | awk -v p="$PKG" '$1==p {print $3}' | head -1)
[ -n "$avail" ] || die "пакет $PKG не найден в фиде $feed_url (проверьте, что фид опубликован и arch=$FEED_ARCH)"

# Self-heal: opkg may have a package registered as installed with no files on disk
# (e.g. a previously broken/partial install). Reinstall such a package from scratch.
_incomplete=0
if [ -n "$inst" ]; then
    if [ ! -x "$SITE_BIN" ] || [ ! -x "$DAEMON" ]; then
        _incomplete=1
    elif [ "$inst" = "$avail" ] && [ ! -x "$CLIENT_BIN" ]; then
        _incomplete=1
    fi
fi
if [ "$_incomplete" = "1" ]; then
    warn "пакет $PKG $inst числится установленным, но файлы отсутствуют — переустанавливаю."
    opkg remove "$PKG" || die "opkg remove завершился с ошибкой"
    inst=""
fi

if [ -z "$inst" ]; then
    say "устанавливаю $PKG $avail..."
    opkg install "$PKG" || die "opkg install завершился с ошибкой"
elif [ "$inst" != "$avail" ]; then
    say "обновляю $PKG: $inst -> $avail..."
    opkg upgrade "$PKG" || die "opkg upgrade завершился с ошибкой"
    if [ "$STOP_OLD_INITS" = "0" ]; then
        for _f in $INIT_FOUND; do
            [ -x "$_f" ] && "$_f" status >/dev/null 2>&1 && "$_f" restart || true
        done
    fi
else
    say "$PKG уже последней версии ($inst)"
fi

[ -x "$SITE_BIN" ] || die "не найден $SITE_BIN — установка пакета прошла не так"
[ -x "$CLIENT_BIN" ] || die "не найден $CLIENT_BIN — установка пакета прошла не так"

if [ "$SKIP_WIZARD" = "1" ]; then
    say "готово. Мастер не запускался."
    say "Управление: pangolin-site help | pangolin-client help"
    exit 0
fi

# --- wizard ---------------------------------------------------------------
choose "Что настроить сейчас?" \
    "Site-подключение (сайт: pangolin-site)" \
    "Client-подключение (клиент: pangolin-client)" \
    "Пропустить"
case "$CHOICE" in
    1)
        if [ -n "$TTY" ]; then "$SITE_BIN" add < "$TTY"; else "$SITE_BIN" add; fi
        ;;
    2)
        if [ -n "$TTY" ]; then "$CLIENT_BIN" add < "$TTY"; else "$CLIENT_BIN" add; fi
        ;;
    *)
        say "Мастер пропущен. Запустить позже: pangolin-site add (site) или pangolin-client add (client)"
        ;;
esac

say "готово."
say "Управление: pangolin-site help | pangolin-client help"
say "Обновление: pangolin-site update или pangolin-client update (или opkg update && opkg upgrade $PKG)"
