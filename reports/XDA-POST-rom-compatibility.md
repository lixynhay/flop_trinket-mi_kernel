# XDA / 4PDA post — ROM compatibility section

Ready to paste into the release thread. Not published on the site.

---

## EN (XDA)

**ROM compatibility — read before flashing**

This kernel replaces the kernel and DTB inside your ROM's `boot` image, flashes
`dtbo`, and installs a systemless module into `/data/adb`. It does not modify
`system` or `vendor` and does not patch `vbmeta`. It therefore inherits your
ROM's userspace and vendor kernel modules.

**Two conditions decide whether it works at all.** Check them first:

```sh
adb shell uname -r     # must be 4.14.357
```

1. **Kernel version (`vermagic`) must match `4.14.357`.** Vendor modules are
   version-tagged; from a different kernel they refuse to load
   (`version magic ... should be ...`).
2. **The ROM must be built with `CONFIG_MODVERSIONS=y`.** This kernel has it on
   and `MODULE_FORCE_LOAD` off, so a module built without the `__versions`
   section is rejected outright (`kernel/module.c:1297-1298`). Note that the
   stock `trinket-perf_defconfig` has `MODVERSIONS` **off** — so a ROM built from
   it unmodified will have modules that do not match.

| ROM | Status | Why |
|---|---|---|
| AOSP 11-13 (dynamic partitions) | Architecturally compatible | dm-linear / dm-verity / dm-crypt built in; PSI, memcg, zram, binderfs, F2FS/ext4/overlayfs enabled — subject to the two conditions above |
| AOSP 14-17 (dynamic partitions) | Architecturally compatible | same 4.14 kernel, same option set, same conditions |
| LineageOS, crDroid, PixelExperience, Project Infinity X | Recommended (AOSP vendor) | usually built from a fork of the stock trinket tree, so vermagic and the module config match |
| AOSP ROM on EROFS / SquashFS | Supported from v14 | `CONFIG_EROFS_FS=y`, `CONFIG_SQUASHFS=y` since v14; v13 could not mount them |
| ROM verifying AVB through `vbmeta` | May fail to mount | `DM_VERITY_AVB` and `DM_ANDROID_VERITY` are off |
| **MIUI / HyperOS and their ports** | **Not supported (bootloop risk)** | vendor module CRCs, MIUI-specific kernel interfaces, AVB/dm-verity keyed to the stock kernel |

MIUI and HyperOS are not a "maybe". The modules in `/vendor/lib/modules` are
built against the stock MIUI kernel, and with `MODVERSIONS` their symbol CRCs do
not match this kernel, so they refuse to load. On top of that, MIUI's thermal,
charging and performance pieces live in vendor modules that expect the stock
kernel's own interfaces.

Before flashing, check your ROM:

```sh
adb shell uname -r
adb shell getprop ro.build.version.release
adb shell ls /dev/block/by-name | grep -i super
adb shell cat /proc/filesystems | grep -E 'erofs|f2fs|ext4'
```

If `uname -r` is not `4.14.357`, the vendor modules most likely will not match.
EROFS and SquashFS images are supported from v14 on.

Full details: https://lixynhay.github.io/flop_trinket-mi_kernel/rom-compatibility/

---

## RU (4PDA)

**Совместимость с прошивками — прочитать перед прошивкой**

Ядро заменяет kernel и DTB внутри `boot` прошивки, прошивает `dtbo` и
устанавливает systemless-модуль в `/data/adb`. Разделы `system` и `vendor` не
изменяются, `vbmeta` не патчится. Ядро наследует userspace и вендорные модули
прошивки.

**Два условия решают, заработает ли вообще.** Проверьте их заранее:

```sh
adb shell uname -r     # должно быть 4.14.357
```

1. **Версия ядра (`vermagic`) должна совпадать с `4.14.357`.** Вендорные модули
   привязаны к версии; с другого ядра они откажутся грузиться
   (`version magic ... should be ...`).
2. **Прошивка должна быть собрана с `CONFIG_MODVERSIONS=y`.** У нас он включён,
   а `MODULE_FORCE_LOAD` выключен, поэтому модуль без секции `__versions`
   отбрасывается сразу (`kernel/module.c:1297-1298`). Учтите: стоковый
   `trinket-perf_defconfig` имеет `MODVERSIONS` **выключенным** — прошивка,
   собранная на нём без изменений, получит несовместимые модули.

| Прошивка | Статус | Почему |
|---|---|---|
| AOSP 11-13 (динамические разделы) | Архитектурно совместимо | dm-linear / dm-verity / dm-crypt вкомпилированы; PSI, memcg, zram, binderfs, F2FS/ext4/overlayfs включены — при выполнении двух условий выше |
| AOSP 14-17 (динамические разделы) | Архитектурно совместимо | то же ядро 4.14, тот же набор опций, те же условия |
| LineageOS, crDroid, PixelExperience, Project Infinity X | Рекомендуется (AOSP vendor) | обычно собираются из форка стокового дерева trinket, поэтому vermagic и конфиг модулей совпадают |
| AOSP-прошивка на EROFS / SquashFS | Поддерживается с v14 | `CONFIG_EROFS_FS=y`, `CONFIG_SQUASHFS=y` с v14; v13 их не монтировал |
| Прошивка с проверкой AVB через `vbmeta` | Может не смонтировать разделы | `DM_VERITY_AVB` и `DM_ANDROID_VERITY` выключены |
| **MIUI / HyperOS и их порты** | **Не поддерживается (риск бутлупа)** | CRC вендорных модулей, MIUI-специфичные интерфейсы ядра, AVB/dm-verity с ключами стокового ядра |

MIUI и HyperOS — не «может быть». Модули из `/vendor/lib/modules` собраны
против стокового MIUI-ядра, а при `MODVERSIONS` их CRC символов не совпадут с
этим ядром, и они откажутся загружаться. Вдобавок термалка, зарядка и
производительность в MIUI живут в вендорных модулях, которые ожидают
собственные интерфейсы стокового ядра.

Перед прошивкой проверьте свой ROM:

```sh
adb shell uname -r
adb shell getprop ro.build.version.release
adb shell ls /dev/block/by-name | grep -i super
adb shell cat /proc/filesystems | grep -E 'erofs|f2fs|ext4'
```

Если `uname -r` не `4.14.357` — вендорные модули, скорее всего, не подойдут.
Образы EROFS и SquashFS поддерживаются начиная с v14.

Подробности: https://lixynhay.github.io/flop_trinket-mi_kernel/rom-compatibility/
