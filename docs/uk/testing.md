# Тестування

Перевірки, які можна виконати на пристрої. Усі команди — від root
(`su -c '...'`).

> **Збірка blind.** Ядро не запускалося на залізі при випуску. Усе нижче —
> процедура перевірки, а не звіт про пройдені тести. Якщо щось не збіглося з
> очікуваним — додайте `dmesg`, див. останній розділ.

---

## 0. Швидка перевірка після встановлення

Мінімальний набір: п'ять команд, покривають усі підсистеми.

| Що | Команда | Очікувано |
|---|---|---|
| Ядро | `uname -r` | `4.14.357` |
| Драйвер Wi-Fi | `grep "^wlan " /proc/modules` | рядок є |
| Файлові системи | `cat /proc/filesystems \| grep -E 'erofs\|squashfs'` | обидва рядки (v14+) |
| Root | `su -c id` | `uid=0` |
| USB-гаджет | `usb_arsenal.sh status` | `mode: ...` без помилок |

Якщо `erofs` або `squashfs` відсутні — встановлено ядро v13 або старіше;
EROFS/SquashFS з'явилися лише у v14.

---

## 1. Попередні умови

| Вимога | Перевірка |
|---|---|
| Ядро v14 або новіше | `uname -r` → `4.14.357` |
| Root (KernelSU Next або Magisk) | `su -c id` → `uid=0` |
| Модуль `wlan` завантажено | `grep "^wlan " /proc/modules` |
| Резервна копія `boot` і `dtbo` | TWRP/OrangeFox → Backup |

Перевірка драйвера:

```sh
su -c 'grep -c " hdd_" /proc/kallsyms'
su -c 'cat /sys/module/wlan/parameters/con_mode'
```

Очікувано: число більше 0, потім `0` (станція).

Якщо `con_mode` відсутній — `wlan.ko` не завантажено, monitor mode недоступний.
Діагностика: `su -c 'dmesg | grep -iE "wlan|icnss"'`.

---

## 2. Monitor mode

### 2.1 Два шляхи

| | Завантажувальний (`con_mode`) | Live (`change_iface`) |
|---|---|---|
| Як | `enable_monitor.sh persist on` + перезавантаження | `iw dev wlan0 set type monitor` |
| Коли застосовується | до старту Android Wi-Fi | будь-коли, інтерфейс може бути піднятий |
| Що відбувається з чипом | повний teardown/rebuild драйвера | лише перестворення vdev, чип не перезапускається |
| Ризик | при запущеному Wi-Fi валить прошивку | нижчий, але експериментально |
| Версія | з v9 | з v12 |

Обидва шляхи дають `iface type: 803` (`ARPHRD_IEEE80211_RADIOTAP`).

### 2.2 Завантажувальний шлях

Запис `con_mode=4` — не прапорець, а синхронний teardown/rebuild драйвера. При
працюючому Android Wi-Fi це валить прошивку, тому режим застосовується лише при
завантаженні, до старту `WifiService`.

```sh
su -c 'enable_monitor.sh persist on'
su -c 'cat /data/local/tmp/monitor_mode.enabled'   # → 4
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

Режим застосовує `post-fs-data.sh` до ініціалізації Android Wi-Fi.

### 2.3 Live-перемикання (v12+)

Драйвер приймає зміну типу інтерфейсу через cfg80211; підтримуються `STATION`,
`ADHOC`, `P2P_CLIENT`, `P2P_GO`, `AP`, `MONITOR`.

```sh
su -c 'ip link set wlan0 down'
su -c 'iw dev wlan0 set type monitor'
su -c 'ip link set wlan0 up'
su -c 'iw dev wlan0 info'
```

Назад у станцію:

```sh
su -c 'ip link set wlan0 down'
su -c 'iw dev wlan0 set type managed'
su -c 'ip link set wlan0 up'
```

Ознака того, що спрацював live-шлях, а не перезапуск чипа — у `dmesg`:

```sh
su -c 'dmesg | grep -i "Acquire wakelock for monitor mode"'
```

Якщо рядка немає і Wi-Fi зник — спрацював інший шлях або відкат; див. розділ 9.

> `enable_monitor.sh on --live` — окрема опція того самого скрипта. Вона змінює
> `con_mode` вживу, а не тип інтерфейсу, і за спостереженнями на WCN3990 менше
> половини спроб проходять без краху прошивки. Для live-перемикання краще
> `iw ... set type monitor`.

### 2.4 Перевірка прийому

Драйвер може повідомляти `type monitor`, не віддаючи кадри. Перевірка
лічильником:

```sh
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
sleep 10
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
```

Лічильник має зростати (beacon-кадри сусідніх мереж). Альтернатива:

```sh
su -c 'ip link set wlan0 up'
su -c 'tcpdump -i wlan0 -c 20 -e'
```

### 2.5 Канал

```sh
su -c 'iw dev wlan0 set channel 6'
su -c 'iw dev wlan0 info'
```

Очікувано: `channel 6 (2437 MHz)`. Доступний лише діапазон 2.4 ГГц
(`BandCapability=1` у стоковій прошивці).

---

## 3. Ін'єкція кадрів

Ін'єкція вбудована в `wlan.ko`: `ndo_start_xmit` monitor-інтерфейсу приймає
кадр, на початку якого лежить radiotap-заголовок, знімає його і надсилає решту
через прихований STA-vdev.

### 3.1 Як перевірити

Потрібні два пристрої: цей (передавач) і другий адаптер у monitor mode на
окремому хості (приймач). Найпростіше — подивитися, чи з'явився кадр у
приймача.

Надсилання з телефона: підійде будь-який інструмент, що пише сирий
802.11-кадр у `wlan0` з radiotap-префіксом. Мінімальний приклад на Python:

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

Приймач:

```sh
tcpdump -i <mon_iface> -e -c 10
```

Якщо кадр із вашим MAC/BSSID видно — ін'єкція працює. Якщо ні — дивіться
`dmesg`: помилки `no tx vdev` означають, що прихований vdev не створено
(зазвичай monitor увімкнено до ініціалізації драйвера).

### 3.2 Обмеження

- **MTU monitor-інтерфейсу — 1500** (`ETH_DATA_LEN`), `hard_header_len` — 14
  (`ETH_HLEN`). `packet_snd` обмежує буфер 1514 байтами, тому на 802.11-кадр
  лишається 1514 мінус довжина radiotap-заголовка. Довші кадри відхиляються з
  `EMSGSIZE`.
- **Не піднімати MTU вище ~4080.** Тоді skb стає paged, а
  `hdd_mon_hard_start_xmit()` не викликає `skb_linearize()` і не перевіряє
  `skb_headlen()` — це OOB-read. Зафіксовано в
  `security-reports/wcn3990-injection-audit-peer-review.md`.
- **Лічильники ін'єкції недоступні з простору користувача.**
  `wma_inject_get_stats()` оголошена, але ні debugfs, ні sysfs її не
  викликають, тому перевірити `dropped_full`/`fw_compl_err` на пристрої не
  можна. Відоме обмеження, див. `security-reports/wcn3990-injection-audit.md`,
  розділ 4.

---

## 4. USB Gadget Arsenal

Перемикання набору USB-функцій через configfs.

```sh
su -c 'usb_arsenal.sh status'
su -c 'usb_arsenal.sh on hid'
su -c 'usb_arsenal.sh on rndis,hid,mass_storage'
su -c 'usb_arsenal.sh off'
```

| Команда | Дія |
|---|---|
| `status` | поточний режим і прив'язаний UDC |
| `on [список]` | увімкнути набір функцій (типово `rndis,hid,mass_storage`) |
| `off` | повернути штатний гаджет прошивки |
| `img [МБ]` | підготувати файл-образ для `mass_storage` |
| `net` | налаштувати мережу (адреса, dnsmasq) |
| `persist <режим>` / `nopersist` | застосовувати режим при кожному завантаженні / вимкнути |
| `hal <a,b,c>` | перемкнути через штатний HAL (`setprop sys.usb.config`) |

Доступні функції: `hid`, `rndis`, `ecm`, `ecm_subset`, `mass_storage`,
`serial`, `acm`.

Перевірка на боці хоста: `lsusb` має показати новий пристрій, `dmesg` на
хості — `usb ... new high-speed USB device`.

Якщо режим збережено через `persist`, він застосовується при завантаженні лише
за умови, що файл режиму належить `root:root` з правами `600` — інакше скрипт
його ігнорує (захист DEEP-03).

---

## 5. Docker

```sh
su -c 'unshare -U true && echo userns-ok'
su -c 'cat /proc/sys/user/max_user_namespaces'
```

Якщо `max_user_namespaces` дорівнює `0`, user namespaces заборонені —
контейнери не запустяться. Увімкнути назад:

```sh
su -c 'sysctl -w user.max_user_namespaces=100'
```

Перевірка, що ядро бачить потрібні механізми:

```sh
su -c 'grep -E "overlay|cgroup" /proc/filesystems'
su -c 'cat /proc/cgroups | grep -E "memory|pids"'
```

Docker у цій збірці — експериментальний: на пристрої не перевірявся.

---

## 6. KernelSU / SUSFS

```sh
su -c 'id'                                  # uid=0
su -c 'grep -c "ksu_handle_" /proc/kallsyms'
su -c 'grep -c "susfs_init" /proc/kallsyms'
```

Очікувано: `uid=0`, число більше 0 в обох рядках. У варіанті NoKSU цих символів
немає — там root дає Magisk.

---

## 7. Файлові системи (EROFS / SquashFS)

З'явилися у v14. Перевірка:

```sh
su -c 'cat /proc/filesystems | grep -E "erofs|squashfs"'
```

Очікувано обидва рядки. Перевірка, що образи справді монтуються:

```sh
su -c 'mount | grep -E "erofs|squashfs"'
```

Якщо прошивка на EROFS, а у виводі порожньо — ядро старіше за v14.

---

## 8. Коди повернення

### `enable_monitor.sh`

| Код | Значення |
|---|---|
| 0 | Успіх |
| 1 | Помилка: `con_mode` не змінився, інтерфейс не з'явився, немає `wlan.ko`, хибний аргумент |
| 2 | Запис `con_mode` завис довше 45 с (WEDGED). Потрібне перезавантаження |
| 3 | Відмова: `sys.boot_completed=1`, Android Wi-Fi вже запущено |

### `recover_wifi.sh`

| Код | Значення |
|---|---|
| 0 | Wi-Fi відновлено, інтерфейс у режимі станції (`type=1`) |
| 1 | Автоматично відновити не вдалося |
| 2 | `con_mode` завис; потрібне перезавантаження |

---

## 9. Відкат

### Повернути режим станції

```sh
su -c 'enable_monitor.sh persist off'
su -c 'reboot'
```

Або без перезавантаження, якщо monitor увімкнено live:

```sh
su -c 'ip link set wlan0 down'
su -c 'iw dev wlan0 set type managed'
su -c 'ip link set wlan0 up'
```

### Wi-Fi не працює

```sh
su -c 'recover_wifi.sh --status'   # лише діагностика
su -c 'recover_wifi.sh'
```

Скрипт скидає `con_mode`, за потреби робить `insmod wlan.ko` і перезапускає
Android Wi-Fi. Лог: `/data/local/tmp/recover_wifi.log`.

Якщо не допомогло, за зростанням радикальності:

1. Перезавантажити пристрій.
2. Перепрошити ZIP ядра (відновлює `wlan.ko`).
3. Відновити резервну копію `boot` з recovery.
4. `fastboot flash boot <stock_boot.img>`.

### `--remove-ko`

```sh
su -c 'recover_wifi.sh --remove-ko'
```

Перейменовує `wlan.ko` у `wlan.ko.disabled`. Застосовно лише якщо драйвер
вбудований у ядро (boot v8 або старіше). Починаючи з v9 драйвер — модуль
(`CONFIG_QCA_CLD_WLAN=m`), тому видалення файлу залишить пристрій без Wi-Fi.

---

## 10. Що додати до звіту

```sh
su -c 'getprop ro.product.device; getprop ro.build.display.id'
su -c 'uname -r'
su -c 'enable_monitor.sh status'
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'   # два заміри, інтервал 10 с
su -c 'cat /proc/filesystems | grep -E "erofs|squashfs"'
su -c 'dmesg | grep -iE "wlan|icnss|monitor|policy_mgr"' > /sdcard/dmesg.txt
```

Логи: `/data/local/tmp/enable_monitor.log`,
`/data/local/tmp/flop_nethunter_pfs.log`,
`/data/local/tmp/recover_wifi.log`, `/data/local/tmp/usb_arsenal.log`.
