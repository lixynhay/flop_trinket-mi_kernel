# Тестування: monitor mode на WCN3990

## Попередні умови

| Вимога | Перевірка |
|---|---|
| Ядро v9 або новіше | `uname -r` → `4.14.357` |
| Root | `su -c id` → `uid=0` |
| Модуль `wlan` завантажено | `grep "^wlan " /proc/modules` |
| Резервна копія `boot` і `dtbo` | TWRP/OrangeFox → Backup |

```sh
su -c 'grep -c " hdd_" /proc/kallsyms'
su -c 'cat /sys/module/wlan/parameters/con_mode'
```

Очікувано: число більше 0, потім `0`.

## Увімкнення при завантаженні

```sh
su -c 'enable_monitor.sh persist on'
su -c 'reboot'
su -c 'enable_monitor.sh status'
```

Очікуваний вивід:

```
driver    : qcacld-3.0 (wlan) present
con_mode  : 4
interface : wlan0 present
iface type: 803 (monitor/radiotap)
persist   : 4
```

`803` — `ARPHRD_IEEE80211_RADIOTAP`.

## Перевірка прийому

```sh
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
sleep 10
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
```

Лічильник має зростати.

## Канал

```sh
su -c 'iw dev wlan0 set channel 6'
su -c 'iw dev wlan0 info'
```

Доступний лише діапазон 2.4 ГГц (`BandCapability=1`).

## Коди повернення

`enable_monitor.sh`: `0` успіх, `1` помилка, `2` запис завис (WEDGED),
`3` відмова (`sys.boot_completed=1`).

`recover_wifi.sh`: `0` відновлено, `1` не вдалося, `2` потрібне перезавантаження.

## Відкат

```sh
su -c 'enable_monitor.sh persist off'
su -c 'recover_wifi.sh'
```

Якщо не допомогло: перезавантажити, перепрошити ZIP, відновити бекап `boot`,
`fastboot flash boot <stock_boot.img>`.
