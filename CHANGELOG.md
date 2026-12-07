# Changelog

Все значимые изменения проекта. Формат основан на
[Keep a Changelog](https://keepachangelog.com/ru/1.1.0/),
версии — по [Semantic Versioning](https://semver.org/lang/ru/) с суффиксом
`-nethunter-beta` (pre-release, blind build).

## [Unreleased]

Пока пусто.

## [v10-nethunter-beta] — 2026-12-07

**KernelSU Next переведён на ручной хук.** Kprobes-хук заменён на manual hook:
upstream прямо пишет в Kconfig, что `KSU_KPROBES_HOOK` «should not be used on
kernel below 5.10», а у нас 4.14.357. Функциональность и SUSFS не менялись.

### Changed

- **`CONFIG_KSU_KPROBES_HOOK=y` → `CONFIG_KSU_MANUAL_HOOK=y`** в
  `trinket_defconfig`. Kbuild подтверждает: `-- KernelSU-Next: Hook mode: Manual`.
- Хуки теперь ставятся прямыми вызовами в код ядра, а не через kprobes:
  `ksu_handle_sys_reboot` (`kernel/reboot.c`), `ksu_handle_setresuid`
  (`kernel/sys.c`), `ksu_handle_execveat` (`fs/exec.c`), `ksu_handle_faccessat`
  (`fs/open.c`), `ksu_handle_stat` (`fs/stat.c`), `ksu_handle_sys_read`
  (`fs/read_write.c`). Это стабильнее на 4.14, где kprobes на части путей
  работает ненадёжно.
- **Gate 6** в `gate_check.sh`: проверяет выбранный режим хука, наличие всех
  hook-сайтов в исходниках и символы `ksu_handle_*` + `susfs_init` в `vmlinux`.

### Notes

- **Версия KernelSU Next не менялась — и это осознанно.** Вендорный код в
  `drivers/kernelsu` — это **tip ветки `legacy`**, а не тег `v3.4.0-legacy`.
  Сравнение с upstream-тарболами:

  | Ref | Совпало | Отличий | Нет в upstream |
  |---|---|---|---|
  | `v3.4.0-legacy` | 36 | 43 | 62 |
  | `v3.4.1` | 12 | 56 | 73 |
  | `v3.4.2` | 14 | 56 | 71 |
  | `legacy` (ветка) | **128** | **13** | **0** |

  Все 13 отличий от ветки — это **SUSFS-интеграция** (`#ifdef CONFIG_KSU_SUSFS`
  в `core/init.c`, `supercall/*`, `hook/setuid_hook.c`,
  `feature/kernel_umount.c`, `selinux/*`) плюс строки версии в `Kbuild`.
  Откат на `v3.4.0-legacy` был бы даунгрейдом и снёс бы все SUSFS-патчи.
- `setup.sh` из upstream **не применялся**: он делает `git clone` и
  `ln -sf ... kernelsu`, а у нас `drivers/kernelsu` — реальный каталог под git
  (153 файла); симлинк создался бы внутри него. Плюс аргумент `legacy`
  трактуется скриптом как `<commit-or-tag>` и сделал бы `git checkout legacy`
  (tip ветки), то есть ничего не изменил бы.
- Символы `KSU_MANUAL_HOOK`/`KSU_KPROBES_HOOK` определены в
  `drivers/su_variants.Kconfig`, а в `drivers/kernelsu/kernel/Kconfig` они
  закомментированы намеренно — иначе было бы дублирование определений.

### Verified

- Оба варианта: `ALL GATES PASSED`, включая новый Gate 6.
- `CONFIG_KSU_MANUAL_HOOK=y`, `# CONFIG_KSU_KPROBES_HOOK is not set`,
  12 символов `CONFIG_KSU_SUSFS*` сохранены.
- В `vmlinux` присутствуют все `ksu_handle_*` и `susfs_init`; строк,
  связывающих KSU с kprobes, — 0.
- Версия в образе: `v3.4.2-legacy`.
- `wlan.ko` без изменений (5 836 224 B) — monitor mode и инъекция не затронуты.

## [v9-nethunter-beta] — 2026-12-07

**Monitor mode и инъекция на встроенном WCN3990.** Встроенный Wi-Fi
(Redmi Note 8/8T, `qcacld-3.0`) теперь умеет работать в monitor mode и слать
management-кадры. Драйвер вынесен в модуль `wlan.ko` и пропатчен.

Ключевое ограничение: **`con_mode` переключается только на загрузке.** Запись
`/sys/module/wlan/parameters/con_mode` — не флаг, а полный синхронный
teardown/rebuild драйвера (`pld_idle_shutdown` → restart). Если Android Wi-Fi
уже поднят, прошивка WCN3990 падает; иногда лечится только перезагрузкой.
Это подтверждено независимо на двух устройствах с этим чипом.

### Added

- **`CONFIG_QCA_CLD_WLAN=m`** — qcacld-3.0 собирается как `wlan.ko` вместо
  встроенного в ядро драйвера. Позволяет менять/патчить драйвер без перепрошивки
  boot.
- **Патч инъекции** (`core/wma/src/wma_frame_inject.c`): mgmt-кадры уходят через
  `wmi_mgmt_unified_cmd_send` от имени скрытого STA-vdev, созданного штатным
  `hdd_open_adapter()`/`hdd_start_adapter()`. Прошивка молча дропает mgmt-TX с
  monitor-vdev, поэтому нужен именно скрытый vdev.
- **`wlan_mon_drv_ops.ndo_start_xmit`** — у monitor-интерфейса появился TX-путь;
  раньше его не было («doesnot Tx» в коде драйвера).
- **`enable_monitor.sh`** — управление `con_mode`: `boot`/`on`/`off`/`status`/
  `persist on|off`. Запись в фоне с таймаутом 45 с (запись умеет висеть в
  uninterruptible sleep), без `ip link down` перед записью.
- **`post-fs-data.sh`** — ранняя точка: грузит `wlan.ko` и применяет monitor
  **до** старта `system_server`/`WifiService`.
- **`recover_wifi.sh`** — восстановление: диагностика, сброс `con_mode`,
  повторный `insmod`, перезапуск Wi-Fi. Ничего не удаляет по умолчанию.
- **Gate 5** в `gate_check.sh`: проверяет `=m`, наличие `wlan.ko`, символ
  `wma_inject_frame_via_vdev`, vermagic модуля и что monitor не скомпилирован
  «наружу».
- **`docs/MONITOR-MODE-TESTERS.md`** — инструкция для тестеров.

### Changed

- `anykernel.sh` (`kernel.string`) и `modules/module.prop` → `v9` /
  `versionCode=9`.
- `vmlinux` уменьшился на ~3.5 МБ: qcacld больше не встроен в ядро.

### Fixed

- **Портирование патча на qcacld 5.2.022.12B.** Исходный патч писался под другую
  версию, пришлось поправить три места:
  - `adapter->session_id` → `adapter->vdev_id` (в этой версии поле переименовано);
  - заголовок перенесён в `inc/`, а не `core/wma/inc/`: второй каталог **не
    входит в include-путь** сборки, иначе `fatal error: wma_frame_inject.h file
    not found`;
  - `struct hdd_minimal_radiotap_header` объявлен локально — подключение
    `<net/ieee80211_radiotap.h>` конфликтует по `IEEE80211_CHAN_*` с макросами,
    приходящими через `wma.h`.
- **Скрытый vdev создаётся в process-context**, в `__hdd_mon_open()`, а не в
  `ndo_start_xmit()`: последний выполняется в atomic-контексте, где нельзя
  вызывать `hdd_open_adapter()` (он берёт RTNL).
- **Защита от live-переключения.** `enable_monitor.sh` отказывается менять
  `con_mode` при `sys.boot_completed=1`, если не передан явный `--live`. Это
  прямое следствие того, что живая смена режима роняет прошивку WCN3990.

### Notes

- Патч инъекции основан на
  [ex18a/qcacld-monitor-injection](https://github.com/ex18a/qcacld-monitor-injection)
  (**MIT**). Уведомление об авторских правах сохранено в шапках
  `core/wma/src/wma_frame_inject.c` и `inc/wma_frame_inject.h`.

### Verified

- Оба варианта: `ALL GATES PASSED`, включая Gate 5.
- `wlan.ko` = 5 836 224 B, vermagic `4.14.357 SMP preempt mod_unload modversions
  aarch64`, `wma_inject_frame_via_vdev` определён (`T`), не undefined.
- `strings wlan.ko` не содержит `Monitor mode not supported` → monitor
  скомпилирован.
- В `vmlinux` нет ни одного символа qcacld — подтверждает, что драйвер живёт
  только в модуле.
- ZIP-архивы проходят `unzip -t`, содержат 18 `.ko` (включая `wlan.ko`) и все
  скрипты.

### Known issues

- **Только 2.4 ГГц** — прошивка объявляет `BandCapability=1`.
- **Live-переключение `con_mode` ненадёжно** — меньше половины попыток проходят
  чисто; для тестов только «записать → ребут».
- **Без `wlan.ko` Wi-Fi не работает вообще**: в v9 драйвера в ядре нет.
  При сбое загрузки модуля — `recover_wifi.sh`, перепрошивка ZIP или бэкап boot.
- Инъекция не проверена на реальном устройстве (blind build).

## [v8-nethunter-beta] — 2026-12-07

**USB Gadget Arsenal.** Ядро теперь умеет притворяться не только клавиатурой и
USB-Ethernet, но и флешкой, RNDIS/ECM-сетью и последовательным портом. В
`configfs` добавлены функции `mass_storage`, `rndis`, `ecm`, `ecm_subset`,
`serial` и `acm`; в AnyKernel3 — скрипт `usb_arsenal.sh`, который переключает
наборы функций на лету и умеет применять режим при загрузке.

### Added

- **`CONFIG_USB_CONFIGFS_MASS_STORAGE`** — Mass Storage gadget (`lun.0/file`).
- **`CONFIG_USB_CONFIGFS_RNDIS`** — RNDIS Ethernet (Windows host).
- **`CONFIG_USB_CONFIGFS_ECM` / `ECM_SUBSET`** — CDC-ECM / CDC-Subset
  (Linux/macOS host).
- **`CONFIG_USB_CONFIGFS_SERIAL` / `ACM`** — последовательный порт
  (`/dev/ttyGS0`).
- **`usb_arsenal.sh`** в AnyKernel3: режимы `hid`,
  `rndis,hid,mass_storage`, `ecm,hid,mass_storage`, `mass_storage`, `serial`,
  `acm`; команды `status`/`on`/`off`/`img`/`net`/`persist`/`nopersist`/`hal`;
  remount `/config` в rw, образ `/data/local/tmp/usb_storage.img` (512 МБ,
  FAT32 при наличии `mkfs.vfat`), настройка `rndis0`/`ecm0`
  (`192.168.42.129/24`, DHCP через `dnsmasq`), boot-keyboard report descriptor
  для HID.
- **`service.sh`** применяет сохранённый режим при загрузке (если задан
  `usb_arsenal.sh persist <режим>`).
- **Gate 4** в `gate_check.sh`: проверяет, что все USB-configfs-символы `=y`,
  объекты функций собраны, а `fsg_bind`/`rndis_bind`/`ecm_bind`/`geth_bind`/
  `acm_bind`/`gser_bind`/`hidg_bind` встроены в `vmlinux`.

### Changed

- `anykernel.sh` (`kernel.string`) и `modules/module.prop` обновлены до
  `v8` / `versionCode=8`.
- В `trinket_defconfig` и `trinket_defconfig_noksu` добавлены 5 символов
  `USB_CONFIGFS_*`; скрытые `USB_F_*` подтягиваются через `select`.

### Verified

- Оба варианта: `ALL GATES PASSED`, включая новый Gate 4.
- Паритет KSU↔NoKSU: различаются только символы `CONFIG_KSU*`; все
  USB-arsenal-символы присутствуют в обоих `resolved.config`.
- `vmlinux` вырос на 401 символ, все они относятся к USB-гаджету
  (`fsg_*`, `rndis_*`, `ecm_*`, `geth_*`, `acm_*`, `gser_*`, дескрипторы);
  удалённых символов 0.
- ZIP-архивы проходят `unzip -t`, содержат по 17 `.ko` и `usb_arsenal.sh`;
  образ внутри ZIP совпадает по sha256 с артефактом.
- Учтены особенности configfs 4.14: serial-функция называется `gser`, а не
  `serial`; HID требует `report_desc`/`report_length` до bind;
  `gether_set_ifname` принимает только шаблон ровно с одним `%d`.

## [v7-nethunter-beta] — 2026-12-07

**Инъекция Wi-Fi кадров.** В `mac80211` применён NetHunter-патч: кадры можно
слать из monitor-интерфейса (`aireplay-ng`, `mdk4`, `hcxdumptool`), не
отключая штатный Wi-Fi, и менять канал monitor-интерфейса при поднятом обычном
интерфейсе. Конфиг не менялся: KSU и NoKSU собраны теми же defconfig, что в v6,
и прошли `gate_check.sh` целиком.

Патч взят из
[`caturpamunqkas/kernel-miatoll-nethunter`](https://github.com/caturpamunqkas/kernel-miatoll-nethunter)
(`patches/4.14/add-wifi-injection.patch`, писался под 4.14.336) и адаптирован
под 4.14.357. Смещения в хунках большие, поэтому применено
`patch -p1 --fuzz=3`, а не `git apply`; все хунки легли без `FAILED`, код в
них семантически совпадает с upstream.

### Added

- **Инъекция кадров в monitor mode** (`net/mac80211/tx.c`): кадры из
  monitor-интерфейса помечаются `IEEE80211_TX_CTL_INJECTED` — для них
  отключается `NO_ACK`-ожидание, пропускается перенумерация sequence-номеров
  в `ieee80211_tx_h_sequence`, а в `ieee80211_xmit` не перезаписывается
  QoS-заголовок.
- **Смена канала monitor-интерфейса при поднятом обычном интерфейсе**
  (`net/mac80211/cfg.c`): из `ieee80211_set_monitor_channel` убрано условие
  `local->open_count == local->monitors`.
- **Снят `-EBUSY`** в `cfg80211_set_monitor_channel`
  (`net/wireless/chan.c`) при наличии non-monitor интерфейса.
- **Инъекция для USB-драйверов** `rtl8187` (`rtl818x/rtl8187/dev.c`) и
  `zd1211rw` (`zdas/zd1211rw/zd_mac.c`). В текущем конфиге
  `CONFIG_RTL8187`/`CONFIG_ZD1211RW` выключены, поэтому их код не
  компилируется — изменения носят задел на будущее и на сборку не влияют.
- Раздел про инъекцию в `README.md` (`aireplay-ng --test`), строка в таблице
  фич, ограничение про mac80211-драйверы и credit на источник патча.

### Changed

- **Линковка — GNU `ld`, а не LLD.** Первый прогон с `ld.lld` дал `vmlinux`
  на ~900 КБ больше при идентичном конфиге: рост целиком в `.strtab`
  (+635 КБ, имена символов ELF, в рантайм не грузятся) и `.rodata` (+272 КБ).
  Перелинковка `aarch64-linux-gnu-ld` 2.47 дала `vmlinux` ровно как в v6
  (54 098 736 B для KSU), `.text` совпадает байт-в-байт.
- `anykernel.sh` (`kernel.string`) и `modules/module.prop` обновлены до
  `v7` / `versionCode=7`.
- Модули `.ko` собираются отдельно под каждый вариант, как в v6: при
  `CONFIG_MODULE_SIG=y` у сборок свой signing key, поэтому `.ko` из KSU и
  NoKSU побайтово различаются.

### Fixed

- Ничего функционального не ломалось; правок в существующей логике нет, кроме
  перечисленных выше снятых ограничений mac80211.

### Verified

- Оба варианта: `ALL GATES PASSED` — DTB/DTBO валидны (`msm-id` 394,
  `board-id` 34), vermagic всех 17 модулей = `4.14.357`, 7 built-in Wi-Fi
  драйверов на месте, `88XXau.ko`/`8188eu.ko` присутствуют.
- Патч вкомпилирован: `cfg80211_set_monitor_channel` 121 → 104 инструкций
  (убрана проверка `-EBUSY`), `ieee80211_xmit` 72 → 76 (добавлен guard
  monitor-режима); символы сдвинулись, `.text` по размеру не изменился.
- Паритет конфигов KSU↔NoKSU: различаются только 15 символов `CONFIG_KSU*`,
  лишних опций в NoKSU нет. Конфиги побайтово совпадают с `resolved.config`
  из v6.
- Артефакты: KSU — `vmlinux` 54 098 736 B, `Image.gz-dtb` 18 628 225 B;
  NoKSU — `vmlinux` 53 803 368 B, `Image.gz-dtb` 18 566 427 B.
- ZIP-архивы проходят `unzip -t`, содержат по 17 `.ko`; образ внутри ZIP
  совпадает по sha256 с артефактом сборки.

## [v6-nethunter-beta] — 2026-12-07

Ядро теперь выпускается в двух вариантах — **KSU** (со встроенным KernelSU
Next + SUSFS) и **NoKSU** (без встроенного KSU, рут ставится Magisk'ом).
Варианты **функционально идентичны**: те же драйверы, те же 40 прошивок,
ZRAM + ZSWAP, WireGuard, USB Ethernet, BadUSB. Обе сборки сделаны с нуля
(`rm -rf out` перед каждой) и прошли `gate_check.sh` целиком.

> Root нужен **в обоих** вариантах: NetHunter-функции требуют прав на
> `insmod` (`88XXau`/`8188eu`) и `iwconfig`/`iw`. NoKSU — это не «без рута»,
> а «рут ставите сами».

### Added

- **Вариант `NoKSU`** — конфиг
  `arch/arm64/configs/vendor/trinket_defconfig_noksu` плюс make-совместимый
  симлинк `trinket_noksu_defconfig` (make ищет базовый конфиг правилом
  `%_defconfig`, поэтому `trinket_defconfig_noksu` напрямую не находится).
  Файл — **побайтовая копия** `trinket_defconfig` минус ровно 14 строк
  `CONFIG_KSU*`; никаких других изменений. В `vmlinux` нет ни символов, ни
  строк `ksu_`/`susfs_` (KSU: 324 символа, NoKSU: 0).
- Раздел **«Выбор версии»** в `README.md`: какой вариант под какую версию
  Android, как отличить сборки по `kallsyms`, почему root обязателен в обоих
  и почему нельзя ставить Magisk поверх KSU (и наоборот).
- Отдельные ZIP-архивы: `FlopKernel_NetHunter_willow_v6_KSU.zip` и
  `FlopKernel_NetHunter_willow_v6_NoKSU.zip`.

### Changed

- `anykernel.sh` (`kernel.string`) и `modules/module.prop` обновлены до
  `v6` / `versionCode=6`; суффикс `-KSU` / `-NoKSU` в `version`.
- `trinket_defconfig` не тронут — он остаётся базой для варианта KSU.

### Not changed

- Никаких рискованных твиков: WALT, тайминги памяти, губернаторы частот и
  прочие оптимизации не добавлялись и не менялись. Без реального устройства
  для тестов стабильность таких правок не гарантируется, поэтому конфиг
  остаётся стандартным.

## [v5-nethunter-beta] — 2026-12-07

Аудит NetHunter-части конфига и полировка. Найдены и закрыты два реальных
пробела: WireGuard и ZSWAP были выключены, хотя код лежал в дереве.

### Added

- **WireGuard `1.0.20220627`** — встроен в ядро (`CONFIG_WIREGUARD=y`).
  Бэкпорт уже был в `drivers/net/wireguard/` и подключён в
  `drivers/net/Makefile`, но символ никогда не включали.
- **ZSWAP** — включён вместе с зависимостями: `CONFIG_FRONTSWAP=y`,
  `CONFIG_ZSWAP=y`, `CONFIG_ZPOOL=y`, `CONFIG_ZBUD=y`. `ZBUD` обязателен:
  `mm/zswap.c` по умолчанию использует пул `zbud`, а `select ZPOOL` бэкенд
  не тянет.
- **Прошивки продублированы в `/vendor/firmware`** — все 40 файлов теперь
  лежат и в `modules/system/lib/firmware/`, и в `modules/vendor/firmware/`.
  Причина: ядро ищет в `/lib/firmware`, а на Android запрос перехватывает
  `ueventd` и смотрит в `firmware_directories` (`/vendor/firmware`,
  `/system/etc/firmware`). Добавлено аддитивно, ничего не удалено.
- `CONTRIBUTING.md` и `CHANGELOG.md`.

### Changed

- `README.md` переписан как пользовательская документация: установка,
  проверка, troubleshooting, сборка из исходников, структура проекта.
- Снимок `source/linux-4.14.357-trinket-src.tar.gz` пересобран под v5
  (82 138 записей, `trinket_defconfig` побайтово совпадает с деревом).
- К релизу добавлен ассет с исходниками (5 файлов вместо 4).

### Fixed

- **WireGuard не работал в v4** — модуль был собран, но недоступен: символ
  `CONFIG_WIREGUARD` оставался выключенным. Теперь 154 символа `wg_*` и
  строка `WireGuard 1.0.20220627 loaded` в образе.
- **ZSWAP не работал в v4** — `late_initcall(init_zswap)` отваливался без
  бэкенда пула. Теперь `init_zswap`, `zbud_zpool_create`, `zs_zpool_create`
  присутствуют в `vmlinux`.
- Уточнены имена символов в проверках: в 4.14 нет `CONFIG_USB_CDC_ETHER` и
  `CONFIG_USB_NET_ASIX` — это `USB_NET_CDCETHER` и `USB_NET_AX8817X`
  (оба уже были `=y`); HID-гаджет инициализируется через `hidmod_init`,
  а не `f_hid_init`.

### Verified (без изменений)

- USB Ethernet: `USB_USBNET=y`, `USB_NET_CDCETHER=y`, `USB_NET_AX8817X=y`,
  `USB_NET_AX88179_178A=y`.
- BadUSB: `USB_CONFIGFS_F_HID=y`, `USB_F_HID=y`, `CONFIGFS_FS=y`,
  `USB_GADGET=y`.
- ZRAM/ZSMALLOC: `CONFIG_ZRAM=y`, `CONFIG_ZSMALLOC=y`.
- Прошивки: `mt7601u.bin`, `mediatek/mt7610u.bin`, `mediatek/mt7662u*.bin`,
  `ath9k_htc/htc_9271-1.4.0.fw`, `ath9k_htc/htc_7010-1.4.0.fw`, `rt2870.bin`,
  `rtlwifi/rtl8192cufw*.bin` — все на месте.
- `dtbo.img` байт-в-байт совпадает с v4 (DTS не менялся).

## [v4-nethunter-beta] — 2026-12-06

### Added

- **KernelSU Next + SUSFS v2.2.0** — включены в defconfig:
  `CONFIG_KSU_NEXT=y`, `CONFIG_KSU=y`, `CONFIG_KSU_KPROBES_HOOK=y`,
  `CONFIG_KPROBES=y`, `CONFIG_KSU_SUSFS=y` и полный набор SUSFS-подфункций
  (`SUS_PATH`, `SUS_MOUNT`, `SUS_KSTAT`, `TRY_UMOUNT`, `SPOOF_UNAME`,
  `SPOOF_CMDLINE_OR_BOOTCONFIG`, `OPEN_REDIRECT`, `SUS_MAP`, `SUS_MEMFD`).
  Код обоих компонентов уже лежал в дереве — добавлены только строки конфига,
  исходники не менялись.
- Блок «Совместимость» в описании релиза: ginkgo и willow используют общий
  trinket DTS и одинаковые `board-id 34` / `msm-id 394 0x10000`.

### Changed

- Пересобран ZIP v4 с ядром, содержащим `kernelsu_init` и `susfs_init`.

### Fixed

- Root-решение в v3 отсутствовало: `CONFIG_KPROBES` был выключен, из-за чего
  kprobes-хук KernelSU не собирался.

## [v3-nethunter-beta] — 2026-12-06

Первая публичная blind build.

### Added

- **Vendor DTB схема** (`CONFIG_BUILD_ARM64_DT_OVERLAY=y`): `Image.gz-dtb`
  с двумя базовыми DTB (`board-id 0/0`, `__symbols__`) + отдельный
  `dtbo.img` с оверлеем `ginkgo-trinket-overlay` (`board-id 34`).
- **AnyKernel3-упаковка**: `anykernel.sh` с `device.name1=willow` и
  `device.name2=ginkgo`, автоматическая прошивка `boot` и `dtbo`.
- **Встроенные драйверы внешнего Wi-Fi** (`=y`): `MT7601U`, `MT76x0U`,
  `MT76x2U` (бэкпорт mt76 из Linux 4.19), `RT2800USB`, `ATH9K_HTC`,
  `RTL8192CU` (включая RTL8188CU), `RTL8XXXU`.
- **Модули** (`=m`): `88XXau.ko` (RTL8812AU/8814AU/8821AU) и `8188eu.ko`
  (RTL8188EUS/ETV). Автозагрузка через `service.sh` с логированием.
- **Комплект прошивок** для всех встроенных драйверов.
- `gate_check.sh` — статические гейты после сборки (артефакты, DTB, `dtbo`,
  vermagic модулей, наличие драйверов в `vmlinux`).

### Changed

- `ath9k`: HTC-хелперы переименованы, чтобы не конфликтовать с символами
  `qca-wifi-host-cmn`.
- `soc: qcom/ssr`: при сбое SSR теперь `WARN`, а не panic.

### Fixed

- `battery_saver`: исправлен прототип и подключение `cmdline`.
- `arm64: dts: qcom: trinket`: убраны ссылки на несуществующие `cdc_dmic`
  GPIO.

[v10-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v10-nethunter-beta
[v9-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v9-nethunter-beta
[v8-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v8-nethunter-beta
[v7-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v7-nethunter-beta
[v6-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v6-nethunter-beta
[v5-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v5-nethunter-beta
[v4-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v4-nethunter-beta
[v3-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v3-nethunter-beta
