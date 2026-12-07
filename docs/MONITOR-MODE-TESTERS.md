# WCN3990 monitor mode — инструкция для тестеров

Встроенный Wi-Fi Redmi Note 8/8T — **WCN3990** под управлением **qcacld-3.0**.
Monitor mode в этом драйвере реализован, но не включён: переключается записью
`4` в `/sys/module/wlan/parameters/con_mode` (`QDF_GLOBAL_MONITOR_MODE`).

**Главное правило: менять `con_mode` можно только до старта Android Wi-Fi.**
Запись — это не флаг, а полный синхронный teardown/rebuild драйвера
(`pld_idle_shutdown` → restart). Если Wi-Fi уже работает, прошивка WCN3990
падает; иногда это лечится только перезагрузкой.

Поэтому включение вынесено в `post-fs-data.sh` — он выполняется до запуска
`system_server` и `WifiService`.

---

> ## ⚠️ Если вы остались без Wi-Fi после прошивки v9 — прошейте бэкап Boot
> ## или запустите `recover_wifi.sh`
>
> ```sh
> su -c 'recover_wifi.sh --status'   # сначала посмотреть, что случилось
> su -c 'recover_wifi.sh'            # попытаться починить
> ```
>
> Скрипт лежит в `/data/adb/modules/flop_nethunter/`. Wi-Fi для его работы
> **не нужен** — запускайте через ADB (`adb shell su -c ...`), KernelSU/Magisk
> shell или Termux с `su`.
>
> **Не удаляйте `wlan.ko` вручную.** В v9 драйвер собран только как модуль
> (`CONFIG_QCA_CLD_WLAN=m`) — в ядре его нет. Без этого файла Wi-Fi не
> заработает вообще. Если совсем плохо — прошивайте бэкап boot (лучше от v8,
> там драйвер встроен).

---

## 0. Что нужно

- Прошитое ядро **v9** (или v8 для проверки только monitor mode).
- Root (KernelSU Next или Magisk).
- **Резервная копия boot** — на случай, если Wi-Fi перестанет подниматься.

Проверить, что драйвер наш и узел есть:

```sh
su -c 'grep -c " hdd_" /proc/kallsyms'      # >0 — драйвер загружен
su -c 'ls -l /sys/module/wlan/parameters/con_mode'
su -c 'cat /sys/module/wlan/parameters/con_mode'   # по умолчанию 0
```

Если `con_mode` нет — драйвер не загрузился, дальше идти нет смысла
(смотрите `dmesg | grep -i -E "wlan|icnss"`).

---

## 1. Этап 1 — monitor mode (без пересборки)

### 1.1 Включить автозапуск

```sh
su -c 'enable_monitor.sh persist on'
```

Проверить, что записалось:

```sh
su -c 'cat /data/local/tmp/monitor_mode.enabled'   # должно быть 4
```

### 1.2 Перезагрузка

```sh
su -c 'reboot'
```

Именно перезагрузка: скрипт применит режим в `post-fs-data`, до Wi-Fi.

### 1.3 Проверить результат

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
```

Ключевая строка — **`iface type: 803`**. `803` = `ARPHRD_IEEE80211_RADIOTAP`.
Если там `1` — интерфейс остался в режиме станции, monitor не включился.

Дополнительно:

```sh
su -c 'ip link set wlan0 up'
su -c 'iw dev wlan0 info'        # type monitor
```

### 1.4 Убедиться, что это настоящий monitor, а не «на бумаге»

Драйвер может рапортовать `type monitor`, но не отдавать кадры. Проверяем
счётчиком реального RX:

```sh
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
sleep 10
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
```

Число должно **расти** само по себе (вокруг есть точки доступа, beacon-кадры
идут постоянно). Если счётчик стоит на нуле — monitor не работает, даже если
`type` правильный.

Можно и напрямую:

```sh
su -c 'tcpdump -i wlan0 -c 20 -e 2>&1 | head -30'
```

Ожидаемо: кадры с radiotap-заголовком, beacon'ы соседних сетей.

### 1.5 Смена канала

```sh
su -c 'iw dev wlan0 set channel 6'
su -c 'iw dev wlan0 info'        # channel 6 (2437 MHz)
```

Если `iw` нет — используйте `nl80211`-утилиту или `iwconfig` из NetHunter.

**Только 2.4 ГГц.** WCN3990 в этой прошивке объявляет `BandCapability=1`,
5 ГГц недоступны.

---

## 2. Если что-то пошло не так

### `con_mode: 4`, но `iface type: 1`

Драйвер не перестроил интерфейс. Смотрите лог:

```sh
su -c 'cat /data/local/tmp/enable_monitor.log'
su -c 'cat /data/local/tmp/flop_nethunter_pfs.log'
```

Ищите в `dmesg`:

```sh
su -c 'dmesg | grep -iE "Driver mode|monitor|policy_mgr|regulatory"'
```

Частые причины:
- канал запрещён регуляторкой (`CHANNEL_STATE_DISABLE`) → `-EINVAL`;
- `policy_mgr` не дал сменить HW mode;
- прошивка не готова (QMI/icnss ещё не завершились).

### Запись `con_mode` зависла

Признак: `enable_monitor.sh` пишет
`WARN: запись con_mode=4 не завершилась за 45s — считаем WEDGED`.

**Ничего не повторяйте.** Не трогайте `con_mode` и `wlan0`. Только:

```sh
su -c 'reboot'
```

Повторная запись в зависшую подсистему усугубляет состояние.

### Wi-Fi вообще не поднимается после прошивки

Драйвер собран как модуль (`CONFIG_QCA_CLD_WLAN=m`), его грузит
`post-fs-data.sh`. Если он не загрузился:

```sh
su -c 'grep "^wlan " /proc/modules'                 # пусто = не загружен
su -c 'insmod /data/adb/modules/flop_nethunter/system/lib/modules/wlan.ko'
su -c 'dmesg | tail -30'
```

Если `insmod` падает — смотрите `dmesg`, обычно это несовпадение vermagic
(прошит не тот boot) или отсутствие зависимости.

### Полный откат

```sh
su -c 'enable_monitor.sh persist off'
su -c 'enable_monitor.sh off'      # вернуть станцию, затем
su -c 'reboot'
```

Если сломалась загрузка — прошейте стоковый `boot.img` (или `magisk.zip`
поверх, если ставили Magisk).

---

## 2.5. Восстановление, если Wi-Fi пропал (`recover_wifi.sh`)

Скрипт безопасен по умолчанию: он **ничего не удаляет**, только диагностирует
и возвращает станционный режим.

```sh
su -c 'recover_wifi.sh --status'    # только диагностика, ничего не меняет
su -c 'recover_wifi.sh'             # починить
```

Что делает:

1. печатает диагностику: загружен ли модуль `wlan`, есть ли узел `con_mode`,
   какой `type` у `wlan0`, что говорит `dumpsys wifi`;
2. если модуль загружен, а `con_mode != 0` — сбрасывает в `0`
   (запись в фоне + таймаут 45 с; не делает `ip link down`);
3. если модуль **не** загружен, но `wlan.ko` на месте — пробует `insmod`
   и показывает причину отказа из `dmesg`;
4. перезапускает Android Wi-Fi (`svc wifi disable` → `enable`);
5. проверяет, что `wlan0` вернулся в станцию (`type=1`).

Если не помогло — скрипт печатает дальнейшие шаги по возрастанию
радикальности (перезагрузка → перепрошить ZIP v9 → бэкап boot → fastboot).

### `--remove-ko` — только для boot от v8

```sh
su -c 'recover_wifi.sh --remove-ko'
```

Переименовывает `wlan.ko` → `wlan.ko.disabled` (обратимо, спросит
подтверждение). Это имеет смысл **только** если вы прошили boot от v8, где
драйвер встроен в ядро. На v9-boot этот шаг гарантированно оставит вас без
Wi-Fi — скрипт об этом предупреждает и требует явного `y`.

Вернуть обратно:

```sh
su -c 'mv /data/adb/modules/flop_nethunter/system/lib/modules/wlan.ko.disabled \
        /data/adb/modules/flop_nethunter/system/lib/modules/wlan.ko'
```

### Лог

```
/data/local/tmp/recover_wifi.log
```

---

## 3. Живое переключение (`--live`) — не для тестов

Формально поддерживается:

```sh
su -c 'enable_monitor.sh on --live'
```

Но по опыту WCN3990 (независимо подтверждено на двух устройствах) живая смена
режима **ненадёжна**: меньше половины попыток проходят чисто, остальные дают
краш прошивки на 4–10 с или клин подсистемы до перезагрузки.

Для тестов используйте только путь «записать → ребут».

---

## 4. Что прислать в отчёте

1. Модель и прошивка: `su -c 'getprop ro.product.device; getprop ro.build.display.id'`
2. Версия ядра: `su -c 'uname -r'`
3. `su -c 'enable_monitor.sh status'`
4. Два замера `rx_packets` с интервалом 10 с (раздел 1.4).
5. `su -c 'dmesg | grep -iE "wlan|icnss|monitor|policy_mgr"' > /sdcard/dmesg.txt`
6. Логи: `/data/local/tmp/enable_monitor.log`, `/data/local/tmp/flop_nethunter_pfs.log`
7. Что именно не сработало: `type` не стал 803, или стал, но кадры не идут.
8. Если Wi-Fi пропадал: вывод `su -c 'recover_wifi.sh --status'` и
   `/data/local/tmp/recover_wifi.log`.

---

## 5. Ограничения (честно)

- **Только 2.4 ГГц** — 5 ГГц прошивка не объявляет.
- Monitor **RX** работает; **инъекция** (deauth/probe) требует патча драйвера —
  в Этапе 1 её нет. Если нужна — см. Этап 2.
- `con_mode` переключает **весь** Wi-Fi в monitor: обычное подключение к сети
  пропадает. Это ожидаемо, не баг.
- Android Wi-Fi (`svc wifi`) после смены режима может пытаться поднять
  `wlan0` как станцию и мешать; на время сессии его лучше выключать.
