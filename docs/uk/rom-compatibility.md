# Сумісність із прошивками

Ядро встановлюється поверх **штатного `boot`** прошивки. Розділи `system` і
`vendor` не змінюються; `dtbo` перезаписується, а в `/data` встановлюється
systemless-модуль (див. нижче). Тому сумісність визначають три речі: які
можливості ядра потрібні простору користувача, чи збігаються вендорні модулі з
цим ядром і які файлові системи використовує прошивка.

**Це не «100 % працює».** Збірка blind: на пристрої не перевірялася.
Формулювання нижче — «архітектурно сумісно» та «очікується робота», а не
гарантія.

---

## Що саме робить ZIP

Архів зібрано на AnyKernel3, і він робить три речі:

```sh
# anykernel.sh
BLOCK=boot;            # A-only, без A/B-слотів
IS_SLOT_DEVICE=0;
dump_boot;             # розпакувати boot прошивки
write_boot;            # замінити kernel + DTB, зібрати назад
```

1. **Замінює ядро та DTB усередині `boot`.** Ramdisk не патчиться: правок
   `init.rc`, `fstab` та іншого немає — лишається ramdisk прошивки.
2. **Прошиває `dtbo`.** `write_boot` викликає `flash_generic dtbo`
   (`tools/ak3-core.sh:643`), і `dtbo.img` лежить в архіві. Окремий розділ
   `dtbo` справді перезаписується.
3. **Ставить systemless-модуль у `/data`.** Після запису boot архів монтує
   `/data` і копіює `modules/` у `/data/adb/modules/flop_nethunter`, а
   `service.sh` — у `/data/adb/service.d` (`anykernel.sh:49-64`). Саме так
   доставляються `wlan.ko`, драйвери Realtek і скрипти.

Чого при цьому **не** відбувається:

- **`fstab` не постачається.** Розмітка та точки монтування беруться з
  прошивки.
- **Розділи `system` і `vendor` не змінюються.** Модулі ядра з
  `vendor/lib/modules` лишаються рідними для прошивки.
- **`vbmeta` не патчиться.** `PATCH_VBMETA_FLAG=auto` означає «не чіпати», якщо
  прапорець не задано явно (`tools/ak3-core.sh:468-472`).

---

## Умови, за яких сумісність виконується

Це головний розділ. Якщо умови не виконуються, ядро або не завантажить
вендорні модулі прошивки, або не змонтує її розділи.

### 1. Збіг `vermagic`

Модуль ядра завантажується, лише якщо його `vermagic` збігається з ядром. Наш
`wlan.ko` зібрано з

```
vermagic=4.14.357 SMP preempt mod_unload modversions aarch64
```

Якщо прошивку зібрано з іншим ядром (наприклад `4.14.190`), її модулі з
`vendor/lib/modules` отримають `version magic ... should be ...` і **не
завантажаться**. Перевірити заздалегідь:

```sh
adb shell uname -r      # має бути 4.14.357
```

### 2. Збіг `CONFIG_MODVERSIONS`

Наше ядро зібрано з `CONFIG_MODVERSIONS=y`, а `CONFIG_MODULE_FORCE_LOAD` —
**вимкнено**. Звідси два наслідки в `kernel/module.c`:

- модуль, зібраний **без** `MODVERSIONS`, не має секції `__versions`
  (`versindex == 0`) → `try_to_force_load()` → без `FORCE_LOAD` повертає
  `-ENOEXEC` (`kernel/module.c:1297-1298, 1263-1271`) → **модуль не
  завантажиться**;
- модуль з `MODVERSIONS`, але зібраний проти іншого дерева, отримає
  `disagrees about version of symbol` (`kernel/module.c:1325-1328`) → **теж не
  завантажиться**.

Стоковий `arch/arm64/configs/vendor/trinket-perf_defconfig:370` містить
`# CONFIG_MODVERSIONS is not set`. Отже, якщо вашу прошивку зібрано на базі
цього конфігу без змін, її вендорні модулі не підійдуть.

Дізнатися з простору користувача, з яким конфігом зібрано прошивку, не можна.
Практична ознака: якщо після встановлення `dmesg` повний `disagrees about
version of symbol` або `no symbol version for`, причина саме в цьому.

### 3. Файлові системи

Прошивка має використовувати ФС, які ядро вміє монтувати: **ext4**,
**F2FS**, **EROFS** або **SquashFS**. Усі чотири увімкнені починаючи з v14.

### 4. Динамічні розділи

Підтримка є, окремої умови немає:

| Що потрібно | Як стоїть справа | Доказ |
|---|---|---|
| `dm-linear` (нарізка `super`) | є, вкомпільований у `dm-mod` | `drivers/md/Makefile:6` — `dm-mod-y += ... dm-linear.o` безумовно; у `vmlinux` символи `dm_linear_ctr`, `dm_linear_map` |
| `dm-verity` (сам таргет) | є | `CONFIG_DM_VERITY=y`; `verity_ctr` у `vmlinux`; `dm-verity-target.o` і `dm-verity-fec.o` зібрані |
| `dm-verity` для AVB-хешів із `vbmeta` | **вимкнено** | `# CONFIG_DM_VERITY_AVB is not set`; `CONFIG_DM_ANDROID_VERITY` відсутній; об'єктів `dm-verity-avb.o` / `dm-android-verity.o` у збірці немає |
| `dm-crypt` (шифрування `/data`) | є | `CONFIG_DM_CRYPT=y` |

**Про `CONFIG_DM_LINEAR`.** Такого символу в 4.14 немає: `dm-linear` — не
окрема опція, а частина `dm-mod`. Тому `grep CONFIG_DM_LINEAR` нічого не
знаходить, і це не означає, що підтримки немає. Перевіряти треба символи в
зібраному ядрі:

```sh
llvm-nm out/vmlinux | grep dm_linear_ctr
```

**Про AVB.** Базовий `dm-verity` є, але таргети, що читають hashtree з
`vbmeta` (`DM_VERITY_AVB`, `DM_ANDROID_VERITY`), вимкнені. Прошивки, які
перевіряють цілісність через `vbmeta`, можуть не змонтувати розділи. Це окреме
обмеження, а не «AVB підтримується».

---

## Вимоги Android 10+

Сучасний простір користувача (lmkd, ZRAM, binder) використовує певні опції. Усі
вони увімкнені в підсумковому конфігу (`resolved.config` v13):

| Опція | Значення | Навіщо |
|---|---|---|
| `CONFIG_PSI` | `y` | Pressure Stall Information; `lmkd` використовує PSI як основне джерело тиску (за відсутності є fallback на `vmpressure`) |
| `CONFIG_MEMCG`, `CONFIG_MEMCG_SWAP` | `y` | облік пам'яті за cgroup |
| `CONFIG_ANDROID_LOW_MEMORY_KILLER` | `y` | штатний LMK |
| `CONFIG_ZRAM`, `CONFIG_ZSMALLOC` | `y` | zram для swap |
| `CONFIG_ZSWAP` | `y` | стиснення swap |
| `CONFIG_ANDROID_BINDERFS` | `y` | `binderfs`; потрібен прошивкам, які його монтують (типово з Android 11) |
| `CONFIG_ANDROID_BINDER_DEVICES` | `"binder,hwbinder,vndbinder"` | три домени binder |
| `CONFIG_SECURITY_SELINUX` | `y` | SELinux |
| `CONFIG_F2FS_FS` (+`XATTR`, `POSIX_ACL`, `SECURITY`) | `y` | `/data` на F2FS |
| `CONFIG_EXT4_FS` | `y` | `/system`, `/vendor` на ext4 |
| `CONFIG_OVERLAY_FS` | `y` | overlayfs |

Версія ядра — `4.14.357` (`Makefile`, `kernel.release`). Це гілка 4.14, на якій
побудовані прошивки для trinket (willow/ginkgo); переходу на GKI та
`vendor_boot` у пристрою не було, тому завантажувальний образ лишається
односекційним `boot` (`BLOCK=boot`, `IS_SLOT_DEVICE=0`).

---

## Відомі обмеження

- **EROFS і SquashFS були вимкнені до v14.** У v13 стояло
  `# CONFIG_EROFS_FS is not set` і `# CONFIG_SQUASHFS is not set`, хоча джерела
  лежать у дереві, а стоковий `trinket-perf_defconfig:5461` вмикає EROFS.
  Прошивка з образами в EROFS не могла їх змонтувати. Починаючи з v14 обидві ФС
  увімкнені (`CONFIG_EROFS_FS=y`, `CONFIG_SQUASHFS=y`), перевірка —
  `grep EROFS /proc/filesystems` на пристрої.
- **AVB-таргети вимкнені** (див. вище).
- **Blind build.** Ядро не запускалося на пристрої. Усе вище — статичний аналіз
  конфігурації та символів, а не результат тестів.

---

## Чому MIUI та HyperOS не підтримуються

Три незалежні причини, і перша стосується не лише MIUI:

1. **Наш `CONFIG_MODVERSIONS=y` проти іншого конфігу в прошивці.** Модулі
   перевіряються за CRC символів, а модуль без секції `__versions` взагалі не
   завантажиться (`kernel/module.c:1297-1298`). Це саме обмеження б'є по будь-якій
   прошивці, зібраній без `MODVERSIONS` — див. «Умови, за яких сумісність
   виконується».
2. **Специфічні для MIUI інтерфейси.** Частина функціональності (термалка,
   заряджання, продуктивність) у MIUI живе у вендорних модулях і очікує
   конкретні вузли sysfs/procfs стокового ядра. У дереві є
   `CONFIG_MACH_XIAOMI=y` і драйвер тача `CONFIG_TOUCHSCREEN_XIAOMI_C3J=y`,
   але цього недостатньо для решти.
3. **AVB / dm-verity.** Якщо завантажувач перевіряє цілісність за ключами MIUI,
   заміна ядра змінює хеш завантажувального образу і дає бутлуп. На
   розблокованому завантажувачі перевірку зазвичай вимкнено, і тоді цей пункт не
   діє — але перші два лишаються.

Порти MIUI та HyperOS успадковують ті самі обмеження.

---

## Таблиця сумісності

| Прошивка | Статус | Чому |
|---|---|---|
| **AOSP 11-13** (dynamic partitions, super) | Архітектурно сумісно | `dm-linear`/`dm-verity`/`dm-crypt` є; PSI, memcg, zram, binderfs, F2FS/ext4/overlayfs увімкнені. Потрібен збіг `vermagic` і `MODVERSIONS` |
| **AOSP 14-17** (dynamic partitions) | Архітектурно сумісно | те саме ядро 4.14 і той самий набір опцій; ті самі умови щодо `vermagic`/`MODVERSIONS` |
| **LineageOS, crDroid, PixelExperience, Project Infinity X** | Рекомендується (AOSP vendor) | зазвичай збираються з форку стокового дерева trinket, тому `vermagic` і конфіг модулів збігаються; перевіряється через `uname -r` |
| **AOSP-прошивка на EROFS / SquashFS** | Архітектурно сумісно з v14 | `CONFIG_EROFS_FS=y`, `CONFIG_SQUASHFS=y` з v14; у v13 обидві опції були вимкнені |
| **Прошивка з перевіркою AVB через `vbmeta`** | Може не змонтувати розділи | `DM_VERITY_AVB`/`DM_ANDROID_VERITY` вимкнені |
| **MIUI / HyperOS та їх порти** | Не підтримується (ризик бутлупа) | CRC вендорних модулів, MIUI-специфічні інтерфейси, AVB/dm-verity |

---

## Як перевірити свою прошивку

Перед встановленням:

```sh
# версія ядра — має збігатися з 4.14.357
adb shell uname -r

# версія Android
adb shell getprop ro.build.version.release

# чи є super (динамічні розділи)
adb shell ls /dev/block/by-name | grep -i super

# які ФС знає поточне ядро
adb shell cat /proc/filesystems | grep -E 'erofs|f2fs|ext4'

# які вендорні модулі лежать у прошивці
adb shell ls /vendor/lib/modules
```

Якщо `uname -r` не `4.14.357` — вендорні модулі, найімовірніше, не підійдуть.
Якщо в списку ФС є `erofs` — v14 його підтримує; на v13 такі образи не
монтувалися.

Після встановлення, якщо щось не так:

```sh
adb shell dmesg | tail -100
```

Шукайте `disagrees about version of symbol`, `no symbol version for` (проблема
модулів) або помилки монтування (проблема ФС).

---

## Підсумок

- **Очікується робота:** AOSP-прошивки 11-17 на trinket (willow/ginkgo), якщо
  їхнє ядро — `4.14.357`, а вендорні модулі зібрані з відповідним конфігом, на
  ext4/F2FS.
- **Не підтримується:** MIUI, HyperOS та їх порти.
- **Потребує перезбирання:** лише прошивки з AVB-перевіркою через `vbmeta`
  (EROFS і SquashFS підтримані з v14).

Якщо ваша прошивка не запустилася — додайте `dmesg` і вивід `uname -r`; за ними
видно, чого не вистачило.
