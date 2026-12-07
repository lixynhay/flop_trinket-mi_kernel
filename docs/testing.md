# Тестирование: monitor mode на WCN3990

## Предварительные условия

| Требование | Проверка |
|---|---|
| Ядро v9 или новее | `uname -r` → `4.14.357` |
| Root | `su -c id` → `uid=0` |
| Модуль `wlan` загружен | `grep "^wlan " /proc/modules` |
| Резервная копия `boot` и `dtbo` | TWRP/OrangeFox → Backup |

```sh
su -c 'grep -c " hdd_" /proc/kallsyms'
su -c 'cat /sys/module/wlan/parameters/con_mode'
```

Ожидаемо: число больше 0, затем `0`.

## Включение на загрузке

```sh
su -c 'enable_monitor.sh persist on'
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

`803` — `ARPHRD_IEEE80211_RADIOTAP`.

## Проверка приёма

```sh
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
sleep 10
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
```

Счётчик должен расти.

## Канал

```sh
su -c 'iw dev wlan0 set channel 6'
su -c 'iw dev wlan0 info'
```

Доступен только диапазон 2.4 ГГц (`BandCapability=1`).

## Коды возврата

`enable_monitor.sh`: `0` успех, `1` ошибка, `2` запись зависла (WEDGED),
`3` отказ (`sys.boot_completed=1`).

`recover_wifi.sh`: `0` восстановлено, `1` не удалось, `2` нужна перезагрузка.

## Откат

```sh
su -c 'enable_monitor.sh persist off'
su -c 'recover_wifi.sh'
```

Если не помогло: перезагрузить, перепрошить ZIP, восстановить бэкап `boot`,
`fastboot flash boot <stock_boot.img>`.
