# FLOP-016 review — ROM compatibility documentation

**Дата:** 2026-12-08
**Ревьюер:** KernelArchitect (статическая проверка утверждений)
**Объект:** `docs/rom-compatibility.md`, `docs/en/…`, `docs/uk/…`, `README.md`,
`mkdocs.yml`, `reports/XDA-POST-rom-compatibility.md`
**Оформление:** Main Agent — субагент исчерпал лимит шагов и не смог записать
файл (read-only), его выводы перенесены без изменения смысла; каждая находка
дополнительно перепроверена Main Agent по коду.

**Вердикт: REQUEST CHANGES** (на момент ревью). Все находки исправлены в
коммите, следующем за `97a00836d`; см. раздел «Статус исправлений».

---

## Находки

### F-01: «ZIP не трогает `data`» — ЛОЖЬ, фактическая ошибка — **High**

Утверждение (RU:3-4, EN:3-4, UK:3-4) противоречит коду:

```
anykernel.sh:49   mountpoint -q /data || mount /data 2>/dev/null
anykernel.sh:52   mkdir -p /data/adb/modules/$MODID
anykernel.sh:53   cp -rf $AKHOME/modules/. /data/adb/modules/$MODID/
anykernel.sh:62   cp -f $AKHOME/service.sh /data/adb/service.d/flop_nethunter.sh
```

Архив монтирует `/data` и пишет туда systemless-модуль. Это не «касается», а
целенаправленно устанавливает в него файлы.

**Исправлено:** формулировка заменена на «`system` и `vendor` не изменяются;
`dtbo` перезаписывается, в `/data/adb` ставится systemless-модуль», с ссылкой
на `anykernel.sh:49-64`.

### F-02: «делает ровно две вещи» — неполно — **Medium**

`write_boot` вызывает `flash_generic dtbo` (`tools/ak3-core.sh:643`), а
`dtbo.img` лежит в архиве. Плюс установка модуля (F-01). Итого три действия, и
отдельный раздел `dtbo` действительно перезаписывается.

**Исправлено:** список стал из трёх пунктов, `dtbo` назван явно.

### F-03: `dm-verity-avb.o` / `dm-android-verity.o` «в сборке» — ЛОЖЬ — **High**

```
drivers/md/Makefile:78   ifeq ($(CONFIG_DM_VERITY_AVB),y)
drivers/md/Makefile:82   ifeq ($(CONFIG_DM_ANDROID_VERITY),y)
resolved.config          # CONFIG_DM_VERITY_AVB is not set
resolved.config          CONFIG_DM_ANDROID_VERITY  — отсутствует
out/drivers/md/          только dm-verity.o, dm-verity-target.o, dm-verity-fec.o
vmlinux                  символов avb/android_verity нет
```

Базовый `dm-verity` (`verity_ctr`) есть, AVB-таргеты — нет. Утверждение
смешивало одно с другим.

**Исправлено:** строка разделена на «`dm-verity` (таргет) — есть» и
«`dm-verity` для AVB-хэшей из `vbmeta` — выключено», с указанием символов
конфига. В таблицу добавлена строка про прошивки с AVB через `vbmeta`.

### F-04: аргумент про MODVERSIONS односторонний — **High**

Исходный текст утверждал, что модули AOSP-прошивки «собраны из того же дерева,
поэтому совпадают». Это неверно как минимум в одном направлении:

```
resolved.config:361                    CONFIG_MODVERSIONS=y
trinket-perf_defconfig:370             # CONFIG_MODVERSIONS is not set
resolved.config                        # CONFIG_MODULE_FORCE_LOAD is not set
kernel/module.c:1297-1298              versindex == 0 -> try_to_force_load()
kernel/module.c:1263-1271              без FORCE_LOAD -> -ENOEXEC
kernel/module.c:1325-1328              несовпадение CRC -> bad_version
```

Модуль, собранный без `MODVERSIONS`, не имеет секции `__versions`
(`versindex == 0`) и **не загрузится** в это ядро. То есть прошивка, собранная
на стоковом `trinket-perf_defconfig`, получит несовместимые вендорные модули —
ровно то же ограничение, что приписывалось только MIUI.

**Исправлено:** добавлен раздел «Условия, при которых совместимость
выполняется» с двумя обязательными условиями (`vermagic`, `MODVERSIONS`),
цитатами из `module.c` и командой `adb shell uname -r` для проверки. В таблице
статус AOSP изменён на «архитектурно совместимо **при** совпадении
`vermagic`/`MODVERSIONS`».

### F-05: PSI «требует lmkd», binderfs «обязателен» — переусиление — **Medium**

`lmkd` на Android 10+ использует PSI как основной источник, но имеет fallback
на `vmpressure`; `binderfs` нужен прошивкам, которые его монтируют, а не «всем
с Android 11».

**Исправлено:** формулировки смягчены до «использует PSI как основной источник
(есть fallback)» и «нужен прошивкам, которые его монтируют».

### F-06: утверждения, не проверяемые статически — **Medium**

Нельзя подтвердить из дерева:

- что прошивки Android 13-17 для trinket собраны именно на 4.14;
- что устройство никогда не переходило на GKI/`vendor_boot`;
- что замена ядра при активной AVB гарантированно даёт бутлуп (на
  разблокированном загрузчике проверка обычно отключена);
- что вендорные модули конкретной AOSP-прошивки совпадут.

**Исправлено:** про GKI сказано «перехода не было» как факт об образе
(`BLOCK=boot`, `IS_SLOT_DEVICE=0`), а не как доказанное свойство всех прошивок;
про AVB добавлено «на разблокированном загрузчике обычно отключено, тогда этот
пункт не действует»; совпадение модулей переведено в условие с проверкой, а не
в утверждение.

---

## Подтверждено без замечаний

| Проверка | Результат |
|---|---|
| `dm-linear` вкомпилирован безусловно | `drivers/md/Makefile:6`; `dm_linear_ctr`/`dm_linear_map` в `vmlinux`; `CONFIG_DM_LINEAR` в 4.14 не существует |
| `CONFIG_EROFS_FS is not set` | `resolved.config`, `out/.config`; исходники в `fs/erofs`; сток включает (`trinket-perf_defconfig:5461`), наш defconfig — нет |
| `CONFIG_SQUASHFS is not set` | подтверждено, символов в `vmlinux` нет |
| Значения Android 10+ опций | PSI, MEMCG, MEMCG_SWAP, LMK, ZRAM, ZSMALLOC, ZSWAP, BINDERFS, BINDER_DEVICES, SELINUX, F2FS(+XATTR/POSIX_ACL/SECURITY), EXT4, OVERLAY_FS — все `=y` |
| `dump_boot; write_boot;` без правок ramdisk | `anykernel.sh:43-44`, вызовов `patch_fstab`/`replace_string` нет |
| `PATCH_VBMETA_FLAG=auto` → не патчить | `ak3-core.sh:468-472` |
| `4.14.357` | `Makefile`, `kernel.release`, vermagic модуля |
| Отсутствие «100 %» в тексте | подтверждено, дисклеймер про blind build есть |

---

## Статус исправлений

| ID | Severity | Статус |
|---|---|---|
| F-01 (`/data`) | High | исправлено |
| F-02 (две вещи) | Medium | исправлено |
| F-03 (AVB-объекты) | High | исправлено |
| F-04 (MODVERSIONS) | High | исправлено |
| F-05 (PSI/binderfs) | Medium | исправлено |
| F-06 (непроверяемое) | Medium | смягчено |

После правок: `mkdocs build --strict` = rc 0, страницы пересобраны во всех трёх
локалях, README и XDA-пост приведены к тем же формулировкам.

## Урок

Три из шести находок — прямые фактические ошибки (F-01, F-03) и односторонний
вывод (F-04), причём F-01 и F-03 касались кода, который лежал в этом же
репозитории. Причина та же, что и в FLOP-015: утверждение писалось по памяти о
том, «как должно быть», а не по свежему чтению файла. Проверка каждого
утверждения по `file:line` до коммита — единственное, что это ловит.
