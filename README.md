# FloppyKernel — NetHunter Edition

[![Release](https://img.shields.io/github/v/release/lixynhay/flop_trinket-mi_kernel?include_prereleases&label=release&color=2f81f7)](https://github.com/lixynhay/flop_trinket-mi_kernel/releases)
[![Kernel](https://img.shields.io/badge/kernel-4.14.357-orange)](https://github.com/lixynhay/flop_trinket-mi_kernel)
[![Status](https://img.shields.io/badge/status-beta%20%7C%20blind%20build-red)](#blind-build)
[![Device](https://img.shields.io/badge/device-ginkgo%20%7C%20willow-success)](#-совместимость)
[![License](https://img.shields.io/badge/license-GPL--2.0-blue)](#-лицензия)

Кастомное ядро **Linux 4.14.357-openela** для Redmi Note 8 / 8T на базе
[FlopKernel](https://github.com/Flopster101/flop_ginkgo_kernel) с поддержкой
внешних USB Wi-Fi адаптеров для [Kali NetHunter](https://www.kali.org/docs/nethunter/).

Собрано с WireGuard, ZSWAP и полным набором драйверов MediaTek / Realtek /
Ralink / Atheros — чтобы воткнуть USB-свисток и сразу получить `wlan1` в
monitor mode, без пересборки ядра. Доступно два варианта: **KSU** (встроенный
KernelSU Next + SUSFS) и **NoKSU** (без встроенного KSU — рут ставится
Magisk'ом). Root обязателен в обоих: без него не поднимутся Wi-Fi модули.

---

## Blind Build

**У автора нет физического устройства.** Сборка не тестировалась на реальном
железе и публикуется как beta для тестеров.

Перед прошивкой **обязательно** сделайте бэкап разделов `Boot` и `dtbo`.
Если что-то пойдёт не так — вы сможете вернуться к рабочему состоянию только
из бэкапа.

---

## ✨ Ключевые фичи

| | Фича | Детали |
|---|---|---|
| ✅ | **Два варианта сборки** | `KSU` — со встроенным KernelSU Next + SUSFS; `NoKSU` — без KSU, рут через Magisk. Остальное идентично |
| ✅ | **KernelSU Next + SUSFS v2.2.0** (вариант KSU) | Встроены в ядро, **manual hook** (не kprobes), полный набор SUSFS-подфункций |
| ✅ | **Wi-Fi драйверы** | MT7601U, MT76x0u, MT76x2u, RT2800USB, ATH9K_HTC, RTL8188CU/8192CU, RTL8XXXU |
| ✅ | **Realtek как модули** | `88XXau` (RTL8812AU/8814AU/8821AU) и `8188eu` — автозагрузка через `service.sh` |
| ✅ | **ZRAM + ZSWAP** | Сжатие памяти: `zram`, `zsmalloc`, `zswap`, пул `zbud` |
| ✅ | **WireGuard** | Встроен в ядро, версия `1.0.20220627` |
| ✅ | **WCN3990 monitor mode** | Встроенный Wi-Fi (qcacld-3.0) переключается в monitor через `con_mode=4` — **только на загрузке**, до старта Android Wi-Fi |
| ✅ | **WCN3990 инъекция** | Патченный `wlan.ko`: mgmt-кадры (deauth/probe) через скрытый STA-vdev |
| ✅ | **USB Gadget Arsenal** | Mass Storage, RNDIS/ECM Ethernet, HID keyboard (BadUSB), serial — переключение одним скриптом `usb_arsenal.sh` |
| ✅ | **USB Ethernet** | CDC-ECM, RNDIS, ASIX AX88xxx, AX88179/178A |
| ✅ | **BadUSB / USB HID gadget** | `configfs` + `f_hid`, `/dev/hidg0`, boot-keyboard report descriptor |
| ✅ | **Прошивки в комплекте** | 40 файлов firmware для всех встроенных драйверов |
| ✅ | **Vendor DTB схема** | `Image.gz-dtb` + `dtbo.img`, прошивается одним ZIP |
| ✅ | **Packet Injection (NetHunter)** | Патч mac80211: инъекция кадров в monitor mode (`aireplay-ng`, `mdk4`) без отключения штатного Wi-Fi |

---

## 📱 Совместимость

| Устройство | Кодовое имя | `board-id` | `msm-id` |
|---|---|---|---|
| Redmi Note 8 | `ginkgo` | `34` | `394 0x10000` |
| Redmi Note 8T | `willow` | `34` | `394 0x10000` |

Обе модели используют **общий trinket DTS** и одинаковые `board-id`/`msm-id`,
поэтому отдельный оверлей для willow не нужен — `dtbo.img` подходит обеим.

**Android:**

| Прошивка | Статус |
|---|---|
| AOSP 11 – 17 (custom ROM) | ✅ Поддерживается |
| MIUI / HyperOS | ❌ Не поддерживается |

**Требования:**

- Разблокированный Bootloader (подпись Xiaomi не совпадёт с кастомным boot).
- Recovery: **TWRP** или **OrangeFox**.
- Root-менеджер: **KernelSU Next** (вариант KSU) или **Magisk** (вариант
  NoKSU). Root **обязателен** для обеих сборок: NetHunter-функции требуют прав
  на `insmod` (загрузка `88XXau`/`8188eu`) и `iwconfig`/`iw`. Без root ядро
  загрузится, но Wi-Fi адаптер и NetHunter-тулзы работать не будут.
- Для внешнего Wi-Fi: OTG-переходник и поддержка USB host.

---

## 🧭 Выбор версии

Начиная с v6 ядро выпускается в двух вариантах. Они **функционально
идентичны**: те же драйверы, те же 40 прошивок, ZRAM + ZSWAP, WireGuard,
USB Gadget Arsenal (Mass Storage / RNDIS / ECM / HID / serial) и автозагрузка
`88XXau`/`8188eu`. Разница ровно одна — встроен ли KernelSU Next + SUSFS.

| Вариант | Файл | Root-менеджер | Когда выбирать |
|---|---|---|---|
| **KSU** | `FlopKernel_NetHunter_willow_v10_KSU.zip` | KernelSU Next (встроен в ядро, manual hook) | Android 12+; нужен KSU и SUSFS-скрытие |
| **NoKSU** | `FlopKernel_NetHunter_willow_v10_NoKSU.zip` | Magisk (ставится отдельно) | Android 11 и ниже; вы уже на Magisk |

> **NoKSU — это не «версия без рута».** Root нужен в обоих вариантах: без него
> не работают `insmod` для `88XXau`/`8188eu` и `iwconfig`/`iw` из NetHunter.
> NoKSU просто не содержит встроенного KernelSU — рут вы ставите сами,
> Magisk'ом (или другим рут-менеджером).

**Рекомендация:**

- **Android 12+** → вариант **KSU**. KernelSU Next даёт systemless-root без
  патчинга boot через Magisk.
- **Android 11 и ниже** → вариант **NoKSU** + **Magisk**. На старых прошивках
  KSU-хуки чаще конфликтуют с vendor-ядром и SELinux-политикой.

**Как отличить после прошивки:**

```sh
su -c 'grep -cE " (ksu_|susfs_)" /proc/kallsyms'   # KSU: сотни, NoKSU: 0
```

В варианте **KSU** `kernelsu_init` и `susfs_init` встроены в `vmlinux`; в
**NoKSU** их нет вообще — ни символов, ни строк. Если на NoKSU-ядре открыть
менеджер KernelSU Next, он покажет «Not installed» — это ожидаемо, рутом там
управляет Magisk.

> **Не ставьте Magisk поверх варианта KSU** и **не ставьте KernelSU поверх
> NoKSU**: оба менеджера претендуют на `/init` и `su`, в итоге root перестанет
> работать. Выбирайте один вариант и один менеджер.

---

## 🚀 Установка

### 1. Скачайте ZIP

Возьмите нужный архив со страницы
[Releases](https://github.com/lixynhay/flop_trinket-mi_kernel/releases):

```text
FlopKernel_NetHunter_willow_v10_KSU.zip     # KernelSU Next + SUSFS
FlopKernel_NetHunter_willow_v10_NoKSU.zip   # под Magisk
```

Какой вариант выбрать — см. раздел [«Выбор версии»](#-выбор-версии).

Проверьте контрольную сумму (необязательно, но полезно):

```sh
sha256sum -c SHA256SUMS-release.txt
```

### 2. Сделайте бэкап

В TWRP/OrangeFox: **Backup** → отметьте `Boot` и `dtbo` → **Swipe to Backup**.

### 3. Прошейте ZIP

**Install** → выберите скачанный ZIP (`..._v10_KSU.zip` или `..._v10_NoKSU.zip`)
→ **Swipe to confirm**.

Установщик (AnyKernel3) сам:

- проверяет устройство (`device.name1=willow`, `device.name2=ginkgo`);
- находит реальный раздел `boot` (`/dev/block/bootdevice/by-name/boot`);
- записывает `boot` **и** `dtbo` из архива;
- ставит модуль `flop_nethunter` в `/data/adb/modules/`.

### 4. Wipe Cache / Dalvik

**Wipe** → `Cache` + `Dalvik/ART Cache` → **Swipe to Wipe**.

### 5. Перезагрузка

**Reboot System**. Первая загрузка может занять несколько минут.

### 6. Установите root-менеджер

- **Вариант KSU:** поставьте **KernelSU Next** — ядро уже содержит
  `kernelsu_init` и `susfs_init`, дополнительных патчей не нужно.
- **Вариант NoKSU:** прошейте **Magisk** (или установите APK и сделайте
  `Direct Install`). Ядро не содержит KSU, поэтому Magisk патчит boot штатно.

> Root-менеджер обязателен в **обоих** вариантах: без него `service.sh` не
> выполнит `insmod` для `88XXau`/`8188eu`, а `iwconfig`/`iw` не получат прав.
> Ядро загрузится и Wi-Fi драйверы в нём будут, но NetHunter-функции — нет.

---

## 🔍 Проверка работы

### Модули Wi-Fi загрузились?

```sh
su -c 'grep -E "88XXau|8188eu" /proc/modules'
```

Ожидаемый вывод — две строки с именами модулей.

Встроенный Wi-Fi (v9+) — отдельный модуль `wlan`:

```sh
su -c 'grep "^wlan " /proc/modules'          # пусто = драйвер не загрузился
su -c 'grep -c " hdd_" /proc/kallsyms'       # >0 = qcacld работает
```

Если `wlan` не загружен — Wi-Fi не будет вообще; запустите `recover_wifi.sh`.

### Что говорит ядро?

```sh
su -c 'dmesg | grep -iE "mt7601|mt76x|rt2800|ath9k|rtl8|firmware"'
```

Если видите `Direct firmware load ... failed` — драйвер есть, но не нашёл
прошивку. Смотрите раздел [Troubleshooting](#-troubleshooting).

### Лог автозагрузки

`service.sh` пишет лог в `/cache/flop_nethunter_mod.log`, а если `/cache`
недоступен (частый случай на Android 10+) — в `/data/local/tmp/`:

```sh
su -c 'cat /cache/flop_nethunter_mod.log'
su -c 'cat /data/local/tmp/flop_nethunter_mod.log'
```

### Внешний адаптер

```sh
su -c 'ip link'                  # должен появиться wlan1
su -c 'iw dev'
```

Включение monitor mode (вручную, автоматически не включается):

```sh
su -c 'iw dev wlan1 set type monitor && ip link set wlan1 up'
```

Инъекция кадров (`aireplay-ng`, `mdk4`, `hcxdumptool`) работает без
отключения штатного Wi-Fi: NetHunter-патч mac80211 снимает ограничения на
смену канала при поднятом обычном интерфейсе и не перезаписывает
QoS-заголовок у кадров, отправленных из monitor-интерфейса.

### Остальные подсистемы

```sh
su -c 'dmesg | grep -i wireguard'                  # WireGuard
su -c 'cat /sys/module/zswap/parameters/enabled'   # ZSWAP
su -c 'ls -l /dev/hidg*'                           # BadUSB
su -c 'ip link add wg0 type wireguard && ip link show wg0 && ip link del wg0'
su -c 'usb_arsenal.sh status'                      # USB Gadget Arsenal
```

### Monitor mode на встроенном Wi-Fi (WCN3990)

Начиная с v9 драйвер `qcacld-3.0` собран **как модуль** (`wlan.ko`) и пропатчен:
monitor mode и инъекция mgmt-кадров. Подробная инструкция для тестеров —
[`docs/MONITOR-MODE-TESTERS.md`](docs/MONITOR-MODE-TESTERS.md).

```sh
su -c 'enable_monitor.sh persist on'    # включить monitor при загрузке
su -c 'reboot'                          # ОБЯЗАТЕЛЬНО перезагрузка
su -c 'enable_monitor.sh status'        # iface type: 803 = monitor
```

> **Смена `con_mode` только на загрузке.** Запись `con_mode` — это полный
> teardown/rebuild драйвера; если Android Wi-Fi уже работает, прошивка WCN3990
> падает. Поэтому включение живёт в `post-fs-data.sh`, а не в `service.sh`.

> **Если остались без Wi-Fi после прошивки v9+** — прошейте бэкап boot или
> запустите `su -c 'recover_wifi.sh'`. Скрипт диагностирует состояние, сбросит
> `con_mode` и перезапустит Wi-Fi. **Не удаляйте `wlan.ko` вручную** — в v9+
> драйвер есть только там, в ядре его нет.

### USB Gadget Arsenal

В образе есть скрипт `usb_arsenal.sh` (после прошивки — в
`/data/adb/modules/flop_nethunter/`). Он переключает USB-гаджет через
`configfs`:

```sh
su -c 'usb_arsenal.sh status'                         # что сейчас включено
su -c 'usb_arsenal.sh on rndis,hid,mass_storage'      # сеть + клавиатура + флешка
su -c 'usb_arsenal.sh on hid'                         # только BadUSB-клавиатура
su -c 'usb_arsenal.sh on ecm,hid,mass_storage'        # то же на CDC-ECM
su -c 'usb_arsenal.sh on mass_storage'                # только флешка
su -c 'usb_arsenal.sh on serial'                      # последовательный порт
su -c 'usb_arsenal.sh off'                            # вернуть штатный гаджет
su -c 'usb_arsenal.sh img 1024'                       # создать образ флешки на 1 ГБ
su -c 'usb_arsenal.sh persist rndis,hid,mass_storage' # включать при загрузке
su -c 'usb_arsenal.sh nopersist'                      # не включать при загрузке
```

Mass Storage использует `/data/local/tmp/usb_storage.img` (по умолчанию 512 МБ;
FAT32, если в системе есть `mkfs.vfat`). RNDIS/ECM поднимает `rndis0`/`ecm0`
с адресом `192.168.42.129/24` и, если есть `dnsmasq`, раздаёт DHCP. Лог —
`/data/local/tmp/usb_arsenal.log`. Если `configfs` смонтирован только для
чтения, скрипт сам делает `mount -o remount,rw /config`.

---

## 🛠 Troubleshooting

### Бутлуп / не загружается

1. Зайдите в TWRP/OrangeFox.
2. **Restore** → выберите свой бэкап → отметьте `Boot` и `dtbo` → восстановите.
3. Перезагрузитесь.

Если бэкапа нет — прошейте `boot.img` и `dtbo.img` из вашей прошивки через
fastboot:

```sh
fastboot flash boot boot.img
fastboot flash dtbo dtbo.img
```

### Нет `wlan1` после подключения адаптера

- Проверьте, что адаптер поддерживается: `dmesg | grep -i usb`.
- Убедитесь, что модуль `flop_nethunter` не отключён в менеджере модулей.
- Проверьте, что адаптер действительно подключён через OTG (а не через
  USB-хаб без питания).

### `Direct firmware load failed`

Ядро ищет прошивки в `/lib/firmware` (на Android это
`/system/lib/firmware`). Android перехватывает запрос через `ueventd` и
смотрит в `/vendor/firmware` и `/system/etc/firmware`.

В ZIP прошивки лежат **в обоих местах**:

```text
/data/adb/modules/flop_nethunter/system/lib/firmware/
/data/adb/modules/flop_nethunter/vendor/firmware/
```

Если на вашей прошивке пути другие — проверьте `dmesg | grep firmware` и
скопируйте файлы вручную.

### Как снять логи

```sh
su -c 'dmesg > /sdcard/dmesg.txt'
su -c 'cat /cache/flop_nethunter_mod.log > /sdcard/flop_mod.log'
su -c 'getprop > /sdcard/getprop.txt'
```

### Куда обращаться

- **Issues:** <https://github.com/lixynhay/flop_trinket-mi_kernel/issues>
- Приложите: модель устройства, версию прошивки (ROM + Android), `dmesg.txt`,
  `flop_mod.log`, вывод `grep -E "88XXau|8188eu" /proc/modules`.

---

## 🔨 Сборка из исходников

### Зависимости

Скрипт `build/scripts/deps.sh` ставит их автоматически для Debian/Ubuntu,
Arch и Gentoo. Вручную (Debian/Ubuntu):

```sh
sudo apt install -y build-essential bc flex bison libssl-dev \
  libelf-dev lz4 brotli cpio kmod zip ccache python3 \
  binutils-aarch64-linux-gnu
```

Тулчейн — **clang/lld**. Скрипт `build/scripts/tc.sh` умеет скачивать
AOSP clang, Proton Clang, Greenforce и другие варианты.

### Быстрый путь: `ckbuild.sh`

```sh
cd kernel
bash build/ckbuild.sh ginkgo          # ginkgo | laurel_sprout | mitrinket
```

Скрипт сам поставит зависимости, подготовит тулчейн, соберёт ядро, `dtbo.img`
и упакует ZIP через AnyKernel3. `WP` (путь к каталогу с `kernel/` и
`AnyKernel3/`) определяется автоматически как родитель `kernel/`, переопределить
можно через `export WP=...`.

> `ckbuild.sh` рассчитан на CI автора: он безусловно читает `../chat` и
> `../bot_token` (для загрузки лога в Telegram) и опирается на переменные
> `IS_RELEASE`, `DO_KSU`, `DO_CLEAN`. Для локальной сборки проще ручной рецепт
> ниже.

### Ручной рецепт (воспроизводимый)

```sh
cd kernel
rm -rf out

# 1. Конфиг (базовый + фрагменты)
#    KSU:   vendor/trinket_defconfig
#    NoKSU: vendor/trinket_noksu_defconfig   (симлинк на trinket_defconfig_noksu)
make O=out ARCH=arm64 vendor/trinket_defconfig \
     vendor/xiaomi-trinket.config vendor/unified.config

# 2. DTB — отдельным проходом!
make O=out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CC=clang -j8 dtbs

# 3. Ядро + модули
make O=out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CC=clang -j8

# 4. Образ с DTB
make O=out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CC=clang -j8 Image.gz-dtb

# 5. dtbo.img (отдельной make-цели нет)
python3 scripts/dtc/libfdt/mkdtboimg.py create out/arch/arm64/boot/dtbo.img \
  --custom0=0x00000000 --custom1=0x00000000 --page_size=4096 \
  out/arch/arm64/boot/dts/xiaomi/ginkgo-trinket-overlay.dtbo

# 6. Статические гейты
bash gate_check.sh
```

**NoKSU-вариант:** в шаге 1 подставьте `vendor/trinket_noksu_defconfig`.
Этот файл — симлинк на `vendor/trinket_defconfig_noksu`, потому что make ищет
базовый конфиг правилом `%_defconfig` и `trinket_defconfig_noksu` напрямую не
найдёт. Сам `trinket_defconfig_noksu` — это **побайтовая копия**
`trinket_defconfig` минус ровно 14 строк `CONFIG_KSU*` (включая заголовочный
комментарий). Ничего другого не менялось: драйверы, ZRAM, WireGuard, BadUSB,
прошивки — всё то же. Поэтому `drivers/kernelsu/` и `fs/susfs.o` вообще не
попадают в сборку, а остальное ядро собирается идентично KSU-версии.

**Почему `dtbs` отдельным проходом:** `DTB_OBJS` в `arch/arm64/boot/Makefile`
вычисляется через `find` на этапе парсинга. На чистом `out/` сборка сразу
`Image.gz-dtb` тихо даст образ **без DTB**.

### Гейты

`gate_check.sh` проверяет:

- наличие `Image.gz-dtb`, `vmlinux`, `kernel.release`;
- две базовые DTB с `msm-id 394` и `__symbols__`;
- валидность `dtbo.img` (magic `d7b7ab1e`, `board-id 34`);
- совпадение vermagic всех `.ko` с `UTS_RELEASE`;
- наличие встроенных драйверов в `vmlinux`;
- **Gate 4** — USB Gadget Arsenal: все `CONFIG_USB_CONFIGFS_*` `=y`, объекты
  функций собраны, `fsg_bind`/`rndis_bind`/`ecm_bind`/`geth_bind`/`acm_bind`/
  `gser_bind`/`hidg_bind` встроены;
- **Gate 5** — monitor mode: `CONFIG_QCA_CLD_WLAN=m`, наличие `wlan.ko`,
  символ `wma_inject_frame_via_vdev` определён, monitor не скомпилирован
  «наружу», vermagic модуля совпадает с ядром;
- **Gate 6** — KernelSU: `CONFIG_KSU_MANUAL_HOOK=y`, все hook-сайты
  (`ksu_handle_sys_reboot` в `kernel/reboot.c`, `setresuid`, `execveat`,
  `faccessat`, `stat`, `sys_read`) на месте, SUSFS-символы и `susfs_init`
  вкомпилированы.

Ожидаемый результат — `ALL GATES PASSED`.

### Проверенные версии тулчейна

```text
clang/lld        21.1.8
aarch64 gcc      16.1.0
GNU Make         4.4.1
```

`-j8` подобран под 8 GB RAM + 2 GB swap. На машине с меньшим объёмом памяти
используйте `-j4` или добавьте swap.

### Известные предупреждения

Чистая сборка даёт **0 ошибок и 7 предупреждений** — все пре-существующие,
к нашим правкам отношения не имеют:

- 1 × `-Wunused-function` в `security/smack/smack_lsm.c`;
- 3 × `-Wframe-larger-than` в `lib/lz4/`;
- 3 × `-Wconstant-conversion` / `-Wparentheses-equality` в `rtl8188eus`.

---

## 📂 Структура репозитория

Корень этого репозитория — исходники ядра (ветка `floppy-unity`).

| Путь | Назначение |
|---|---|
| `build/` | Скрипты сборки: `ckbuild.sh` + `scripts/` (deps, toolchain, images, post, upload) |
| `drivers/` | Драйверы. Наши: `net/wireless/{mediatek/mt76, realtek/rtl8812au, realtek/rtl8188eus}`, `net/wireguard`, `kernelsu` |
| `arch/arm64/configs/vendor/` | `trinket_defconfig` (KSU), `trinket_defconfig_noksu` (NoKSU, + симлинк `trinket_noksu_defconfig`) + фрагменты `xiaomi-trinket`, `unified`, `ginkgo`, `laurel_sprout` |
| `arch/arm64/boot/dts/xiaomi/` | DTS/DTBO: `ginkgo/`, `laurel_sprout/`, `*-overlay.dts`, `qcom-base/` |
| `gate_check.sh` | Статические гейты после сборки (0–5) |
| `docs/MONITOR-MODE-TESTERS.md` | Инструкция по monitor mode / инъекции на WCN3990 |
| `CONTRIBUTING.md`, `CHANGELOG.md` | Гайд для контрибьюторов и история версий |

Готовые сборки и метаданные **в git не хранятся** — они публикуются в
[Releases](https://github.com/lixynhay/flop_trinket-mi_kernel/releases) и лежат
в локальной папке дистрибутива рядом с репозиторием:

| Путь | Назначение |
|---|---|
| `AnyKernel3/` | Шаблон упаковки: `anykernel.sh`, `service.sh`, `modules/` (модули + firmware) |
| `AnyKernel3/patch/` | Служебный каталог шаблона AnyKernel3 (не наши патчи) |
| `dist/` | Готовые ZIP-архивы по версиям |
| `artifacts/` | Артефакты сборки: `Image.gz-dtb`, `Image`, `System.map`, `dtbo.img`, `modules/`, `SHA256SUMS*` |
| `patches/` | Метаданные сборки: `HEAD`, git-лог, финальный `trinket_defconfig` |
| `source/` | Снимок исходников `.tar.gz` без `.git`/`out` (для сборки без git) |

> Метаданные нашей сборки (HEAD, git-лог, финальный конфиг) лежат в `patches/`,
> а не в `AnyKernel3/patch/`.

### Что внутри ZIP

```text
FlopKernel_NetHunter_willow_v10_{KSU,NoKSU}.zip
├── anykernel.sh              # устройство, BLOCK=boot, версия
├── Image.gz-dtb              # ядро + 2 базовые DTB
├── dtbo.img                  # оверлей (board-id 34)
├── service.sh                # копия для /data/adb/service.d/
├── modules/
│   ├── module.prop           # version=v10-KSU / v10-NoKSU
│   ├── service.sh            # автозагрузка 88XXau / 8188eu + USB arsenal
│   ├── post-fs-data.sh       # ранняя загрузка wlan.ko + monitor mode
│   ├── enable_monitor.sh     # управление con_mode (WCN3990)
│   ├── recover_wifi.sh       # восстановление Wi-Fi
│   ├── usb_arsenal.sh        # переключение USB-гаджета (configfs)
│   ├── MONITOR-TESTERS.md    # инструкция по monitor mode
│   ├── system/lib/modules/   # 18 .ko (включая wlan.ko)
│   ├── system/lib/firmware/  # 40 файлов прошивок
│   └── vendor/firmware/      # те же 40 (для ueventd)
├── tools/                    # busybox, magiskboot, ak3-core.sh (AnyKernel3)
└── META-INF/                 # updater-script
```

---

## 🧩 Технические детали

### Встроенные драйверы (`=y`)

Подхватывают адаптер сразу при подключении, отдельная загрузка модуля не нужна.

| Опция | Чипсет / адаптеры |
|---|---|
| `CONFIG_MT7601U=y` | MediaTek MT7601U |
| `CONFIG_MT76x0U=y` | MediaTek MT7610U (бэкпорт mt76 из 4.19) |
| `CONFIG_MT76x2U=y` | MediaTek MT7612U (бэкпорт mt76 из 4.19) |
| `CONFIG_RT2800USB=y` | Ralink RT2870/3070/3572/5370/5372/5572 |
| `CONFIG_ATH9K_HTC=y` | Atheros AR9271 / AR7010 |
| `CONFIG_RTL8192CU=y` | Realtek RTL8192CU **и RTL8188CU** |
| `CONFIG_RTL8XXXU=y` | Realtek RTL8192EU, RTL8723AU/BU |

### Модули (`=m`)

| Опция | Модуль | Чипсет |
|---|---|---|
| `CONFIG_88XXAU=m` | `88XXau.ko` | RTL8812AU / 8814AU / 8821AU |
| `CONFIG_RTL8188EU=m` | `8188eu.ko` | RTL8188EUS / ETV |
| `CONFIG_QCA_CLD_WLAN=m` | `wlan.ko` | встроенный **WCN3990** (qcacld-3.0) |

`88XXau` и `8188eu` собраны модулями, потому что при `=y` конфликтуют по общим
символам `rtw_*`. Дублирующиеся `EXPORT_SYMBOL` из `rtl8188eus` удалены.

`wlan.ko` (v9+) — отдельная история: он модулем не из-за конфликта, а чтобы
monitor mode и инъекцию можно было патчить **без перепрошивки boot**. Плата за
это: если модуль не загрузится, Wi-Fi не работает вообще — в ядре драйвера нет.
См. [`docs/MONITOR-MODE-TESTERS.md`](docs/MONITOR-MODE-TESTERS.md) и
`recover_wifi.sh`.

### Прошивки

| Драйвер | Файл |
|---|---|
| mt7601u | `mt7601u.bin` |
| mt76x0u | `mediatek/mt7610u.bin` |
| mt76x2u | `mediatek/mt7662u.bin`, `mediatek/mt7662u_rom_patch.bin` |
| ath9k_htc | `ath9k_htc/htc_9271-1.4.0.fw`, `ath9k_htc/htc_7010-1.4.0.fw` |
| rt2800usb | `rt2870.bin` |
| rtl8192cu | `rtlwifi/rtl8192cufw{,_A,_B,_TMSC}.bin` |

Имена файлов сверены с исходниками драйверов в этом дереве (`MODULE_FIRMWARE` /
`request_firmware` в каждом драйвере). Два неочевидных имени:

- у `mt76x0u` прошивка называется `mediatek/mt7610u.bin` — файла `mt76x0.bin`
  не существует;
- `ath9k_htc` сначала запрашивает `htc_9271-1.4.0.fw` и только при неудаче
  откатывается на устаревший `htc_9271.fw`.

### DTB и `dtbo`

С v3 используется штатная vendor-схема (`CONFIG_BUILD_ARM64_DT_OVERLAY=y`):
`Image.gz-dtb` содержит **две базовые DTB** с `board-id 0/0` и `__symbols__`,
а конфигурация устройства приходит из оверлея в разделе `dtbo`
(`ginkgo-trinket-overlay.dtbo`, `board-id 34`).

Загрузчик матчит оверлей по `msm-id`/`board-id` и накладывает на базу — так же,
как stock. Поэтому `dtbo` **обязателен**: без него база загрузится без
панели и тача.

AnyKernel3 прошивает его автоматически. Вручную:

```sh
fastboot flash dtbo artifacts/dtbo.img
```

### Прочее

- `CONFIG_MAC80211=y`, `MAC80211_LEDS`, `MAC80211_MESH`
- `CONFIG_USB_OTG=y`
- `CONFIG_USB_CONFIGFS=y` + Mass Storage / RNDIS / ECM / ECM-subset / serial / ACM / HID
- `CONFIG_QCA_CLD_WLAN=m` (v9+) — драйвер Wi-Fi как модуль `wlan.ko`, чтобы можно
  было патчить инъекцию без перепрошивки boot
- `CONFIG_MODULE_SIG=y`, но `MODULE_SIG_FORCE`/`MODULE_SIG_ALL` **отключены** —
  ядро не требует подпись модулей.
- Xiaomi-обвязка: `MACH_XIAOMI_TRINKET`, `MACH_XIAOMI_C3J`, `MACH_XIAOMI_F9S`,
  `MI_DETECT`, тачскрины, фонарики, backlight.

---

## ⚠️ Ограничения

- Только **ARM64**. Модули не загрузятся на x86_64-эмуляторе.
- `88XXau` / `8188eu` не встроены в ядро — грузятся через `service.sh`,
  поэтому нужен root-менеджер.
- Встроенные драйверы (`mt76*`, `mt7601u`, `rt2800usb`, `ath9k_htc`,
  `rtl8192cu`, `rtl8xxxu`) требуют перепрошивки ядра — заменой `.ko` их не
  добавить.
- Monitor mode не включается автоматически — нужен ручной `iw ... set type monitor`.
- **WCN3990 (встроенный Wi-Fi) — только 2.4 ГГц.** Прошивка объявляет
  `BandCapability=1`, каналы 5 ГГц недоступны.
- **`con_mode` на WCN3990 переключается только на загрузке.** Запись — полный
  teardown/rebuild драйвера; при живом Android Wi-Fi прошивка падает. Включение
  живёт в `post-fs-data.sh`, а не в `service.sh`.
- **В v9+ без `wlan.ko` Wi-Fi не работает вообще** — драйвер qcacld не встроен в
  ядро. При сбое загрузки модуля: `recover_wifi.sh` → перепрошивка ZIP →
  бэкап boot.
- Инъекция на WCN3990 **не проверена на железе** (blind build).
- Инъекция работает для драйверов на mac80211 (`rtl8xxxu`, `rt2800usb`,
  `ath9k_htc`, `mt76*`). `88XXau`/`8188eu` — standalone-драйверы со своей
  поддержкой monitor/injection.
- MIUI / HyperOS не поддерживаются.

---

## 🙏 Credits

- **[FlopKernel](https://github.com/Flopster101/flop_ginkgo_kernel)** — оригинальная база
  ([Flopster101](https://github.com/Flopster101)).
- **[AkameKernel](https://github.com/Anonym3310)** — [Anonym3310](https://github.com/Anonym3310),
  за наработки по trinket.
- **[aircrack-ng](https://github.com/aircrack-ng/rtl8812au)** — драйвер RTL8812AU (88XXau).
- **[KernelSU Next](https://github.com/rifsxd/KernelSU-Next)** — root-решение.
- **[SUSFS](https://gitlab.com/simonpunk/susfs4ksu)** — [simonpunk](https://gitlab.com/simonpunk).
- **[AnyKernel3](https://github.com/osm0sis/AnyKernel3)** — [osm0sis](https://github.com/osm0sis).
- **[linux-firmware](https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git)** — прошивки.
- **[Kali NetHunter](https://www.kali.org/docs/nethunter/)** — вдохновение и целевая платформа.
- **[kernel-miatoll-nethunter](https://github.com/caturpamunqkas/kernel-miatoll-nethunter)** — mac80211 packet-injection patch (4.14).
- **[ex18a/qcacld-monitor-injection](https://github.com/ex18a/qcacld-monitor-injection)** — рабочий патч monitor mode + инъекции для **WCN3990 / qcacld-3.0** (MIT). Основа `wma_frame_inject.c` и `hdd_mon_hard_start_xmit()` в v9.
- **[flesh91/ticwatch-pro5-nethunter](https://github.com/flesh91/ticwatch-pro5-nethunter)** — независимая проверка monitor mode и инъекции на WCN3990 (TicWatch Pro 5); отчёты о поведении `con_mode` и о том, что live-переключение роняет прошивку.
- **[kimocoder/qualcomm_android_monitor_mode](https://github.com/kimocoder/qualcomm_android_monitor_mode)** — документация по `con_mode=4` для QCACLD на Android.
- **[Wael Hasnaoui](https://medium.com/h7w/they-said-packet-injection-on-qcacld-3-0-was-impossible-i-proved-them-wrong-588fa55ee702)** — первое публичное доказательство инъекции на QCACLD-3.0.

---

## 📄 Лицензия

Ядро распространяется под **GNU General Public License v2.0** — полный текст в
[`COPYING`](https://github.com/lixynhay/flop_trinket-mi_kernel/blob/floppy-unity/COPYING).
Исходный код открыт, изменения приветствуются (см. [`CONTRIBUTING.md`](CONTRIBUTING.md)).

**Оговорка про вендорские бинарники:**

- **Qualcomm** — части платформы trinket (DSP, firmware, techpack) поставляются
  как проприетарные бинарники и не покрыты GPL.
- **Realtek / MediaTek / Atheros** — файлы прошивок в `firmware/` принадлежат
  их производителям и распространяются по отдельным лицензиям
  (см. `linux-firmware`).
- Драйверы `rtl8812au` и `rtl8188eus` — производные от кода Realtek,
  распространяются под GPLv2 с сохранением copyright Realtek.
- Патч инъекции для qcacld-3.0 (`wma_frame_inject.c`, правки `wlan_hdd_main.c`)
  основан на [ex18a/qcacld-monitor-injection](https://github.com/ex18a/qcacld-monitor-injection),
  распространяемом под **MIT**. Copyright (c) ex18a, MIT License — уведомление
  сохранено в шапке `core/wma/src/wma_frame_inject.c`.

Ядро предоставляется **как есть**, без каких-либо гарантий. Вы прошиваете
устройство на свой риск.
