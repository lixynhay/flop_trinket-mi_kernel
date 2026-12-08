# Совместимость с прошивками

Ядро ставится поверх **штатного `boot`** прошивки. Разделы `system` и `vendor`
не изменяются; `dtbo` перезаписывается, а в `/data` устанавливается
systemless-модуль (см. ниже). Поэтому совместимость определяется тремя вещами:
какие возможности ядра нужны userspace, совпадают ли вендорные модули с этим
ядром и какие файловые системы использует прошивка.

**Это не «100 % работает».** Сборка blind: на устройстве не проверялась.
Формулировки ниже — «архитектурно совместимо» и «ожидается работа», а не
гарантия.

---

## Что именно делает ZIP

Архив собран на AnyKernel3 и делает три вещи:

```sh
# anykernel.sh
BLOCK=boot;            # A-only, без A/B-слотов
IS_SLOT_DEVICE=0;
dump_boot;             # распаковать boot прошивки
write_boot;            # заменить kernel + DTB, собрать обратно
```

1. **Заменяет ядро и DTB внутри `boot`.** Ramdisk не патчится: правок
   `init.rc`, `fstab` и прочего нет — остаётся ramdisk прошивки.
2. **Прошивает `dtbo`.** `write_boot` вызывает `flash_generic dtbo`
   (`tools/ak3-core.sh:643`), и `dtbo.img` лежит в архиве. Отдельный раздел
   `dtbo` действительно перезаписывается.
3. **Ставит systemless-модуль в `/data`.** После записи boot архив монтирует
   `/data` и копирует `modules/` в `/data/adb/modules/flop_nethunter`, а
   `service.sh` — в `/data/adb/service.d` (`anykernel.sh:49-64`). Именно так
   доставляются `wlan.ko`, драйверы Realtek и скрипты.

Что при этом **не** происходит:

- **`fstab` не поставляется.** Разметка и точки монтирования берутся из
  прошивки.
- **Разделы `system` и `vendor` не изменяются.** Модули ядра из
  `vendor/lib/modules` остаются родными для прошивки.
- **`vbmeta` не патчится.** `PATCH_VBMETA_FLAG=auto` означает «не трогать»,
  если флаг не задан явно (`tools/ak3-core.sh:468-472`).

---

## Условия, при которых совместимость выполняется

Это главный раздел. Если условия не выполняются, ядро либо не загрузит
вендорные модули прошивки, либо не смонтирует её разделы.

### 1. Совпадение `vermagic`

Модуль ядра загружается, только если его `vermagic` совпадает с ядром.
Наш `wlan.ko` собран с

```
vermagic=4.14.357 SMP preempt mod_unload modversions aarch64
```

Если прошивка собрана с другим ядром (например `4.14.190`), её модули из
`vendor/lib/modules` получат `version magic ... should be ...` и **не
загрузятся**. Проверить заранее:

```sh
adb shell uname -r      # должно быть 4.14.357
```

### 2. Совпадение `CONFIG_MODVERSIONS`

Наше ядро собрано с `CONFIG_MODVERSIONS=y`, а `CONFIG_MODULE_FORCE_LOAD` —
**выключен**. Отсюда два следствия в `kernel/module.c`:

- модуль, собранный **без** `MODVERSIONS`, не имеет секции `__versions`
  (`versindex == 0`) → `try_to_force_load()` → без `FORCE_LOAD` возвращает
  `-ENOEXEC` (`kernel/module.c:1297-1298, 1263-1271`) → **модуль не
  загрузится**;
- модуль с `MODVERSIONS`, но собранный против другого дерева, получит
  `disagrees about version of symbol` (`kernel/module.c:1325-1328`) →
  **тоже не загрузится**.

Стоковый `arch/arm64/configs/vendor/trinket-perf_defconfig:370` содержит
`# CONFIG_MODVERSIONS is not set`. Значит, если ваша прошивка собрана на
базе этого конфига без изменений, её вендорные модули не подойдут.

Проверить, с каким конфигом собрана прошивка, из userspace нельзя. Практический
признак: если после установки `dmesg` полон `disagrees about version of
symbol` или `no symbol version for`, дело именно в этом.

### 3. Файловые системы

Прошивка должна использовать ФС, которые ядро умеет монтировать: **ext4**,
**F2FS**, **EROFS** или **SquashFS**. Все четыре включены начиная с v14.

### 4. Динамические разделы

Поддержка есть, отдельного условия нет:

| Что нужно | Как обстоит дело | Доказательство |
|---|---|---|
| `dm-linear` (нарезка `super`) | есть, вкомпилирован в `dm-mod` | `drivers/md/Makefile:6` — `dm-mod-y += ... dm-linear.o` безусловно; в `vmlinux` символы `dm_linear_ctr`, `dm_linear_map` |
| `dm-verity` (ядро таргета) | есть | `CONFIG_DM_VERITY=y`; `verity_ctr` в `vmlinux`; `dm-verity-target.o` и `dm-verity-fec.o` собраны |
| `dm-verity` для AVB-хэшей из `vbmeta` | **выключено** | `# CONFIG_DM_VERITY_AVB is not set`; `CONFIG_DM_ANDROID_VERITY` отсутствует; объектов `dm-verity-avb.o` / `dm-android-verity.o` в сборке нет |
| `dm-crypt` (шифрование `/data`) | есть | `CONFIG_DM_CRYPT=y` |

**Про `CONFIG_DM_LINEAR`.** Такого символа в 4.14 нет: `dm-linear` — не
отдельная опция, а часть `dm-mod`. Поэтому `grep CONFIG_DM_LINEAR` ничего не
находит, и это не значит, что поддержки нет. Проверять нужно символы в
собранном ядре:

```sh
llvm-nm out/vmlinux | grep dm_linear_ctr
```

**Про AVB.** Базовый `dm-verity` есть, но таргеты, читающие hashtree из
`vbmeta` (`DM_VERITY_AVB`, `DM_ANDROID_VERITY`), выключены. Прошивки, которые
проверяют целостность через `vbmeta`, могут не смонтировать разделы. Это
отдельное ограничение, а не «AVB поддерживается».

---

## Требования Android 10+

Современный userspace (lmkd, ZRAM, binder) использует определённые опции. Все
они включены в итоговом конфиге (`resolved.config` v13):

| Опция | Значение | Зачем |
|---|---|---|
| `CONFIG_PSI` | `y` | Pressure Stall Information; `lmkd` использует PSI как основной источник давления (при отсутствии есть fallback на `vmpressure`) |
| `CONFIG_MEMCG`, `CONFIG_MEMCG_SWAP` | `y` | учёт памяти по cgroup |
| `CONFIG_ANDROID_LOW_MEMORY_KILLER` | `y` | штатный LMK |
| `CONFIG_ZRAM`, `CONFIG_ZSMALLOC` | `y` | zram для swap |
| `CONFIG_ZSWAP` | `y` | сжатие swap |
| `CONFIG_ANDROID_BINDERFS` | `y` | `binderfs`; нужен прошивкам, которые его монтируют (типично с Android 11) |
| `CONFIG_ANDROID_BINDER_DEVICES` | `"binder,hwbinder,vndbinder"` | три домена binder |
| `CONFIG_SECURITY_SELINUX` | `y` | SELinux |
| `CONFIG_F2FS_FS` (+`XATTR`, `POSIX_ACL`, `SECURITY`) | `y` | `/data` на F2FS |
| `CONFIG_EXT4_FS` | `y` | `/system`, `/vendor` на ext4 |
| `CONFIG_OVERLAY_FS` | `y` | overlayfs |

Версия ядра — `4.14.357` (`Makefile`, `kernel.release`). Это ветка 4.14, на
которой построены прошивки для trinket (willow/ginkgo); перехода на GKI и
`vendor_boot` у устройства не было, поэтому загрузочный образ остаётся
односекционным `boot` (`BLOCK=boot`, `IS_SLOT_DEVICE=0`).

---

## Известные ограничения

- **EROFS и SquashFS были выключены до v14.** В v13 стояло
  `# CONFIG_EROFS_FS is not set` и `# CONFIG_SQUASHFS is not set`, хотя
  исходники лежат в дереве, а стоковый `trinket-perf_defconfig:5461` включает
  EROFS. Прошивка с образами в EROFS не могла их смонтировать. Начиная с v14
  обе ФС включены (`CONFIG_EROFS_FS=y`, `CONFIG_SQUASHFS=y`), проверка —
  `grep EROFS /proc/filesystems` на устройстве.
- **AVB-таргеты выключены** (см. выше).
- **Blind build.** Ядро не запускалось на устройстве. Всё выше — статический
  анализ конфигурации и символов, а не результат тестов.

---

## Почему MIUI и HyperOS не поддерживаются

Три независимые причины, и первая применима не только к MIUI:

1. **`CONFIG_MODVERSIONS=y` у нас против другого конфига у прошивки.** Модули
   проверяются по CRC символов, а модуль без секции `__versions` вообще не
   загрузится (`kernel/module.c:1297-1298`). Это же ограничение бьёт по любой
   прошивке, собранной без `MODVERSIONS` — см. «Условия совместимости».
2. **Специфичные для MIUI интерфейсы.** Часть функциональности (термалка,
   зарядка, производительность) в MIUI живёт в вендорных модулях и ожидает
   конкретные узлы sysfs/procfs стокового ядра. В дереве есть
   `CONFIG_MACH_XIAOMI=y` и драйвер тача `CONFIG_TOUCHSCREEN_XIAOMI_C3J=y`,
   но этого недостаточно для остального.
3. **AVB / dm-verity.** Если загрузчик проверяет целостность по ключам MIUI,
   замена ядра меняет хеш загрузочного образа и даёт бутлуп. На разблокированном
   загрузчике проверка обычно отключена, и тогда этот пункт не действует — но
   первые два остаются.

Порты MIUI и HyperOS наследуют те же ограничения.

---

## Таблица совместимости

| Прошивка | Статус | Почему |
|---|---|---|
| **AOSP 11-13** (dynamic partitions, super) | Архитектурно совместимо | `dm-linear`/`dm-verity`/`dm-crypt` есть; PSI, memcg, zram, binderfs, F2FS/ext4/overlayfs включены. Требуется совпадение `vermagic` и `MODVERSIONS` |
| **AOSP 14-17** (dynamic partitions) | Архитектурно совместимо | то же ядро 4.14 и тот же набор опций; те же условия по `vermagic`/`MODVERSIONS` |
| **LineageOS, crDroid, PixelExperience, Project Infinity X** | Рекомендуется (AOSP vendor) | обычно собираются из форка стокового дерева trinket, поэтому `vermagic` и конфиг модулей совпадают; проверяется через `uname -r` |
| **AOSP-прошивка на EROFS / SquashFS** | Архитектурно совместимо с v14 | `CONFIG_EROFS_FS=y`, `CONFIG_SQUASHFS=y` с v14; в v13 обе опции были выключены |
| **Прошивка с проверкой AVB через `vbmeta`** | Может не смонтировать разделы | `DM_VERITY_AVB`/`DM_ANDROID_VERITY` выключены |
| **MIUI / HyperOS и их порты** | Не поддерживается (риск бутлупа) | CRC вендорных модулей, MIUI-специфичные интерфейсы, AVB/dm-verity |

---

## Как проверить свою прошивку

Перед установкой:

```sh
# версия ядра — должна совпасть с 4.14.357
adb shell uname -r

# версия Android
adb shell getprop ro.build.version.release

# есть ли super (динамические разделы)
adb shell ls /dev/block/by-name | grep -i super

# какие ФС знает текущее ядро
adb shell cat /proc/filesystems | grep -E 'erofs|f2fs|ext4'

# какие вендорные модули лежат в прошивке
adb shell ls /vendor/lib/modules
```

Если `uname -r` не `4.14.357` — вендорные модули, скорее всего, не подойдут.
Если в списке ФС есть `erofs` — v14 его поддерживает; на v13 такие образы
не монтировались.

После установки, если что-то не так:

```sh
adb shell dmesg | tail -100
```

Ищите `disagrees about version of symbol`, `no symbol version for` (проблема
модулей) или ошибки монтирования (проблема ФС).

---

## Итог

- **Ожидается работа:** AOSP-прошивки 11-17 на trinket (willow/ginkgo), если
  их ядро — `4.14.357` и вендорные модули собраны с совпадающим конфигом, на
  ext4/F2FS.
- **Не поддерживается:** MIUI, HyperOS и их порты.
- **Требует пересборки:** только прошивки с AVB-проверкой через `vbmeta`
  (EROFS и SquashFS поддержаны с v14).

Если ваша прошивка не запустилась — приложите `dmesg` и вывод
`uname -r`; по ним видно, чего не хватило.
