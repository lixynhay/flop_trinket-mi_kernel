# WCN3990: monitor mode и инъекция кадров

Инструкция по включению monitor mode на встроенном Wi-Fi (WCN3990, драйвер
`qcacld-3.0`) и по восстановлению после сбоя.

## 0. Предварительные условия

| Требование | Проверка |
|---|---|
| Ядро v14 или новее | `uname -r` → `4.14.357` |
| Root (KernelSU Next или Magisk) | `su -c id` → `uid=0` |
| Загружен модуль `wlan` | `grep "^wlan " /proc/modules` |
| Резервная копия `boot` и `dtbo` | TWRP/OrangeFox → Backup |

Проверка драйвера:

```sh
su -c 'grep -c " hdd_" /proc/kallsyms'
su -c 'cat /sys/module/wlan/parameters/con_mode'
```

Ожидаемый вывод: число больше 0, затем `0`.

Если `con_mode` отсутствует — модуль `wlan.ko` не загружен; monitor mode
недоступен. Диагностика: `dmesg | grep -iE "wlan|icnss"`.

## 1. Включение monitor mode

Запись `con_mode` выполняет полный синхронный teardown/rebuild драйвера
(`pld_idle_shutdown` → restart). При работающем Android Wi-Fi это роняет
прошивку, поэтому режим применяется только на загрузке, до старта
`WifiService`.

### 1.1 Включить автозапуск

```sh
su -c 'enable_monitor.sh persist on'
su -c 'cat /data/local/tmp/monitor_mode.enabled'
```

Ожидаемый вывод второй команды: `4`.

### 1.2 Перезагрузить

```sh
su -c 'reboot'
```

Режим применяется скриптом `post-fs-data.sh` до инициализации Android Wi-Fi.

### 1.3 Проверить состояние

```sh
su -c 'enable_monitor.sh status'
```

Ожидаемый вывод:

```
driver    : qcacld-3.0 (wlan) present
con_mode  : 4
interface : wlan0 present
iface type: 803 (monitor/radiotap)
persist   : 4
log       : /data/local/tmp/enable_monitor.log
```

`803` — `ARPHRD_IEEE80211_RADIOTAP`. Значение `1` означает, что интерфейс
остался в режиме станции.

### 1.4 Проверить приём кадров

Драйвер может сообщать `type monitor`, не отдавая кадры. Проверка счётчиком:

```sh
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
sleep 10
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
```

Счётчик должен увеличиваться (beacon-кадры соседних сетей).

Альтернатива:

```sh
su -c 'ip link set wlan0 up'
su -c 'tcpdump -i wlan0 -c 20 -e'
```

### 1.5 Установить канал

```sh
su -c 'iw dev wlan0 set channel 6'
su -c 'iw dev wlan0 info'
```

Ожидаемый вывод: `channel 6 (2437 MHz)`.

Доступен только диапазон 2.4 ГГц (`BandCapability=1` в стоковой прошивке).

## 1.6 Live-переключение (v12+)

С v12 драйвер умеет менять тип интерфейса через cfg80211 без перезапуска чипа.
Поддерживаются `STATION`, `ADHOC`, `P2P_CLIENT`, `P2P_GO`, `AP`, `MONITOR`
(`wlan_hdd_cfg80211.c`, `wiphy->interface_modes`).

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

Признак того, что сработал именно live-путь — строка в `dmesg`:

```sh
su -c 'dmesg | grep -i "Acquire wakelock for monitor mode"'
```

Не путать с `enable_monitor.sh on --live`: та опция меняет `con_mode`, то есть
выполняет teardown/rebuild драйвера. Здесь меняется только тип интерфейса.

## 2. Коды возврата

### `enable_monitor.sh`

| Код | Значение |
|---|---|
| 0 | Успех |
| 1 | Ошибка: `con_mode` не изменился, интерфейс не появился, нет `wlan.ko`, неверный аргумент |
| 2 | Запись `con_mode` зависла дольше 45 с (WEDGED). Требуется перезагрузка |
| 3 | Отказ: `sys.boot_completed=1`, Android Wi-Fi уже запущен (смена режима запрещена) |

### `recover_wifi.sh`

| Код | Значение |
|---|---|
| 0 | Wi-Fi восстановлен, интерфейс в режиме станции (`type=1`) |
| 1 | Восстановить автоматически не удалось |
| 2 | `con_mode` завис; требуется перезагрузка |

## 3. Диагностика

### `con_mode: 4`, но `iface type: 1`

Драйвер не перестроил интерфейс. Логи:

```sh
su -c 'cat /data/local/tmp/enable_monitor.log'
su -c 'cat /data/local/tmp/flop_nethunter_pfs.log'
su -c 'dmesg | grep -iE "Driver mode|monitor|policy_mgr|regulatory"'
```

Типовые причины: канал запрещён регуляторкой (`CHANNEL_STATE_DISABLE` →
`-EINVAL`), `policy_mgr` не разрешил смену HW mode, прошивка не завершила
QMI/icnss.

### Код возврата 2 (запись `con_mode` зависла)

Признак в логе: `WARN: запись con_mode=4 не завершилась за 45s — считаем WEDGED`.

Повторять запись нельзя. Требуется перезагрузка:

```sh
su -c 'reboot'
```

### Код возврата 3 (Android Wi-Fi уже запущен)

Штатный сценарий. Использовать `persist on` + перезагрузку, а не live-смену.
Опция `--live` существует, но по результатам тестов на WCN3990 менее половины
попыток проходят без краха прошивки.

## 4. Откат

### Вернуть режим станции

```sh
su -c 'enable_monitor.sh persist off'
su -c 'reboot'
```

### Wi-Fi не работает

```sh
su -c 'recover_wifi.sh --status'
su -c 'recover_wifi.sh'
```

`--status` только выводит диагностику. Основной вызов сбрасывает `con_mode`,
при необходимости выполняет `insmod wlan.ko` и перезапускает Android Wi-Fi.
Лог: `/data/local/tmp/recover_wifi.log`.

Если скрипт не помог, по возрастанию радикальности:

1. Перезагрузить устройство.
2. Перепрошить ZIP ядра (восстанавливает `wlan.ko`).
3. Восстановить резервную копию `boot` из recovery.
4. `fastboot flash boot <stock_boot.img>`.

### `--remove-ko`

```sh
su -c 'recover_wifi.sh --remove-ko'
```

Переименовывает `wlan.ko` в `wlan.ko.disabled`, запрашивая подтверждение.
Применимо только при загрузке с ядром v8 или старше, где драйвер встроен в
ядро. На v9+ удаление модуля оставляет устройство без Wi-Fi.

Обратная операция:

```sh
su -c 'mv /data/adb/modules/flop_nethunter/system/lib/modules/wlan.ko.disabled \
        /data/adb/modules/flop_nethunter/system/lib/modules/wlan.ko'
```

## 5. Инъекция кадров

Инъекция mgmt-кадров реализована в `wlan.ko` (v9+) и не требует отдельных
команд. Проверка передачи выполняется на стороне приёмника: второй адаптер в
monitor mode на отдельном хосте.

Ограничения:

- MTU monitor-интерфейса — 1500 (`ETH_DATA_LEN`), кадры длиннее ~1486 байт
  после radiotap отклоняются с `EMSGSIZE`.
- Поднимать MTU выше ~4080 нельзя: skb становится paged, а
  `hdd_mon_hard_start_xmit()` не вызывает `skb_linearize()`.
- Инъекция не проверена на физическом устройстве (blind build).

## 6. Данные для отчёта

```sh
su -c 'getprop ro.product.device; getprop ro.build.display.id'
su -c 'uname -r'
su -c 'enable_monitor.sh status'
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'   # два замера, интервал 10 с
su -c 'dmesg | grep -iE "wlan|icnss|monitor|policy_mgr"' > /sdcard/dmesg.txt
```

Логи: `/data/local/tmp/enable_monitor.log`,
`/data/local/tmp/flop_nethunter_pfs.log`,
`/data/local/tmp/recover_wifi.log`.
