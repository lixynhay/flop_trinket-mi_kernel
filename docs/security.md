# Безопасность

Аудиты лежат в `security-reports/` репозитория.

## Аудит инъекций WCN3990

`security-reports/wcn3990-injection-audit.md`

| ID | Severity | Дефект | Статус |
|---|---|---|---|
| SEC-01 | High | workqueue не уничтожалась при выгрузке модуля → UAF | исправлено |
| SEC-02 | Medium | блокировка неинициализированного спинлока в stats-API | исправлено |
| SEC-03 | Medium | гонка ленивой инициализации при `NUM_TX_QUEUES` > 1 | исправлено |
| SEC-04 | Low | `rtap_len` без нижней границы | открыто |
| SEC-05 | Low | нет валидации типа 802.11-кадра | открыто |
| SEC-06 | Medium | фикс SEC-01 не покрывал ранние `return` и путь `wma_needshutdown()` | исправлено |
| SEC-07 | Medium | worker без ссылок на `psoc`/`pdev`, SSR не останавливал очередь | исправлено |
| SEC-08 | Low | латентный double free при отказе `qdf_nbuf_put_tail()` | исправлено |
| SEC-09 | Low | рассинхрон `desc->vdev_id` и WMI `vdev_id` | открыто |
| SEC-10 | Low | утечка адаптера/MAC при отказе `hdd_start_adapter()` | открыто |

## FLOP-012: live monitor mode

`security-reports/FLOP-012-review.md` — вердикт `APPROVE with nits`.

Блокирующих находок нет: UAF, double-free и утечек не обнаружено.
Два замечания вынесены отдельно: wakelock в live-пути (исправлен в v12) и
`pdev->monitor_vdev` без NULL-check (`dp_main.c:6958`, предсуществующее,
перенесено на v13).

## Глубокий аудит v12 (FLOP-014)

Гейты сборки v14: `security-reports/v14-gates.md` — 101 проверка для KSU и 88 для NoKSU, все пройдены. Gate 8 добавлен в v14 и проверяет EROFS/SquashFS.

`security-reports/deep-audit-v12.md` — статический аудит всех кастомных
модификаций v12: Wi-Fi (qcacld-3.0 + mac80211), USB Gadget, Docker/namespaces,
KernelSU/SUSFS. Покрыты все четыре подсистемы; для `qcacld-3.0` построен
отдельный граф вызовов (27 813 узлов), потому что основной граф его не
содержит.

| ID | Severity | Дефект | Статус |
|---|---|---|---|
| DEEP-01 | Medium | `wma_inject_init()`: `atomic_inc_return() != 1` и `READY = 2` — второй параллельный вызывающий видел «готово» и работал с неинициализированными списком, спинлоком и work | исправлено в v13 |
| DEEP-02 | Low | гонка enqueue/deinit при SSR или выгрузке модуля | известно, v15 |
| DEEP-03 | Medium | `usb_arsenal.sh` исполнял (`source`) state-файл из `/data/local/tmp`, писабельного shell-пользователем | исправлено в v13 |
| DEEP-04 | Medium | `ksu_handle_setresuid()` выполняет `disable_seccomp()` и `ksu_install_fd()` до проверки прав (upstream KernelSU-Next) | принятый риск |
| DEEP-05 | Medium | `CONFIG_USER_NS=y` на 4.14 без `USER_NS_UNPRIVILEGED` | митигация в README |
| DEEP-06 | Low | wakelock монитора не отпускается при `ip link down` | известно, v15 |

Critical и High не найдено. Проверено без находок: границы `f_hid`
report descriptor и EP0-буфера, SCSI LBA и CBW в `f_mass_storage`, `ifname` в
`u_ether`, отсутствие `FS_USERNS_MOUNT` у overlayfs, таблица прав ioctl в KSU,
root-гейт SUSFS, refcount и владение nbuf в инъекции, а также `wma_fill_tx_stats`
(upstream-фикс OOB в tx_stats в дереве уже присутствует).

## v14: совместимость с прошивками

v14 включает EROFS и SquashFS — до этого прошивка с образами `system`/`vendor`
в EROFS не могла их смонтировать (бутлуп на старте). Обе ФС собраны в ядро и
проверяются Gate 8 на каждой сборке: конфиг-символы, декомпрессоры, символы в
`vmlinux` и регистрация имён ФС.

Подробности: [Совместимость с прошивками](rom-compatibility.md).

Номера CVE для наших путей не подтверждены: Context7 не содержит qcacld-3.0 и
документации ядра, `websearch` недоступен. Сверка велась по сообщениям коммитов
upstream через GitHub API; номера не выдумывались.

## Исправленные дефекты v9

- **RTNL deadlock**: `__hdd_mon_open()` под `ASSERT_RTNL` вызывал
  `hdd_open_adapter(..., rtnl_held=false)` → `register_netdev()` →
  `rtnl_lock()`.
- **`sme_delete_mon_session(WLAN_UMAC_VDEV_ID_MAX)`**: удаление сессии по
  невалидному id при отсутствующем vdev.
