# Тестирование

Проверки, которые можно выполнить на устройстве. Все команды — от root
(`su -c '...'`).

> **Сборка blind.** Ядро не запускалось на железе при выпуске. Всё ниже —
> процедура проверки, а не отчёт о пройденных тестах. Если что-то не совпало с
> ожидаемым — приложите `dmesg`, см. последний раздел.

---

## 0. Быстрая проверка после установки

Минимальный набор: пять команд, покрывают все подсистемы.

| Что | Команда | Ожидаемо |
|---|---|---|
| Ядро | `uname -r` | `4.14.357` |
| Wi-Fi драйвер | `grep "^wlan " /proc/modules` | строка есть |
| Файловые системы | `cat /proc/filesystems \| grep -E 'erofs\|squashfs'` | обе строки (v14+) |
| Root | `su -c id` | `uid=0` |
| USB-гаджет | `usb_arsenal.sh status` | `mode: ...` без ошибок |

Если `erofs` или `squashfs` отсутствуют — установлено ядро v13 или старше;
EROFS/SquashFS появились только в v14.

---

## 1. Предварительные условия

| Требование | Проверка |
|---|---|
| Ядро v14 или новее | `uname -r` → `4.14.357` |
| Root (KernelSU Next или Magisk) | `su -c id` → `uid=0` |
| Модуль `wlan` загружен | `grep "^wlan " /proc/modules` |
| Резервная копия `boot` и `dtbo` | TWRP/OrangeFox → Backup |

Проверка драйвера:

```sh
su -c 'grep -c " hdd_" /proc/kallsyms'
su -c 'cat /sys/module/wlan/parameters/con_mode'
```

Ожидаемо: число больше 0, затем `0` (станция).

Если `con_mode` отсутствует — `wlan.ko` не загружен, monitor mode недоступен.
Диагностика: `su -c 'dmesg | grep -iE "wlan|icnss"'`.

---

## 2. Monitor mode

### 2.1 Два пути

| | Загрузочный (`con_mode`) | Live (`change_iface`) |
|---|---|---|
| Как | `enable_monitor.sh persist on` + перезагрузка | `iw dev wlan0 set type monitor` |
| Когда применяется | до старта Android Wi-Fi | в любой момент, интерфейс может быть поднят |
| Что происходит с чипом | полный teardown/rebuild драйвера | только пересоздание vdev, чип не перезапускается |
| Риск | при запущенном Wi-Fi роняет прошивку | ниже, но экспериментально |
| Версия | с v9 | с v12 |

Оба пути ставят `iface type: 803` (`ARPHRD_IEEE80211_RADIOTAP`).

### 2.2 Загрузочный путь

Запись `con_mode=4` — не флаг, а синхронный teardown/rebuild драйвера. При
работающем Android Wi-Fi это роняет прошивку, поэтому режим применяется только
на загрузке, до старта `WifiService`.

```sh
su -c 'enable_monitor.sh persist on'
su -c 'cat /data/local/tmp/monitor_mode.enabled'   # → 4
su -c 'reboot'
su -c 'enable_monitor.sh status'
```

Ожидаемый вывод:

```
driver    : qcacld-3.0 (wlan) present
con_mode  : 4
interface : wlan0 present
iface type: 803 (monitor/radiotap)
persist   : 4
```

Режим применяет `post-fs-data.sh` до инициализации Android Wi-Fi.

### 2.3 Live-переключение (v12+)

Драйвер принимает смену типа интерфейса через cfg80211; поддерживаются
`STATION`, `ADHOC`, `P2P_CLIENT`, `P2P_GO`, `AP`, `MONITOR`.

```sh
su -c 'ip link set wlan0 down'
su -c 'iw dev wlan0 set type monitor'
su -c 'ip link set wlan0 up'
su -c 'iw dev wlan0 info'
```

Обратно в станцию:

```sh
su -c 'ip link set wlan0 down'
su -c 'iw dev wlan0 set type managed'
su -c 'ip link set wlan0 up'
```

Признак того, что сработал live-путь, а не перезапуск чипа — в `dmesg`:

```sh
su -c 'dmesg | grep -i "Acquire wakelock for monitor mode"'
```

Если строки нет и Wi-Fi пропал — сработал другой путь или откат; см. раздел 9.

> `enable_monitor.sh on --live` — отдельная опция того же скрипта. Она меняет
> `con_mode` вживую, а не тип интерфейса, и по наблюдениям на WCN3990 менее
> половины попыток проходят без краха прошивки. Для live-переключения
> предпочтителен `iw ... set type monitor`.

### 2.4 Проверка приёма

Драйвер может сообщать `type monitor`, не отдавая кадры. Проверка счётчиком:

```sh
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
sleep 10
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
```

Счётчик должен расти (beacon-кадры соседних сетей). Альтернатива:

```sh
su -c 'ip link set wlan0 up'
su -c 'tcpdump -i wlan0 -c 20 -e'
```

### 2.5 Канал

```sh
su -c 'iw dev wlan0 set channel 6'
su -c 'iw dev wlan0 info'
```

Ожидаемо: `channel 6 (2437 MHz)`. Доступен только диапазон 2.4 ГГц
(`BandCapability=1` в стоковой прошивке).

---

## 3. Инъекция кадров

Инъекция встроена в `wlan.ko`: `ndo_start_xmit` monitor-интерфейса принимает
кадр, у которого в начале лежит radiotap-заголовок, снимает его и отправляет
остальное через скрытый STA-vdev.

### 3.1 Как проверить

Нужны два устройства: это (передатчик) и второй адаптер в monitor mode на
отдельном хосте (приёмник). Проще всего — посмотреть, появился ли кадр у
приёмника.

Отправка кадра с телефона: подойдёт любой инструмент, который пишет сырой
802.11-кадр в `wlan0` с radiotap-префиксом. Минимальный пример на Python:

```python
import socket

RADIOTAP = b"\x00\x00\x08\x00\x00\x00\x00\x00"  # version 0, len 8, no fields

def beacon():
    dst = src = bssid = b"\x02\x00\x00\x00\x00\x01"
    fc    = b"\x80\x00"          # frame control: beacon
    dur   = b"\x00\x00"
    seq   = b"\x00\x00"
    fixed = b"\x00" * 12         # timestamp + interval + capability
    return fc + dur + dst + src + bssid + seq + fixed

s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW)
s.bind(("wlan0", 0))
s.send(RADIOTAP + beacon())
```

Приёмник:

```sh
tcpdump -i <mon_iface> -e -c 10
```

Если кадр с вашим MAC/BSSID виден — инъекция работает. Если нет — смотрите
`dmesg`: ошибки `no tx vdev` означают, что скрытый vdev не создан (обычно
monitor включён до инициализации драйвера).

### 3.2 Ограничения

- **MTU monitor-интерфейса — 1500** (`ETH_DATA_LEN`), `hard_header_len` — 14
  (`ETH_HLEN`). `packet_snd` ограничивает отправляемый буфер 1514 байтами,
  поэтому на 802.11-кадр остаётся 1514 минус длина radiotap-заголовка.
  Более длинные кадры отклоняются с `EMSGSIZE`.
- **Не поднимать MTU выше ~4080.** Тогда skb становится paged, а
  `hdd_mon_hard_start_xmit()` не вызывает `skb_linearize()` и не проверяет
  `skb_headlen()` — это OOB-read. Ограничение зафиксировано в
  `security-reports/wcn3990-injection-audit-peer-review.md`.
- **Счётчики инъекции недоступны из userspace.** `wma_inject_get_stats()`
  объявлена, но ни debugfs, ни sysfs её не вызывают, поэтому проверить
  `dropped_full`/`fw_compl_err` на устройстве нельзя. Это известное
  ограничение (см. `security-reports/wcn3990-injection-audit.md`, раздел 4).

---

## 4. USB Gadget Arsenal

Переключение набора USB-функций через configfs.

```sh
su -c 'usb_arsenal.sh status'
su -c 'usb_arsenal.sh on hid'
su -c 'usb_arsenal.sh on rndis,hid,mass_storage'
su -c 'usb_arsenal.sh off'
```

| Команда | Действие |
|---|---|
| `status` | текущий режим и привязанный UDC |
| `on [список]` | включить набор функций (по умолчанию `rndis,hid,mass_storage`) |
| `off` | вернуть штатный гаджет прошивки |
| `img [МБ]` | подготовить файл-образ для `mass_storage` |
| `net` | настроить сеть (адрес, dnsmasq) |
| `persist <режим>` / `nopersist` | применять режим при каждой загрузке / отключить |
| `hal <a,b,c>` | переключить через штатный HAL (`setprop sys.usb.config`) |

Доступные функции: `hid`, `rndis`, `ecm`, `ecm_subset`, `mass_storage`,
`serial`, `acm`.

Проверка на стороне хоста: `lsusb` должен показать новое устройство,
`dmesg` на хосте — `usb ... new high-speed USB device`.

Если режим сохранён через `persist`, применяется на загрузке только при
условии, что файл режима принадлежит `root:root` с правами `600` — иначе
скрипт его игнорирует (защита DEEP-03).

---

## 5. Docker

```sh
su -c 'unshare -U true && echo userns-ok'
su -c 'cat /proc/sys/user/max_user_namespaces'
```

Если `max_user_namespaces` равен `0`, user namespaces запрещены — контейнеры не
запустятся. Включить обратно:

```sh
su -c 'sysctl -w user.max_user_namespaces=100'
```

Проверка, что ядро видит нужные механизмы:

```sh
su -c 'grep -E "overlay|cgroup" /proc/filesystems'
su -c 'cat /proc/cgroups | grep -E "memory|pids"'
```

Docker в этой сборке — экспериментальный: на устройстве не проверялся.

---

## 6. KernelSU / SUSFS

```sh
su -c 'id'                                  # uid=0
su -c 'grep -c "ksu_handle_" /proc/kallsyms'
su -c 'grep -c "susfs_init" /proc/kallsyms'
```

Ожидаемо: `uid=0`, число больше 0 в обеих строках. В варианте NoKSU этих
символов нет — там root даёт Magisk.

---

## 7. Файловые системы (EROFS / SquashFS)

Появились в v14. Проверка:

```sh
su -c 'cat /proc/filesystems | grep -E "erofs|squashfs"'
```

Ожидаемо обе строки. Проверка, что образы реально монтируются:

```sh
su -c 'mount | grep -E "erofs|squashfs"'
```

Если прошивка на EROFS, а в выводе пусто — ядро старше v14.

---

## 8. Коды возврата

### `enable_monitor.sh`

| Код | Значение |
|---|---|
| 0 | Успех |
| 1 | Ошибка: `con_mode` не изменился, интерфейс не появился, нет `wlan.ko`, неверный аргумент |
| 2 | Запись `con_mode` зависла дольше 45 с (WEDGED). Нужна перезагрузка |
| 3 | Отказ: `sys.boot_completed=1`, Android Wi-Fi уже запущен |

### `recover_wifi.sh`

| Код | Значение |
|---|---|
| 0 | Wi-Fi восстановлен, интерфейс в режиме станции (`type=1`) |
| 1 | Автоматически восстановить не удалось |
| 2 | `con_mode` завис; нужна перезагрузка |

---

## 9. Откат

### Вернуть режим станции

```sh
su -c 'enable_monitor.sh persist off'
su -c 'reboot'
```

Или без перезагрузки, если monitor включён live:

```sh
su -c 'ip link set wlan0 down'
su -c 'iw dev wlan0 set type managed'
su -c 'ip link set wlan0 up'
```

### Wi-Fi не работает

```sh
su -c 'recover_wifi.sh --status'   # только диагностика
su -c 'recover_wifi.sh'
```

Скрипт сбрасывает `con_mode`, при необходимости делает `insmod wlan.ko` и
перезапускает Android Wi-Fi. Лог: `/data/local/tmp/recover_wifi.log`.

Если не помогло, по возрастанию радикальности:

1. Перезагрузить устройство.
2. Перепрошить ZIP ядра (восстанавливает `wlan.ko`).
3. Восстановить резервную копию `boot` из recovery.
4. `fastboot flash boot <stock_boot.img>`.

### `--remove-ko`

```sh
su -c 'recover_wifi.sh --remove-ko'
```

Переименовывает `wlan.ko` в `wlan.ko.disabled`. Применимо только если драйвер
встроен в ядро (boot v8 или старше). Начиная с v9 драйвер — модуль
(`CONFIG_QCA_CLD_WLAN=m`), поэтому удаление файла оставит устройство без Wi-Fi.

---

## 10. Что приложить к отчёту

```sh
su -c 'getprop ro.product.device; getprop ro.build.display.id'
su -c 'uname -r'
su -c 'enable_monitor.sh status'
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'   # два замера, интервал 10 с
su -c 'cat /proc/filesystems | grep -E "erofs|squashfs"'
su -c 'dmesg | grep -iE "wlan|icnss|monitor|policy_mgr"' > /sdcard/dmesg.txt
```

Логи: `/data/local/tmp/enable_monitor.log`,
`/data/local/tmp/flop_nethunter_pfs.log`,
`/data/local/tmp/recover_wifi.log`, `/data/local/tmp/usb_arsenal.log`.
