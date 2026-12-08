# Changelog

Формат: [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/).
Версии: [Semantic Versioning](https://semver.org/lang/ru/) с суффиксом
`-nethunter-beta` (pre-release, blind build).

## [Unreleased]

Пусто.

## [v14-nethunter-beta] — 2026-12-08

Критическое исправление совместимости с прошивками: включены EROFS и SquashFS.

### Fixed

- **EROFS не монтировался (Critical для AOSP 11+).** В `trinket_defconfig` не
  было `CONFIG_EROFS_FS`, хотя исходники лежат в `fs/erofs`, а стоковый
  `trinket-perf_defconfig:5461` его включает. Прошивка с образами
  `system`/`vendor` в EROFS не могла их смонтировать — бутлуп на старте.
  Включено: `CONFIG_EROFS_FS=y`, `EROFS_FS_XATTR`, `EROFS_FS_POSIX_ACL`,
  `EROFS_FS_SECURITY`, `EROFS_FS_ZIP` (последний требует `LZ4_DECOMPRESS`,
  который уже был в конфиге).
- **SquashFS не монтировался.** Включено: `CONFIG_SQUASHFS=y`,
  `SQUASHFS_XATTR`, `SQUASHFS_ZLIB` (`select ZLIB_INFLATE`).
- **NoKSU-вариант остался бы без обеих ФС.** `trinket_noksu_defconfig` — не
  include, а самостоятельный файл на 872 строки, поэтому тот же блок добавлен
  и туда. Без этого «критический фикс» действовал бы только на KSU-сборку.

### Added

- **Правило в `AGENTS.md`:** любое техническое утверждение в документации
  должно быть подтверждено выводом команды (`grep`, `nm`, `objdump`,
  `file:line`). Появилось после того, как дважды в документацию попали
  утверждения о коде этого же репозитория, написанные по памяти (FLOP-015,
  FLOP-016).

### Changed

- `build.sh`: `VERSION` по умолчанию → `v14`.
- `anykernel.sh` (`kernel.string`) и `modules/module.prop` → `v14` /
  `versionCode=14`.
- `README.md`, `docs/{,en/,uk/}rom-compatibility.md`: EROFS и SquashFS
  переведены из «Известных ограничений» в поддерживаемые ФС; в таблице
  совместимости строка про EROFS получила статус «архитектурно совместимо
  с v14».

### Verified

- Gate Build: `./build.sh ksu` и `./build.sh noksu` → ALL GATES PASSED.
- `CONFIG_EROFS_FS=y` и `CONFIG_SQUASHFS=y` в `resolved.config` обеих сборок.
- Символы `erofs_*` и `squashfs_*` присутствуют в `vmlinux`.

### Known Issues

- **AVB-таргеты выключены** (`CONFIG_DM_VERITY_AVB`, `CONFIG_DM_ANDROID_VERITY`).
  Прошивки, проверяющие целостность через `vbmeta`, могут не смонтировать
  разделы. Перенесено на v15.
- DEEP-02, DEEP-05, DEEP-06 — без изменений с v13.
- SEC-04, SEC-05, SEC-09, SEC-10, NIT-2 — без изменений.

## [v13-nethunter-beta] — 2026-12-08

Закрытие находок глубокого аудита v12 (FLOP-014). Исправлены DEEP-01 и
DEEP-03, остальные находки зафиксированы.

### Fixed

- **DEEP-01 (Medium, Wi-Fi).** `wma_inject_init()` использовал
  `qdf_atomic_inc_return(&g_inject_state) != 1` как проверку «кто первый», но
  возвращаемое значение `2` совпадало с `WMA_INJECT_STATE_READY`. Второй
  параллельный вызывающий видел «готово» и работал с ещё не созданными
  списком, спинлоком и work. Теперь состояние трёхступенчатое
  (`UNINIT 0` → `INIT 1` → `READY 2`), захват через
  `atomic_cmpxchg(UNINIT, INIT)`, `READY` выставляется после создания объектов.
  Функция `wma_inject_lazy_init()` удалена: инициализация происходит только в
  `wma_start()`, а `ndo_start_xmit` лишь проверяет `wma_inject_ready()`.
  Попутно убран захват `g_inject_lock` на пути отказа инициализации — лок в
  этот момент мог быть не создан.
  - **Барьеры памяти.** `atomic_set`/`atomic_read` на arm64 — это relaxed
    `WRITE_ONCE`/`READ_ONCE`, поэтому прежний комментарий «никто не увидит
    READY раньше очереди» гарантию не обеспечивал: другой CPU мог прочитать
    флаг, не увидев результат `qdf_list_create()`, и разыменовать
    `NULL anchor.prev` в `list_add_tail()`. Добавлены парные `qdf_wmb()`
    перед публикацией READY и `qdf_rmb()` после её наблюдения.
- **DEEP-03 (Medium, USB userspace).** `usb_arsenal.sh` больше не исполняет
  (`source`) state-файл. `read_state()` принимает файл только с владельцем
  `root:root` и режимом `600`/`400`, разбирает `prev_gadget`/`prev_udc` через
  `sed` и валидирует набор символов (без ведущей точки и без `..`).
  `save_state()` пишет через `umask 077` и выставляет `chown root:root` +
  `chmod 600`.
  - **CWE-59, symlink в world-writable каталоге.** Root писал в
    `/data/local/tmp/{usb_arsenal.state,usb_arsenal.log,usb_arsenal.mode}` по
    предсказуемым путям: подложенный симлинк перенаправлял запись в
    произвольный файл. Добавлен `drop_symlink()` перед каждой такой записью,
    а `read_state()` отказывается читать симлинк.
  - **`usb_arsenal.mode` без проверки владельца.** `cmd_boot()` применял
    сохранённый режим, не проверяя, кто создал файл, поэтому локальный
    пользователь мог заставить root поднять произвольный гаджет (например,
    HID-клавиатуру) при каждой загрузке. Теперь режим применяется только из
    файла с владельцем `root:root` и правами `600`/`400`; `cmd_persist()`
    создаёт его с теми же правами.

### Security

- `security-reports/deep-audit-v12.md` опубликован в разделе
  [Безопасность](security.md).
- **DEEP-04** (`ksu_handle_setresuid`) — принятый риск: код upstream
  KernelSU-Next, фикс ожидается в `rifsxd/KernelSU-Next`. Подробности в
  отчёте, раздел «Accepted Risk: DEEP-04».

### Changed

- `anykernel.sh` (`kernel.string`) и `modules/module.prop` → `v13` /
  `versionCode=13`.
- **`usb_arsenal.sh` переехал в `scripts/usb_arsenal.sh`** и теперь
  отслеживается git. Раньше файл жил untracked внутри клона AnyKernel3, то есть
  правки в него не попадали в историю. `build.sh` получил шаг упаковки: копирует
  его в `AnyKernel3/modules/` и собирает ZIP через `scripts/make_zip.sh`.
- **`scripts/make_zip.sh`** — упаковщик с самопроверкой: удаляет `.ko` от
  прошлой сборки, сверяет `wlan.ko` с `out/` и `usb_arsenal.sh` внутри архива с
  его источником; при расхождении падает. Без этого ZIP уехал бы с `wlan.ko`
  от v12, то есть без фикса DEEP-01, при формально пройденных гейтах.
- `README.md`: имя ZIP-архива → `v13`.

### Verified

- `wlan.ko`: 0 ошибок, 0 предупреждений в `hdd/` и `wma/`.
- Gate Build: `./build.sh ksu` и `./build.sh noksu` → ALL GATES PASSED.
- Gate DEEP-01: `cmpxchg` в `wma_frame_inject.c` присутствует, `lazy_init` —
  0 вхождений.
- Gate DEEP-03: `. "$STATE"` — 0 вхождений, `sh -n` чистый; матрица
  «владелец × режим × содержимое» отбрасывает подложенный файл.
- `mkdocs build --strict` — 0 ошибок, 0 предупреждений.

### Known Issues

- **DEEP-02 (Low).** Гонка между проверкой `wma_inject_ready()` и постановкой
  work в `wma_inject_frame_via_vdev()` против `wma_inject_deinit()`: при SSR
  или выгрузке модуля во время активной инъекции кадр может попасть в очередь
  после уничтожения work. Окно узкое, требуется воспроизведение на железе.
- **DEEP-05 (Medium).** `CONFIG_USER_NS=y` на 4.14, где нет
  `CONFIG_USER_NS_UNPRIVILEGED`. Митигация: `sysctl -w
  user.max_user_namespaces=0` (описана в README и разделе Docker).
- **DEEP-06 (Low).** Wakelock монитора не отпускается в monitor-ветке
  `hdd_stop_adapter()`: после `ip link down` он остаётся до SSR или
  перезагрузки (расход батареи, не memory safety).
- SEC-04, SEC-05, SEC-09, SEC-10, NIT-2 — без изменений с v12.

## [v12-nethunter-beta] — 2026-12-08

Live Monitor Mode без перезагрузки чипа, исправление wakelock, переработка
системы сборки.

### Added

- **Live Monitor Mode (vdev-level).** Переключение в monitor mode через
  `__wlan_hdd_cfg80211_change_iface()` без `pld_power_off`: прошивка WCN3990
  не проходит cold-boot, чип не требует перезапуска.
  - `hdd_switch_to_monitor()`: stop → deinit → `device_mode = MONITOR` →
    radiotap framing + `wlan_mon_drv_ops` → start → `hdd_enable_monitor_rx()`.
  - Обратный переход через `old_mode` в `hdd_change_adapter_mode()` и
    AP-ветку.
  - `netdev_ops` устанавливаются явно (`hdd_set_mon_ops()` /
    `hdd_set_managed_ops()`), без обращения к глобальному conparam.
  - `hdd_mon_mode_ether_setup()` больше не static, сохраняет `IFF_UP`;
    добавлена `hdd_mon_restore_ether_setup()`.
  - `hdd_enable_monitor_rx()`: PS/WoW off, RX-callback, старт очередей,
    best-effort inject-vdev.
- **`build.sh`** в корне репозитория: варианты `ksu`/`noksu`,
  `CCACHE_DIR=/dev/shm/ccache`, `CC="ccache clang"`, `-j$(nproc)` (не более
  12), `LD=aarch64-linux-gnu-ld`, автоматический `gate_check.sh`.
- **`docs/BUILD-BENCHMARKS.md`**: замеры S1–S6, обоснование флагов.
- **`reports/FLOP-012-implementation.md`**, **`security-reports/FLOP-012-review.md`**.

### Fixed

- **RTNL deadlock (дефект v9).** `__hdd_mon_open()` выполняется под
  `ASSERT_RTNL` (`ndo_open`), но вызывал
  `hdd_inject_get_tx_vdev_id()` → `hdd_open_adapter(..., rtnl_held=false)` →
  `register_netdev()` → `rtnl_lock()`. Рекурсивный захват. Параметр
  `rtnl_held` проброшен во все вызовы.
- **`sme_delete_mon_session(WLAN_UMAC_VDEV_ID_MAX)`.** Ветка MONITOR в
  `hdd_stop_adapter()` отправляла удаление сессии с невалидным id, если vdev
  ещё не создан. Добавлен guard по `SME_SESSION_OPENED`.
- **Wakelock в live-пути (NIT-1).** `monitor_mode_wakelock` захватывался
  только в `hdd_driver_mode_change()`. При live-переключении с погашенным
  экраном подсистема уходила в suspend и monitor RX терял кадры. Захват
  добавлен в `hdd_switch_to_monitor()`, освобождение — в rollback и в обоих
  путях выхода из monitor mode, под условием, что лок действительно взят.

### Changed

- `anykernel.sh` (`kernel.string`) и `modules/module.prop` → `v12` /
  `versionCode=12`.
- `README.md`: разделы «Быстрая сборка» и «Сборка вручную», ссылки в Credits.

### Verified

- `wlan.ko`: 0 ошибок, 0 предупреждений в `hdd/` (3 предупреждения в
  `rtl8188eus` предсуществующие).
- Gate Symbols: `hdd_nl_to_qdf_iface_type`, `hdd_switch_to_monitor`,
  `hdd_enable_monitor_rx`, `hdd_mon_restore_ether_setup`, `hdd_set_mon_ops`.
- Ревью SecAuditor: `APPROVE with nits`, UAF / double-free / утечек не найдено
  (`security-reports/FLOP-012-review.md`).

### Known Issues

- **NIT-2: `pdev->monitor_vdev` без NULL-check.** `dp_get_mon_vdev_from_pdev_wifi3()`
  (`dp_main.c:6958`) разыменовывает `pdev->monitor_vdev` без проверки на NULL.
  Если `cdp_vdev_attach` не успел к моменту `hdd_enable_monitor_mode()`,
  возможен NULL-deref. Дефект предсуществующий (есть и на загрузочном пути),
  не внесён FLOP-012. Перенесено на v13.
- Live Monitor Mode не проверен на железе (blind build): принимает ли прошивка
  WCN3990 смену типа vdev in-place без пересоздания pdev.
- Конкуренция MON+STA вне scope FLOP-012.

## [v11-nethunter-beta] — 2026-12-07

Docker (экспериментально), переписанная очередь инъекций mgmt-кадров,
устранены дефекты безопасности в `wma_frame_inject.c`.

### Security

- **SEC-01 (High), UAF при выгрузке модуля.** `g_inject_work` создавался в
  `wma_inject_lazy_init()`, но не уничтожался. При `rmmod wlan` с непустой
  очередью work оставался в `system_wq` и вызывался после освобождения `.text`
  модуля. Добавлена `wma_inject_deinit()`: `qdf_cancel_work()` →
  `qdf_flush_work()` → drain → `qdf_destroy_work()`.
- **SEC-06 (Medium), неполнота фикса SEC-01.** `wma_close()` вызывается не
  всегда: `cds_close()` пропускает его при `wma_needshutdown() == true`
  (флаг выставляется при сбоях SSR и не сбрасывается), а при `NULL`
  `wma_handle` / `wmi_handle` функция выходит по раннему `return`. Теперь
  `wma_inject_deinit()` вызывается в начале `wma_close()` до любых проверок и
  безусловно в `cds_close()` перед ветвлением по `wma_needshutdown()`.
  Функция идемпотентна (ранний выход при непроинициализированном состоянии).
- **SEC-07 (Medium), UAF чтения `psoc`/`pdev` в worker.** `wma_inject_send_one()`
  обращался к `wma_handle->psoc` и `wma_handle->pdev` без ссылок objmgr, а
  `wma_stop()` не останавливал очередь. Добавлены
  `wlan_objmgr_psoc_try_get_ref()` и `wlan_objmgr_pdev_try_get_ref()`
  (`try_`, а не `get_`: при shutdown `get_ref()` ассертит), освобождение —
  на всех путях выхода через метку `free_nbuf`. В `wma_stop()` добавлен
  `wma_inject_deinit()` до разрушения объектов.
- **SEC-03 (Medium), гонка ленивой инициализации.** Monitor-netdev создаётся
  через `alloc_netdev_mq()` с `NUM_TX_QUEUES` 4–5, поэтому `ndo_start_xmit`
  не сериализуется одним qdisc-локом. `static bool g_inject_inited` заменён на
  `qdf_atomic_t g_inject_state` (`UNINIT`/`READY`); инициализация перенесена в
  `wma_start()` (process context); в atomic-пути остался fallback, который при
  проигрыше гонки отбрасывает кадр вместо повторного `qdf_list_create()`.
- **SEC-08 (Low), латентный double free.** На пути отказа
  `qdf_nbuf_put_tail()` вызывался `qdf_nbuf_free()`, хотя
  `__qdf_nbuf_put_tail()` при отказе `pskb_expand_head()` уже выполняет
  `dev_kfree_skb_any()`. Освобождение убрано, `entry->nbuf = NULL`.
- Открыты (Low, задокументированы в `security-reports/`): SEC-04 (нижняя
  граница `rtap_len`), SEC-05 (валидация типа 802.11-кадра), SEC-09 (рассинхрон
  `desc->vdev_id` и WMI `vdev_id`), SEC-10 (утечка адаптера/MAC при отказе
  `hdd_start_adapter()`).

### Added

- **Docker (экспериментально).** Фрагмент
  `arch/arm64/configs/vendor/docker.config`, подключён к сборке; те же символы
  продублированы в `trinket_defconfig` и `trinket_defconfig_noksu`.
  - namespaces: `USER_NS`, `PID_NS`, `IPC_NS`, `NET_NS`, `UTS_NS`,
    `NAMESPACES`
  - cgroup v1: `CGROUPS`, `MEMCG`, `MEMCG_SWAP`, `CGROUP_PIDS`,
    `CGROUP_DEVICE`, `CGROUP_FREEZER`, `CGROUP_CPUACCT`, `BLK_CGROUP`,
    `CPUSETS`
  - storage: `OVERLAY_FS`
  - network: `VETH`, `BRIDGE`, `BRIDGE_NETFILTER`, `MACVLAN`, `IPVLAN`,
    `VXLAN`, `NET_L3_MASTER_DEV`, `DUMMY`
  - IPVS: `IP_VS`, `IP_VS_RR`, `IP_VS_NFCT`, `NETFILTER_XT_MATCH_IPVS`
  - прочее: `SECCOMP`, `SECCOMP_FILTER`, `POSIX_MQUEUE`, `SECURITY_APPARMOR`
  - `NET_L3_MASTER_DEV` добавлен как зависимость `IPVLAN`.
  - `CONFIG_DEFAULT_SECURITY_SELINUX=y` сохранён: AppArmor включён, но не
    является LSM по умолчанию.
- **Очередь инъекций** (`core/wma/src/wma_frame_inject.c`, 3 → 13 КБ):
  ограниченная очередь глубиной 64, отправка из workqueue
  (`ndo_start_xmit` работает в atomic-контексте), backpressure со счётчиком
  `dropped_full`, до 2 повторных попыток, учёт ошибок завершения прошивки
  (`fw_compl_ok`/`fw_compl_err`), `wma_inject_flush()`, статистика
  `wma_inject_get_stats()` / `wma_inject_reset_stats()` с `high_watermark`.
- **Gate 7** в `gate_check.sh`: Docker-символы, символы объекта инъекций,
  отсутствие прямого `wmi_mgmt_unified_cmd_send()`, objmgr-ссылки, наличие
  `wma_inject_start()`, отсутствие неатомарного флага, отсутствие double free
  на пути `qdf_nbuf_put_tail()`.
- **`security-reports/`**: `wcn3990-injection-audit.md` (аудит),
  `wcn3990-injection-audit-peer-review.md` (независимое ревью),
  `SECAUDITOR-USAGE.md` (инструкция по субагенту).

### Changed

- **Передача mgmt-кадров.** Прежний код вызывал `wmi_mgmt_unified_cmd_send()`
  напрямую и не заполнял `mgmt_param.desc_id`, поэтому кадры уходили с
  `desc_id 0` без зарегистрированного дескриптора. Обработчик завершения
  (`tgt_mgmt_txrx_tx_completion_handler`) в этом случае либо не освобождал
  nbuf (утечка памяти и DMA-маппинга), либо освобождал чужой дескриптор; после
  нескольких тысяч кадров пул `mgmt_desc_pool` исчерпывался. Теперь кадры идут
  через `wlan_mgmt_txrx_mgmt_frame_tx()`: дескриптор выделяется из пула,
  refcount пира балансируется, completion освобождает nbuf через
  зарегистрированный `tx_ota_comp_cb`.
- **Поиск пира** по адресам кадра: `i_addr1` → `i_addr2` → `i_addr3`
  (как в `wma_data.c`). Если пир не найден, кадр отбрасывается со счётчиком.
- **`br_netfilter`** переведён из модуля во встроенный
  (`CONFIG_BRIDGE_NETFILTER=y`), набор модулей — 17 вместо 18.
- `anykernel.sh` (`kernel.string`) и `modules/module.prop` → `v11` /
  `versionCode=11`.
- `vmlinux` уменьшен на ~3.5 МБ относительно v8: qcacld вынесен в модуль.

### Verified

- Оба варианта: `ALL GATES PASSED`, включая Gate 7.
- `wma_frame_inject.o`: определены `wma_inject_frame_via_vdev`,
  `wma_inject_get_stats`, `wma_inject_reset_stats`, `wma_inject_flush`,
  `wma_inject_start`, `wma_inject_deinit`.
- Внешние зависимости объекта: `wlan_mgmt_txrx_mgmt_frame_tx` присутствует,
  `wmi_mgmt_unified_cmd_send` отсутствует.
- `wlan_objmgr_psoc_try_get_ref`, `wlan_objmgr_pdev_try_get_ref`,
  `wlan_objmgr_psoc_release_ref`, `wlan_objmgr_pdev_release_ref` — в зависимостях.
- `nm -u wma_main.o` и `nm -u cds_api.o` содержат `wma_inject_deinit`.
- `grep g_inject_inited` — 0 совпадений.
- Docker: 32 символа разрешаются в `=y`; `CONFIG_DEFAULT_SECURITY_SELINUX=y`.
- ZIP-архивы проходят `unzip -t`, содержат 17 `.ko` (включая `wlan.ko`) и все
  скрипты.

### Known issues

- Docker не проверялся на устройстве (blind build).
- `USER_NS` на 4.14 расширяет поверхность локальных атак.
- Инъекции на WCN3990 не проверены на железе.
- Только 2.4 ГГц для встроенного WCN3990.

## [v10-nethunter-beta] — 2026-12-07

KernelSU Next переведён с kprobes на ручной хук.

### Changed

- `trinket_defconfig`: `CONFIG_KSU_KPROBES_HOOK=y` →
  `CONFIG_KSU_MANUAL_HOOK=y`. Обоснование: upstream Kconfig указывает, что
  `KSU_KPROBES_HOOK` не следует использовать на ядрах ниже 5.10.
- Хуки устанавливаются прямыми вызовами: `ksu_handle_sys_reboot`
  (`kernel/reboot.c`), `ksu_handle_setresuid` (`kernel/sys.c`),
  `ksu_handle_execveat` (`fs/exec.c`), `ksu_handle_faccessat` (`fs/open.c`),
  `ksu_handle_stat` (`fs/stat.c`), `ksu_handle_sys_read` (`fs/read_write.c`).
- **Gate 6** в `gate_check.sh`: режим хука, все hook-сайты, символы
  `ksu_handle_*` и `susfs_init` в `vmlinux`.

### Notes

- Версия KernelSU Next не менялась. Вендорный код в `drivers/kernelsu` — tip
  ветки `legacy`, а не тег `v3.4.0-legacy`. Сравнение с upstream:

  | Ref | Совпало файлов | Отличий | Нет в upstream |
  |---|---|---|---|
  | `v3.4.0-legacy` | 36 | 43 | 62 |
  | `v3.4.1` | 12 | 56 | 73 |
  | `v3.4.2` | 14 | 56 | 71 |
  | `legacy` (ветка) | 128 | 13 | 0 |

  Все 13 отличий от ветки — SUSFS-интеграция. Откат на тег удалил бы SUSFS.
- `setup.sh` из upstream не применялся: он делает `git clone` и
  `ln -sf ... kernelsu`, а `drivers/kernelsu` — реальный каталог под git
  (153 файла); симлинк создался бы внутри него. Аргумент `legacy` скрипт
  трактует как `<commit-or-tag>` и выполнил бы `git checkout legacy`.
- Символы `KSU_MANUAL_HOOK` / `KSU_KPROBES_HOOK` определены в
  `drivers/su_variants.Kconfig`; в `drivers/kernelsu/kernel/Kconfig` они
  закомментированы намеренно — иначе дублирование определений.

### Verified

- Оба варианта: `ALL GATES PASSED`, включая Gate 6.
- `CONFIG_KSU_MANUAL_HOOK=y`, `# CONFIG_KSU_KPROBES_HOOK is not set`,
  12 символов `CONFIG_KSU_SUSFS*`.
- В `vmlinux` присутствуют все `ksu_handle_*` и `susfs_init`; строк, связывающих
  KSU с kprobes, — 0.
- Версия в образе: `v3.4.2-legacy`.

## [v9-nethunter-beta] — 2026-12-07

Monitor mode и инъекция mgmt-кадров на встроенном WCN3990.

### Added

- `CONFIG_QCA_CLD_WLAN=m`: qcacld-3.0 собран как `wlan.ko`, что позволяет
  патчить драйвер без перепрошивки boot.
- Патч инъекции (`core/wma/src/wma_frame_inject.c`): mgmt-кадры передаются
  через `wmi_mgmt_unified_cmd_send()` от имени скрытого STA-vdev, созданного
  через `hdd_open_adapter()` / `hdd_start_adapter()`. Прошивка отбрасывает
  mgmt-TX с monitor-vdev, поэтому используется скрытый vdev.
- `wlan_mon_drv_ops.ndo_start_xmit`: у monitor-интерфейса появился TX-путь.
- `enable_monitor.sh`: `boot` / `on` / `off` / `status` / `persist on|off`.
  Запись `con_mode` выполняется в фоне с таймаутом 45 с, без `ip link down`.
- `post-fs-data.sh`: загрузка `wlan.ko` и применение monitor mode до старта
  `system_server` / `WifiService`.
- `recover_wifi.sh`: диагностика, сброс `con_mode`, повторный `insmod`,
  перезапуск Wi-Fi. По умолчанию ничего не удаляет.
- **Gate 5** в `gate_check.sh`: `=m`, наличие `wlan.ko`, символ
  `wma_inject_frame_via_vdev`, vermagic модуля, отсутствие строки
  `Monitor mode not supported`.
- `docs/MONITOR-MODE-TESTERS.md` — инструкция для тестеров.

### Changed

- `anykernel.sh` и `modules/module.prop` → `v9` / `versionCode=9`.
- `vmlinux` уменьшен на ~3.5 МБ: qcacld вынесен в модуль.

### Verified

- Оба варианта: `ALL GATES PASSED`, включая Gate 5.
- `wlan.ko` = 5 836 224 B, vermagic
  `4.14.357 SMP preempt mod_unload modversions aarch64`,
  `wma_inject_frame_via_vdev` определён.
- `strings wlan.ko` не содержит `Monitor mode not supported`.
- В `vmlinux` нет символов qcacld.
- ZIP проходят `unzip -t`, содержат 18 `.ko` и скрипты.

### Known issues

- Только 2.4 ГГц (`BandCapability=1`).
- Живое переключение `con_mode` ненадёжно; для тестов — только «записать → ребут».
- Без `wlan.ko` Wi-Fi не работает: драйвера в ядре нет.
- Инъекция не проверена на железе.

## [v8-nethunter-beta] — 2026-12-07

USB Gadget Arsenal.

### Added

- `CONFIG_USB_CONFIGFS_MASS_STORAGE`, `_RNDIS`, `_ECM`, `_ECM_SUBSET`,
  `_SERIAL`, `_ACM`, явный `CONFIG_CONFIGFS_FS=y`. Скрытые `USB_F_*`
  подтягиваются через `select`.
- `usb_arsenal.sh`: режимы `hid`, `rndis,hid,mass_storage`,
  `ecm,hid,mass_storage`, `mass_storage`, `serial`, `acm`; команды `status`,
  `on`, `off`, `img`, `net`, `persist`, `nopersist`, `hal`. Remount `/config`
  в rw, образ `/data/local/tmp/usb_storage.img` (512 МБ, FAT32 при наличии
  `mkfs.vfat`), настройка `rndis0`/`ecm0` (`192.168.42.129/24`, DHCP через
  `dnsmasq`), boot-keyboard report descriptor для HID.
- `service.sh` применяет сохранённый режим при загрузке.
- **Gate 4** в `gate_check.sh`: USB-configfs-символы, объекты функций,
  `fsg_bind` / `rndis_bind` / `ecm_bind` / `geth_bind` / `acm_bind` /
  `gser_bind` / `hidg_bind` в `vmlinux`.

### Changed

- `anykernel.sh` и `modules/module.prop` → `v8` / `versionCode=8`.

### Verified

- Оба варианта: `ALL GATES PASSED`, включая Gate 4.
- `vmlinux` +401 символ, все относятся к USB-гаджету; удалённых 0.
- Особенности configfs 4.14: serial-функция называется `gser`, а не `serial`;
  HID требует `report_desc` / `report_length` до bind; `gether_set_ifname`
  принимает шаблон ровно с одним `%d`.

## [v7-nethunter-beta] — 2026-12-07

Инъекция кадров mac80211.

### Added

- `net/mac80211/tx.c`: кадры из monitor-интерфейса помечаются
  `IEEE80211_TX_CTL_INJECTED` — отключается ожидание `NO_ACK`, пропускается
  перенумерация sequence-номеров в `ieee80211_tx_h_sequence`, в
  `ieee80211_xmit` не перезаписывается QoS-заголовок.
- `net/mac80211/cfg.c`: из `ieee80211_set_monitor_channel` убрано условие
  `local->open_count == local->monitors`.
- `net/wireless/chan.c`: снят `-EBUSY` при наличии non-monitor интерфейса.
- Инъекция для `rtl8187` и `zd1211rw`. `CONFIG_RTL8187` / `CONFIG_ZD1211RW`
  в текущем конфиге отключены — код не компилируется.

### Changed

- Линковка GNU `ld`, не LLD: при идентичном конфиге `ld.lld` даёт `vmlinux`
  на ~900 КБ больше (`.strtab` +635 КБ, `.rodata` +272 КБ).
- `anykernel.sh` и `modules/module.prop` → `v7` / `versionCode=7`.
- Модули `.ko` собираются отдельно под каждый вариант: при
  `CONFIG_MODULE_SIG=y` у сборок разные ключи подписи.

### Verified

- Оба варианта: `ALL GATES PASSED`.
- `cfg80211_set_monitor_channel` 121 → 104 инструкций,
  `ieee80211_xmit` 72 → 76.
- Паритет конфигов KSU↔NoKSU: 15 символов `CONFIG_KSU*`.

## [v6-nethunter-beta] — 2026-12-07

Два варианта сборки: KSU и NoKSU.

### Added

- `arch/arm64/configs/vendor/trinket_defconfig_noksu` и make-совместимый
  симлинк `trinket_noksu_defconfig` (make ищет базовый конфиг правилом
  `%_defconfig`). Файл — побайтовая копия `trinket_defconfig` минус 14 строк
  `CONFIG_KSU*`.
- Отдельные ZIP: `..._v6_KSU.zip`, `..._v6_NoKSU.zip`.

### Changed

- `anykernel.sh` и `modules/module.prop` → `v6` / `versionCode=6`.

### Not changed

- WALT, тайминги памяти, губернаторы частот и прочие оптимизации не
  добавлялись и не менялись.

### Verified

- `vmlinux`: KSU — 324 символа `ksu_`/`susfs_`, NoKSU — 0.

## [v5-nethunter-beta] — 2026-12-07

Стабильность и совместимость с AOSP.

### Fixed

- `ath9k`: HTC-хелперы переименованы, устранён конфликт символов с
  `qca-wifi-host-cmn`.
- `soc: qcom/ssr`: при сбое SSR выводится `WARN` вместо panic.
- `battery_saver`: исправлен прототип и подключение `cmdline`.
- `arm64: dts: qcom: trinket`: убраны ссылки на несуществующие `cdc_dmic` GPIO.

## [v4-nethunter-beta] — 2026-12-06

Конфигурация и упаковка.

### Added

- `gate_check.sh`: статические гейты после сборки.
- Vendor DTB схема: `Image.gz-dtb` с двумя базовыми DTB (`board-id 0/0`,
  `__symbols__`) и отдельный `dtbo.img` с оверлеем `ginkgo-trinket-overlay`
  (`board-id 34`).

### Changed

- AnyKernel3: `device.name1=willow`, `device.name2=ginkgo`, автоматическая
  прошивка `boot` и `dtbo`.

## [v3-nethunter-beta] — 2026-12-06

Первая публичная blind build.

### Added

- Встроенные драйверы (`=y`): `MT7601U`, `MT76x0U`, `MT76x2U` (бэкпорт mt76 из
  4.19), `RT2800USB`, `ATH9K_HTC`, `RTL8192CU` (включая RTL8188CU),
  `RTL8XXXU`.
- Модули (`=m`): `88XXau.ko` (RTL8812AU/8814AU/8821AU), `8188eu.ko`
  (RTL8188EUS/ETV). Автозагрузка через `service.sh` с логированием.
- Комплект прошивок для встроенных драйверов.

### Fixed

- `CONFIG_KPROBES` был отключён, из-за чего kprobes-хук KernelSU не собирался.

[v12-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v12-nethunter-beta
[v11-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v11-nethunter-beta
[v10-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v10-nethunter-beta
[v9-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v9-nethunter-beta
[v8-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v8-nethunter-beta
[v7-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v7-nethunter-beta
[v6-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v6-nethunter-beta
[v5-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v5-nethunter-beta
[v4-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v4-nethunter-beta
[v3-nethunter-beta]: https://github.com/lixynhay/flop_trinket-mi_kernel/releases/tag/v3-nethunter-beta
