# FlopKernel — Current Status (v14)

**Дата:** 2026-12-08
**Ядро:** Linux 4.14.357 (trinket / willow / ginkgo)
**Ветка:** `floppy-unity`
**Назначение документа:** передача состояния проекта внешнему ИИ-архитектору.
Все технические утверждения ниже получены выводом команд, а не по памяти.

---

## Current Version: v14

| | |
|---|---|
| Версия | `v14` (сборки `v14-ksu`, `v14-noksu` готовы) |
| Релиз | `v14-nethunter-beta` — **ещё не опубликован** |
| Предыдущий релиз | `v13-nethunter-beta` (security patch) |
| Тип изменения v14 | Critical FS Compatibility Fix — включены EROFS и SquashFS |

---

## Git Status

```
$ git log -n 3 --oneline
4f682ff0d docs(flop-016): correct ROM compatibility claims after KernelArchitect review
97a00836d docs(flop-016): document ROM compatibility with evidence, add nav and README note
d30677bf0 docs(security): mark wcn3990 peer review as historical (v11 code, pre-DEEP-01)

$ git status --short
 M AGENTS.md
 M CHANGELOG.md
 M README.md
 M arch/arm64/configs/vendor/trinket_defconfig
 M arch/arm64/configs/vendor/trinket_defconfig_noksu
 M build.sh
 M docs/en/rom-compatibility.md
 M docs/rom-compatibility.md
 M docs/uk/rom-compatibility.md
 M gate_check.sh
 M reports/XDA-POST-rom-compatibility.md

HEAD:   4f682ff0d29855e7d0b4151c0c3bd5b2e8ef7d20
branch: floppy-unity
```

**Дерево грязное на момент снимка:** 11 изменённых файлов FLOP-017
(EROFS/SquashFS + правило в `AGENTS.md`) плюс новый `reports/current-status.md`.
HEAD указывает на последний docs-коммит FLOP-016 (`4f682ff0d`). Эти изменения
коммитятся сразу после снимка, отдельным коммитом `fix(fs): ...`.

---

## FS Support

```
$ nm out/vmlinux | grep -E 'erofs_|squashfs_' | head -5
ffffff8010456e98 t erofs_alloc_inode
ffffff8010459f80 T erofs_allocpage
ffffff8010459218 t erofs_bmap
ffffff8010456edc t erofs_destroy_inode
ffffff8011755d80 D erofs_dir_fops
```

| ФС | Символов всего | Из них `T`/`t` (код) | Конфиг |
|---|---|---|---|
| **EROFS** | **206** | 55 | `CONFIG_EROFS_FS=y` |
| **SquashFS** | **115** | 47 | `CONFIG_SQUASHFS=y` |

```
$ grep -E 'EROFS|SQUASHFS' out/.config
CONFIG_SQUASHFS=y
CONFIG_SQUASHFS_FILE_CACHE=y
CONFIG_SQUASHFS_DECOMP_SINGLE=y
CONFIG_SQUASHFS_XATTR=y
CONFIG_SQUASHFS_ZLIB=y
CONFIG_EROFS_FS=y
CONFIG_EROFS_FS_XATTR=y
CONFIG_EROFS_FS_POSIX_ACL=y
CONFIG_EROFS_FS_SECURITY=y
CONFIG_EROFS_FS_ZIP=y
```

Дополнительно подтверждено: `strings out/vmlinux` содержит зарегистрированные
имена `erofs` и `squashfs`; собрано 12 объектов `fs/erofs/*.o` и 18
`fs/squashfs/*.o`.

**Историческая справка:** в v13 обе ФС были выключены (`# CONFIG_EROFS_FS is
not set`), хотя исходники лежали в `fs/erofs`, а стоковый
`trinket-perf_defconfig:5461` EROFS включает. Прошивка с EROFS-образами
`system`/`vendor` не монтировалась — бутлуп.

---

## Modules

```
$ ls -lh out/drivers/staging/qcacld-3.0/wlan.ko
-rw-r--r-- 1 root root 5.6M Dec  8 17:37 out/drivers/staging/qcacld-3.0/wlan.ko
```

`wlan.ko` — **5 854 600 байт**. Собран, содержит патч инъекции
(`wma_inject_frame_via_vdev`) и monitor-режим; vermagic `4.14.357 SMP preempt
mod_unload modversions aarch64`.

---

## Recent Commits

```
4f682ff0d  docs(flop-016): correct ROM compatibility claims after KernelArchitect review
97a00836d  docs(flop-016): document ROM compatibility with evidence, add nav and README note
d30677bf0  docs(security): mark wcn3990 peer review as historical (v11 code, pre-DEEP-01)
989e0b55d  docs(security): refresh wcn3990 audit against v13 code
84fb5935c  docs(flop-015): publish v13 gate report and link it from the Security section
9c453bead  security(flop-015): fix DEEP-01 race, DEEP-03 LPE, CWE-59 symlink; add barriers
ef8038495  security(flop-014): deep audit of 4 subsystems + Docker userns mitigation
```

---

## Docs

### `docs/` — 23 файла (RU — корень, EN — `docs/en/`, UK — `docs/uk/`)

```
docs/benchmarks.md
docs/BUILD-BENCHMARKS.md          (не публикуется, exclude_docs)
docs/build.md
docs/features.md
docs/index.md
docs/MONITOR-MODE-TESTERS.md      (не публикуется, exclude_docs)
docs/rom-compatibility.md         ← новый в FLOP-016
docs/security.md
docs/testing.md

docs/en/benchmarks.md
docs/en/build.md
docs/en/features.md
docs/en/index.md
docs/en/rom-compatibility.md
docs/en/security.md
docs/en/testing.md

docs/uk/benchmarks.md
docs/uk/build.md
docs/uk/features.md
docs/uk/index.md
docs/uk/rom-compatibility.md
docs/uk/security.md
docs/uk/testing.md
```

### `security-reports/` — 7 файлов

```
security-reports/deep-audit-v12.md                        аудит 4 подсистем (FLOP-014)
security-reports/FLOP-012-review.md                       ревью live monitor
security-reports/FLOP-015-review.md                       ревью DEEP-01/DEEP-03
security-reports/SECAUDITOR-USAGE.md                      инструкция
security-reports/v13-gates.md                             лог гейтов v13
security-reports/wcn3990-injection-audit.md               аудит инъекций
security-reports/wcn3990-injection-audit-peer-review.md   peer review
```

### `reports/` — рабочие документы (не публикуются)

```
reports/FLOP-012-implementation.md
reports/FLOP-016-review.md
reports/wcn3990-live-monitor-switch.md
reports/XDA-POST-rom-compatibility.md
reports/current-status.md         ← этот документ
```

---

## Build & Gates

Сборка v14 с Gate 8 (финальная):

| Вариант | PASS | FAIL | Время | Результат |
|---|---|---|---|---|
| KSU | 101 | 0 | 435 s | ALL GATES PASSED |
| NoKSU | 88 | 0 | 429 s | ALL GATES PASSED |

Первый прогон (без Gate 8) давал 87 и 74 проверки; +14 — это Gate 8, который
подтверждает ФС по конфигу и по символам в `vmlinux` в каждом логе.

Артефакты (`dist/`):

| Файл | Размер | sha256 |
|---|---|---|
| `FlopKernel_NetHunter_willow_v14_KSU.zip` | 25 272 857 B | `9ef6e0c34897450a108b8600219c7fafe234c9631e570c3e5ddedabb63623033` |
| `FlopKernel_NetHunter_willow_v14_NoKSU.zip` | 25 212 059 B | `6d402b76901036ddda494831f742cd261329006ae4401f180beeed14cb03185b` |

`Image.gz-dtb` (из ZIP): KSU 17 621 926 B, NoKSU 17 560 397 B.
Оба архива: `versionCode=14`, 17 модулей, `usb_arsenal.sh` совпадает с
`scripts/usb_arsenal.sh` по sha256 (`d8cf35ea…`).

---

## Что изменилось в v14

**EROFS и SquashFS включены** в оба defconfig. `trinket_noksu_defconfig` —
самостоятельный файл на 872 строки, не include, поэтому блок добавлен дважды;
иначе исправление покрыло бы только KSU-сборку.

Добавлено сверх минимального набора: `EROFS_FS_ZIP` (сжатые AOSP-образы,
тянет `LZ4_DECOMPRESS`), `EROFS_FS_SECURITY` (SELinux-метки на read-only
разделах), `SQUASHFS_ZLIB` (стандартное сжатие, тянет `ZLIB_INFLATE`).

**Новый Gate 8** в `gate_check.sh`: проверяет конфиг-символы, декомпрессоры,
наличие символов в `vmlinux` и регистрацию имён ФС. Заявление «EROFS
поддерживается» теперь проверяется на каждой сборке, а не на слово.

**Правило в `AGENTS.md`** (репозиторный и глобальный): любое техническое
утверждение в документации должно быть подтверждено выводом команды
(`grep`, `nm`, `objdump`, `file:line`).

---

## Архитектура: что важно знать внешнему архитектору

| Аспект | Состояние | Проверка |
|---|---|---|
| Dynamic partitions | поддержаны: `dm-linear` вкомпилирован в `dm-mod` безусловно | `drivers/md/Makefile:6`; символы `dm_linear_ctr`, `dm_linear_map` |
| `dm-verity` | есть | `CONFIG_DM_VERITY=y`, `verity_ctr` |
| AVB-таргеты (`vbmeta`) | **выключены** | `# CONFIG_DM_VERITY_AVB is not set`, `CONFIG_DM_ANDROID_VERITY` отсутствует |
| `dm-crypt` | есть | `CONFIG_DM_CRYPT=y` |
| `CONFIG_MODVERSIONS` | `=y` при выключенном `MODULE_FORCE_LOAD` | модуль без `__versions` не загрузится: `kernel/module.c:1297-1298, 1263-1271` |
| Стоковый `trinket-perf_defconfig` | `MODVERSIONS` **выключен** (`:370`) | прошивка с него получит несовместимые вендорные модули |
| AnyKernel3 | `BLOCK=boot`, `IS_SLOT_DEVICE=0` (A-only), `PATCH_VBMETA_FLAG=auto` → vbmeta не патчится | `anykernel.sh:34-37`, `tools/ak3-core.sh:468-472` |
| Что делает ZIP | kernel+DTB в `boot`, прошивает `dtbo`, ставит systemless-модуль в `/data/adb` | `anykernel.sh:49-64`, `ak3-core.sh:643` |

---

## Known Issues (перенесено на v15+)

| ID | Severity | Суть |
|---|---|---|
| AVB-таргеты | — | `DM_VERITY_AVB`/`DM_ANDROID_VERITY` выключены; прошивки с проверкой через `vbmeta` могут не смонтировать разделы |
| DEEP-02 | Low | гонка enqueue/deinit при SSR или выгрузке модуля |
| DEEP-04 | Medium | `ksu_handle_setresuid` в upstream KernelSU-Next (accepted risk) |
| DEEP-05 | Medium | `CONFIG_USER_NS=y` на 4.14; митигация `sysctl -w user.max_user_namespaces=0` |
| DEEP-06 | Low | wakelock монитора не отпускается при `ip link down` |
| SEC-04 | Low | `rtap_len` без нижней границы |
| SEC-05 | Low | нет валидации типа 802.11-кадра |
| SEC-09 | Low | рассинхрон `desc->vdev_id` и WMI `vdev_id` |
| SEC-10 | Low | утечка адаптера/MAC при отказе `hdd_start_adapter` |
| NIT-2 | Low | `pdev->monitor_vdev` без NULL-check (`dp_main.c:6958`) |

---

## Открытые задачи на момент снимка

1. **Сборка v14 с Gate 8 завершена** — KSU 101/0 (435 s), NoKSU 88/0 (429 s).
2. **Коммит FLOP-017** выполняется вместе с этим отчётом (12 файлов).
3. **Релиз `v14-nethunter-beta`** публикуется следом.
4. **Исправлен дефект снимков артефактов.** Раньше скрипт копировал `out/` в оба
   каталога, поэтому `artifacts/v14-ksu` содержал NoKSU-образ. Скрипт
   переписан: образы берутся из ZIP соответствующего варианта, а
   `vmlinux`/`System.map` — из `out/` только если размер `Image.gz-dtb` совпадает
   с ZIP этого варианта.

   Итог: KSU пересобран отдельно (101/0, 400 s), снимки теперь подлинные и
   различаются — `vmlinux` 51 073 704 B (KSU) против 50 844 960 B (NoKSU),
   `Image.gz-dtb` 17 621 926 B против 17 560 397 B.

---

## Ограничения метода

- **Blind build.** Ядро не запускалось на устройстве. Всё выше — статический
  анализ конфигурации, символов и кода, а не результаты тестов.
- Номера CVE для путей инъекции не подтверждены: Context7 не содержит
  qcacld-3.0 и документации ядра, `websearch` недоступен.
- Граф `graphify-out/graph.json` не покрывает `drivers/staging/qcacld-3.0` и
  `drivers/usb/gadget`; для qcacld строился отдельный граф (27 813 узлов).
