# Changelog

Все значимые изменения проекта. Формат основан на
[Keep a Changelog](https://keepachangelog.com/ru/1.1.0/),
версии — по [Semantic Versioning](https://semver.org/lang/ru/) с суффиксом
`-nethunter-beta` (pre-release, blind build).

## [Unreleased]

Пока пусто.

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

[v5-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v5-nethunter-beta
[v4-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v4-nethunter-beta
[v3-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v3-nethunter-beta
