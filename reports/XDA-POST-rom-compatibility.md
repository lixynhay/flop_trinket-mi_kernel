# XDA / 4PDA post — ROM compatibility section

Ready to paste into the release thread. Not published on the site.

---

## EN (XDA)

**ROM compatibility**

This kernel replaces only the kernel inside your ROM's `boot` image. It does not
touch `system`, `vendor` or `data`, so it inherits the ROM's userspace and its
vendor kernel modules.

| ROM | Status | Why |
|---|---|---|
| AOSP 11-13 (dynamic partitions) | Architecturally compatible | dm-linear / dm-verity / dm-crypt built in; PSI, memcg, zram, binderfs enabled |
| AOSP 14-17 (dynamic partitions) | Architecturally compatible | same 4.14 kernel, same option set; the device uses neither GKI nor vendor_boot |
| LineageOS, crDroid, PixelExperience, Project Infinity X | Recommended (AOSP vendor) | built from the same trinket tree, vendor modules match |
| AOSP ROM on EROFS | Needs a rebuild | `CONFIG_EROFS_FS` is off in this build |
| **MIUI / HyperOS and their ports** | **Not supported (bootloop risk)** | vendor module CRCs (`CONFIG_MODVERSIONS`), MIUI-specific kernel interfaces, AVB/dm-verity keyed to the stock kernel |

MIUI and HyperOS are not a "maybe": the vendor modules in
`/vendor/lib/modules` are built against the stock MIUI kernel, and with
`CONFIG_MODVERSIONS=y` their symbol CRCs will not match this kernel. They will
refuse to load.

Before flashing, check your ROM:

```sh
adb shell getprop ro.build.version.release
adb shell ls /dev/block/by-name | grep -i super
adb shell cat /proc/filesystems | grep -E 'erofs|f2fs|ext4'
```

If `erofs` shows up and your ROM uses EROFS images, this build will not boot —
tell me and I will enable it.

Full details: https://lixynhay.github.io/flop_trinket-mi_kernel/rom-compatibility/

---

## RU (4PDA)

**Совместимость с прошивками**

Ядро заменяет только ядро внутри `boot` прошивки. `system`, `vendor` и `data`
не трогаются, поэтому ядро наследует userspace и вендорные модули прошивки.

| Прошивка | Статус | Почему |
|---|---|---|
| AOSP 11-13 (динамические разделы) | Архитектурно совместимо | dm-linear / dm-verity / dm-crypt вкомпилированы; PSI, memcg, zram, binderfs включены |
| AOSP 14-17 (динамические разделы) | Архитектурно совместимо | то же ядро 4.14, тот же набор опций; устройство не использует GKI и vendor_boot |
| LineageOS, crDroid, PixelExperience, Project Infinity X | Рекомендуется (AOSP vendor) | собраны из того же дерева trinket, вендорные модули совпадают |
| AOSP-прошивка на EROFS | Нужна пересборка | `CONFIG_EROFS_FS` в этой сборке выключен |
| **MIUI / HyperOS и их порты** | **Не поддерживается (риск бутлупа)** | CRC вендорных модулей (`CONFIG_MODVERSIONS`), MIUI-специфичные интерфейсы ядра, AVB/dm-verity с ключами стокового ядра |

MIUI и HyperOS — не «может быть». Модули из `/vendor/lib/modules` собраны
против стокового MIUI-ядра, а при `CONFIG_MODVERSIONS=y` их CRC символов не
совпадут с этим ядром, и они откажутся загружаться.

Перед прошивкой проверьте свой ROM:

```sh
adb shell getprop ro.build.version.release
adb shell ls /dev/block/by-name | grep -i super
adb shell cat /proc/filesystems | grep -E 'erofs|f2fs|ext4'
```

Если в списке ФС есть `erofs`, а образы прошивки в EROFS — эта сборка не
загрузится. Напишите, включу опцию.

Подробности: https://lixynhay.github.io/flop_trinket-mi_kernel/rom-compatibility/
