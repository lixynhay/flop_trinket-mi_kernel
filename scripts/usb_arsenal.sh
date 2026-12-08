#!/system/bin/sh
# ============================================================================
# FloppyKernel NetHunter — USB Gadget Arsenal
# ============================================================================
# Переключает USB-гаджет телефона между наборами функций через configfs.
#
# Режимы:
#   hid                      только клавиатура (BadUSB)
#   rndis,hid,mass_storage   сеть + клавиатура + флешка (режим по умолчанию)
#   ecm,hid,mass_storage     то же на CDC-ECM (Linux/macOS host)
#   mass_storage             только флешка
#   serial                   последовательный порт (/dev/ttyGS0, gser)
#   acm                      CDC-ACM порт (/dev/ttyGS0)
#
# Команды:
#   usb_arsenal.sh status
#   usb_arsenal.sh on [rndis,hid,mass_storage]
#   usb_arsenal.sh off
#   usb_arsenal.sh img [размер_МБ]
#   usb_arsenal.sh net
#   usb_arsenal.sh persist <режим>     применять режим при каждой загрузке
#   usb_arsenal.sh nopersist
#   usb_arsenal.sh hal <a,b,c>         через штатный HAL (setprop sys.usb.config)
#
# Запускать от root.
# ============================================================================

GADGET=nethunter
STATE=/data/local/tmp/usb_arsenal.state
MODE_FILE=/data/local/tmp/usb_arsenal.mode
TMP=/data/local/tmp
IMG=${USB_IMG:-$TMP/usb_storage.img}
SIZE_MB=${USB_IMG_MB:-512}
LOG=${USB_LOG:-$TMP/usb_arsenal.log}
VID=${USB_VID:-0x0525}
PID=${USB_PID:-0xa4a2}
NET_IP=${USB_NET_IP:-192.168.42.129}
NET_MASK=${USB_NET_MASK:-24}
DHCP_FROM=${USB_DHCP_FROM:-192.168.42.130}
DHCP_TO=${USB_DHCP_TO:-192.168.42.140}

log() {
    msg="[$(date '+%Y-%m-%d %H:%M:%S')] $*"
    echo "$msg" >> "$LOG" 2>/dev/null
    echo "$msg"
}

die() { log "ERROR: $*"; exit 1; }

# DEEP-03 (CWE-59): root writes into /data/local/tmp, which any local user can
# populate. A planted symlink would redirect the write to an arbitrary file, so
# every such path is unlinked first. Uses echo, not log(), to avoid recursion.
drop_symlink() {
    [ -L "$1" ] || return 0
    rm -f "$1" 2>/dev/null
    echo "[usb_arsenal] WARN: removed symlink at $1" >&2
}

drop_symlink "$LOG"

# --- configfs ---------------------------------------------------------------
find_cfg() {
    for c in /config /sys/kernel/config; do
        [ -d "$c/usb_gadget" ] && { echo "$c"; return 0; }
    done
    return 1
}

ensure_cfg_rw() {
    CFG=$(find_cfg)
    if [ -z "${CFG:-}" ]; then
        for c in /config /sys/kernel/config; do
            mkdir -p "$c" 2>/dev/null
            mount -t configfs none "$c" 2>/dev/null
            [ -d "$c/usb_gadget" ] && { CFG="$c"; break; }
        done
    fi
    [ -n "${CFG:-}" ] || die "configfs недоступен (нет /config/usb_gadget)"

    if ! mkdir "$CFG/usb_gadget/.wtest" 2>/dev/null; then
        mount -o remount,rw "$CFG" 2>/dev/null
        mount -o remount,rw "$CFG/usb_gadget" 2>/dev/null
        mkdir "$CFG/usb_gadget/.wtest" 2>/dev/null \
            || die "configfs только для чтения: $CFG"
    fi
    rmdir "$CFG/usb_gadget/.wtest" 2>/dev/null
}

udc_name() {
    for u in /sys/class/udc/*; do
        [ -e "$u" ] || continue
        echo "${u##*/}"
        return 0
    done
    return 1
}

bound_gadget() {
    for g in "$CFG"/usb_gadget/*; do
        [ -f "$g/UDC" ] || continue
        [ -n "$(cat "$g/UDC" 2>/dev/null)" ] && { echo "${g##*/}"; return 0; }
    done
    return 1
}

save_state() {
    prev=$(bound_gadget 2>/dev/null)
    [ "${prev:-}" = "$GADGET" ] && prev=""
    prev_udc=""
    [ -n "${prev:-}" ] && prev_udc=$(cat "$CFG/usb_gadget/$prev/UDC" 2>/dev/null)
    drop_symlink "$STATE"
    (
        umask 077
        {
            echo "prev_gadget=$prev"
            echo "prev_udc=$prev_udc"
        } > "$STATE" 2>/dev/null
    )
    chown root:root "$STATE" 2>/dev/null
    chmod 600 "$STATE" 2>/dev/null
}

# DEEP-03: the state file lives in /data/local/tmp, which any local user can
# write. It is parsed, never sourced, and only accepted when root-owned with
# mode 0600 -- otherwise a planted file would run as root on boot.
read_state() {
    PREV_GADGET=""
    PREV_UDC=""
    [ -f "$STATE" ] || return 0
    [ -L "$STATE" ] && return 0
    [ "$(stat -c '%U:%G' "$STATE" 2>/dev/null)" = "root:root" ] || return 0
    case "$(stat -c '%a' "$STATE" 2>/dev/null)" in
        600|400) ;;
        *) return 0 ;;
    esac
    PREV_GADGET=$(sed -n 's/^prev_gadget=//p' "$STATE" 2>/dev/null | head -1)
    PREV_UDC=$(sed -n 's/^prev_udc=//p' "$STATE" 2>/dev/null | head -1)
    # Both are gadget/UDC names: allow only identifier characters.
    case "$PREV_GADGET" in
        ""|.*|*..*|*[!A-Za-z0-9_.-]*) PREV_GADGET="" ;;
    esac
    case "$PREV_UDC" in
        ""|.*|*..*|*[!A-Za-z0-9_.-]*) PREV_UDC="" ;;
    esac
}

unbind_all() {
    for g in "$CFG"/usb_gadget/*; do
        [ -f "$g/UDC" ] || continue
        [ -n "$(cat "$g/UDC" 2>/dev/null)" ] && echo "" > "$g/UDC" 2>/dev/null
    done
}

# --- функции гаджета --------------------------------------------------------
# Имя каталога функции в configfs для запрошенного пользователем типа.
# ВАЖНО: serial-функция зарегистрирована как "gser" (f_serial.c), а не "serial".
func_dir() {
    case "$1" in
        mass_storage) echo "mass_storage.0" ;;
        rndis)        echo "rndis.0" ;;
        ecm)          echo "ecm.0" ;;
        ecm_subset)   echo "geth.0" ;;
        hid)          echo "hid.0" ;;
        serial)       echo "gser.0" ;;
        gser)         echo "gser.0" ;;
        acm)          echo "acm.0" ;;
        *)            echo "" ;;
    esac
}

netdevs() { ip -o link show 2>/dev/null | awk -F': ' '{print $2}' | cut -d@ -f1 | sort; }

img_bytes() { [ -f "$IMG" ] && stat -c %s "$IMG" 2>/dev/null || echo 0; }

make_img() {
    mb=${1:-$SIZE_MB}
    if [ -s "$IMG" ]; then
        log "образ уже есть: $IMG ($(( $(img_bytes) / 1048576 )) МБ)"
        return 0
    fi
    command -v fallocate >/dev/null 2>&1 && fallocate -l "${mb}M" "$IMG" 2>/dev/null
    if [ ! -s "$IMG" ]; then
        dd if=/dev/zero of="$IMG" bs=1 count=0 seek=$((mb * 1048576)) 2>/dev/null
    fi
    [ -s "$IMG" ] || die "не удалось создать образ $IMG"
    chmod 644 "$IMG" 2>/dev/null
    log "создан образ $IMG (${mb} МБ)"
    for mk in mkfs.vfat mkfs.fat; do
        if command -v "$mk" >/dev/null 2>&1; then
            "$mk" -F 32 -n NETHUNTER "$IMG" >/dev/null 2>&1 \
                && { log "образ отформатирован ($mk, FAT32)"; break; }
        fi
    done
    return 0
}

prepare_mass_storage() {
    f="$1"
    [ -s "$IMG" ] || make_img "$SIZE_MB"
    echo "$IMG" > "$f/lun.0/file"      2>/dev/null || log "WARN: lun.0/file не записался"
    echo 1      > "$f/lun.0/removable" 2>/dev/null
    echo 0      > "$f/lun.0/ro"        2>/dev/null
    log "mass_storage: $IMG -> lun.0"
}

# Boot-keyboard HID report descriptor (63 байта). Без него hid-функция
# отдаёт host'у пустой дескриптор и клавиатура не работает.
setup_hid() {
    d="$1"
    echo 1 > "$d/subclass"      2>/dev/null
    echo 1 > "$d/protocol"      2>/dev/null
    echo 8 > "$d/report_length" 2>/dev/null
    printf '\005\001\011\006\241\001\005\007\031\340\051\347\025\000\045\001\165\001\225\010\201\002\225\001\165\010\201\001\225\005\165\001\005\010\031\001\051\005\221\002\225\001\165\003\221\001\225\006\165\010\025\000\045\145\005\007\031\000\051\145\201\000\300' \
        > "$d/report_desc" 2>/dev/null
    n=$(wc -c < "$d/report_desc" 2>/dev/null | tr -d ' ')
    log "hid: boot keyboard, report_desc=${n:-?} B"
}

build_gadget() {
    want="$1"
    G="$CFG/usb_gadget/$GADGET"

    rm -rf "$G" 2>/dev/null
    mkdir -p "$G" || die "не удалось создать $G"

    echo "$VID"    > "$G/idVendor"  2>/dev/null
    echo "$PID"    > "$G/idProduct" 2>/dev/null
    echo "0x0200"  > "$G/bcdUSB"    2>/dev/null
    echo "0x0100"  > "$G/bcdDevice" 2>/dev/null

    mkdir -p "$G/strings/0x409"
    echo "FloppyKernel"          > "$G/strings/0x409/manufacturer" 2>/dev/null
    echo "NetHunter USB Arsenal" > "$G/strings/0x409/product"      2>/dev/null
    echo "$(date +%s)"           > "$G/strings/0x409/serialnumber" 2>/dev/null

    mkdir -p "$G/configs/c.1/strings/0x409"
    echo "$want" > "$G/configs/c.1/strings/0x409/configuration" 2>/dev/null
    echo 500     > "$G/configs/c.1/MaxPower" 2>/dev/null

    # Порядок функций важен: линкуем строго в порядке из строки режима.
    old_ifs=$IFS
    IFS=','
    for f in $want; do
        IFS=$old_ifs
        d=$(func_dir "$f")
        if [ -z "$d" ]; then
            log "WARN: неизвестная функция '$f', пропускаю"
            IFS=','
            continue
        fi
        if ! mkdir -p "$G/functions/$d" 2>/dev/null; then
            log "WARN: не удалось создать functions/$d"
            IFS=','
            continue
        fi
        case "$f" in
            mass_storage) prepare_mass_storage "$G/functions/$d" ;;
            rndis)        echo "rndis%d" > "$G/functions/$d/ifname" 2>/dev/null ;;
            ecm)          echo "ecm%d"   > "$G/functions/$d/ifname" 2>/dev/null ;;
            ecm_subset)   echo "usb%d"   > "$G/functions/$d/ifname" 2>/dev/null ;;
            hid)          setup_hid "$G/functions/$d" ;;
        esac
        if ln -sf "$G/functions/$d" "$G/configs/c.1/$d" 2>/dev/null; then
            log "function: $d"
        else
            log "WARN: не удалось слинковать $d"
        fi
        IFS=','
    done
    IFS=$old_ifs
}

bind_gadget() {
    udc=$(udc_name) || die "не найден UDC (/sys/class/udc пуст)"
    echo "$udc" > "$CFG/usb_gadget/$GADGET/UDC" \
        || die "не удалось привязать гаджет к $udc"
    log "bound to UDC $udc"
}

# --- сеть -------------------------------------------------------------------
net_setup() {
    before="$TMP/usb_arsenal.netdevs_before"
    after="$TMP/usb_arsenal.netdevs_after"
    [ -f "$before" ] || netdevs > "$before"

    i=0
    nd=""
    while [ $i -lt 25 ]; do
        netdevs > "$after"
        nd=$(comm -13 "$before" "$after" 2>/dev/null \
             | grep -E '^(usb|rndis|ecm)[0-9]+$' | head -1)
        [ -n "$nd" ] && break
        sleep 0.2
        i=$((i + 1))
    done
    if [ -z "$nd" ]; then
        nd=$(netdevs | grep -E '^(usb|rndis|ecm)[0-9]+$' | head -1)
    fi
    [ -n "$nd" ] || { log "WARN: сетевой интерфейс не появился"; return 1; }

    ip link set "$nd" up 2>/dev/null
    ip addr flush dev "$nd" 2>/dev/null
    ip addr add "$NET_IP/$NET_MASK" dev "$nd" 2>/dev/null \
        || log "WARN: не удалось назначить $NET_IP на $nd"
    log "net: $nd up, $NET_IP/$NET_MASK"
    echo "$nd" > "$TMP/usb_arsenal.netdev"

    echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null

    if command -v dnsmasq >/dev/null 2>&1; then
        pkill -f 'dnsmasq.*usb_arsenal' 2>/dev/null
        dnsmasq --interface="$nd" --bind-interfaces --port=0 \
                --dhcp-range="$DHCP_FROM,$DHCP_TO,12h" \
                --dhcp-option=3 --dhcp-option=6 \
                --pid-file="$TMP/usb_arsenal_dnsmasq.pid" \
                >/dev/null 2>&1 && log "net: dnsmasq DHCP на $nd"
    else
        log "net: dnsmasq не найден — назначьте на хосте ${NET_IP%.*}.130/24"
    fi
    return 0
}

# --- команды ----------------------------------------------------------------
cmd_status() {
    ensure_cfg_rw
    g=$(bound_gadget 2>/dev/null)
    echo "configfs : $CFG"
    echo "udc      : $(udc_name 2>/dev/null || echo none)"
    echo "bound    : ${g:-none}"
    if [ -n "${g:-}" ] && [ -d "$CFG/usb_gadget/$g/configs/c.1" ]; then
        echo "functions: $(ls "$CFG/usb_gadget/$g/configs/c.1" 2>/dev/null | tr '\n' ' ')"
    fi
    nd=$(cat "$TMP/usb_arsenal.netdev" 2>/dev/null)
    if [ -n "$nd" ] && ip link show "$nd" >/dev/null 2>&1; then
        echo "netdev   : $nd $(ip -o -4 addr show "$nd" 2>/dev/null | awk '{print $4}')"
    fi
    echo "image    : $IMG ($(( $(img_bytes) / 1048576 )) МБ)"
    echo "persist  : $(cat "$MODE_FILE" 2>/dev/null || echo off)"
}

cmd_on() {
    want=${1:-rndis,hid,mass_storage}
    ensure_cfg_rw
    read_state
    [ -f "$STATE" ] || save_state

    log "=== включение режима: $want ==="
    unbind_all
    netdevs > "$TMP/usb_arsenal.netdevs_before"
    build_gadget "$want"
    bind_gadget
    sleep 1
    case ",$want," in
        *,rndis,*|*,ecm,*|*,ecm_subset,*) net_setup ;;
    esac
    log "=== режим $want активен ==="
}

cmd_off() {
    ensure_cfg_rw
    read_state
    log "=== выключение, возврат штатного гаджета ==="
    unbind_all
    rm -rf "$CFG/usb_gadget/$GADGET" 2>/dev/null
    pkill -f 'dnsmasq.*usb_arsenal' 2>/dev/null
    rm -f "$TMP/usb_arsenal.netdev" "$TMP/usb_arsenal.netdevs_before" \
          "$TMP/usb_arsenal.netdevs_after" 2>/dev/null
    if [ -n "$PREV_GADGET" ] && [ -f "$CFG/usb_gadget/$PREV_GADGET/UDC" ]; then
        echo "${PREV_UDC:-$(udc_name)}" > "$CFG/usb_gadget/$PREV_GADGET/UDC" 2>/dev/null \
            && log "восстановлен $PREV_GADGET" \
            || log "WARN: не удалось восстановить $PREV_GADGET"
    else
        log "штатный гаджет не найден — USB может остаться отключённым до перезагрузки"
    fi
    rm -f "$STATE" 2>/dev/null
}

cmd_hal() {
    want=${1:-rndis,hid,mass_storage}
    command -v setprop >/dev/null 2>&1 || die "setprop недоступен"
    log "HAL-путь: setprop sys.usb.config $want"
    setprop sys.usb.config "$want" 2>/dev/null || die "setprop не удался"
    sleep 1
    nd=$(netdevs | grep -E '^(usb|rndis|ecm)[0-9]+$' | head -1)
    if [ -n "$nd" ]; then
        ip link set "$nd" up 2>/dev/null
        ip addr add "$NET_IP/$NET_MASK" dev "$nd" 2>/dev/null
        log "net: $nd $NET_IP/$NET_MASK"
    fi
    log "sys.usb.config = $(getprop sys.usb.config)"
}

cmd_persist() {
    want=${1:-}
    [ -n "$want" ] || die "укажите режим: persist rndis,hid,mass_storage"
    drop_symlink "$MODE_FILE"
    (
        umask 077
        echo "$want" > "$MODE_FILE"
    ) 2>/dev/null
    chown root:root "$MODE_FILE" 2>/dev/null
    chmod 600 "$MODE_FILE" 2>/dev/null
    log "режим '$want' будет применяться при загрузке"
}

cmd_nopersist() {
    rm -f "$MODE_FILE"
    log "автозапуск отключён"
}

cmd_boot() {
    [ -f "$MODE_FILE" ] || exit 0
    # DEEP-03: the mode file lives in a world-writable directory. Without this
    # check a local user could make root bring up an arbitrary gadget (for
    # example a HID keyboard) on every boot.
    [ -L "$MODE_FILE" ] && exit 0
    [ "$(stat -c '%U:%G' "$MODE_FILE" 2>/dev/null)" = "root:root" ] || exit 0
    case "$(stat -c '%a' "$MODE_FILE" 2>/dev/null)" in
        600|400) ;;
        *) exit 0 ;;
    esac
    want=$(cat "$MODE_FILE" 2>/dev/null)
    [ -n "$want" ] || exit 0
    cmd_on "$want"
}

usage() {
    sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'
}

case "${1:-status}" in
    status)    cmd_status ;;
    on)        cmd_on "${2:-rndis,hid,mass_storage}" ;;
    off)       cmd_off ;;
    img)       ensure_cfg_rw; make_img "${2:-$SIZE_MB}" ;;
    net)       ensure_cfg_rw; net_setup ;;
    persist)   cmd_persist "${2:-}" ;;
    nopersist) cmd_nopersist ;;
    hal)       cmd_hal "${2:-rndis,hid,mass_storage}" ;;
    boot)      cmd_boot ;;
    -h|--help|help) usage ;;
    *)         usage; exit 1 ;;
esac
