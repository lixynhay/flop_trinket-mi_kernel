# Безпека

Аудити лежать у `security-reports/` репозиторію.

## Аудит ін'єкцій WCN3990

`security-reports/wcn3990-injection-audit.md`

| ID | Severity | Дефект | Статус |
|---|---|---|---|
| SEC-01 | High | workqueue не знищувалася при вивантаженні модуля → UAF | виправлено |
| SEC-02 | Medium | блокування неініціалізованого спінлока в stats-API | виправлено |
| SEC-03 | Medium | гонка лінивої ініціалізації при `NUM_TX_QUEUES` > 1 | виправлено |
| SEC-04 | Low | `rtap_len` без нижньої межі | відкрито |
| SEC-05 | Low | немає валідації типу 802.11-кадра | відкрито |
| SEC-06 | Medium | фікс SEC-01 не покривав ранні `return` і шлях `wma_needshutdown()` | виправлено |
| SEC-07 | Medium | worker без посилань на `psoc`/`pdev`, SSR не зупиняв чергу | виправлено |
| SEC-08 | Low | латентний double free при відмові `qdf_nbuf_put_tail()` | виправлено |
| SEC-09 | Low | розсинхрон `desc->vdev_id` і WMI `vdev_id` | відкрито |
| SEC-10 | Low | витік адаптера/MAC при відмові `hdd_start_adapter()` | відкрито |

## FLOP-012: live monitor mode

`security-reports/FLOP-012-review.md` — вердикт `APPROVE with nits`.

Блокуючих знахідок немає: UAF, double-free і витоків не виявлено.
Два зауваження винесені окремо: wakelock у live-шляху (виправлено у v12) і
`pdev->monitor_vdev` без NULL-check (`dp_main.c:6958`, наявне раніше,
перенесено на v13).

## Глибокий аудит v12 (FLOP-014)

Гейти збирання v13: [`security-reports/v13-gates.md`](https://github.com/lixynhay/flop_trinket-mi_kernel/blob/floppy-unity/security-reports/v13-gates.md) — 87 перевірок для KSU і 74 для NoKSU, усі пройдені.

`security-reports/deep-audit-v12.md` — статичний аудит усіх кастомних
модифікацій v12: Wi-Fi (qcacld-3.0 + mac80211), USB Gadget, Docker/namespaces,
KernelSU/SUSFS. Покрито всі чотири підсистеми; для `qcacld-3.0` побудовано
окремий граф викликів (27 813 вузлів), бо основний граф його не містить.

| ID | Severity | Дефект | Статус |
|---|---|---|---|
| DEEP-01 | Medium | `wma_inject_init()`: `atomic_inc_return() != 1` і `READY = 2` — другий паралельний виклик бачив «готово» і працював із неініціалізованими списком, спінлоком і work | виправлено у v13 |
| DEEP-02 | Low | гонка enqueue/deinit при SSR або вивантаженні модуля | відомо, v14 |
| DEEP-03 | Medium | `usb_arsenal.sh` виконував (`source`) state-файл із `/data/local/tmp`, доступного shell-користувачу | виправлено у v13 |
| DEEP-04 | Medium | `ksu_handle_setresuid()` виконує `disable_seccomp()` і `ksu_install_fd()` до перевірки прав (upstream KernelSU-Next) | прийнятий ризик |
| DEEP-05 | Medium | `CONFIG_USER_NS=y` на 4.14 без `USER_NS_UNPRIVILEGED` | пом'якшення в README |
| DEEP-06 | Low | wakelock монітора не звільняється при `ip link down` | відомо, v14 |

Critical і High не знайдено. Перевірено без знахідок: межі `f_hid`
report descriptor і EP0-буфера, SCSI LBA та CBW у `f_mass_storage`, `ifname` у
`u_ether`, відсутність `FS_USERNS_MOUNT` в overlayfs, таблиця прав ioctl у KSU,
root-гейт SUSFS, refcount і володіння nbuf в ін'єкції, а також `wma_fill_tx_stats`
(upstream-фікс OOB у tx_stats у дереві вже присутній).

Номери CVE для наших шляхів не підтверджено: Context7 не містить qcacld-3.0 і
документації ядра, `websearch` недоступний. Звірка велася за повідомленнями
комітів upstream через GitHub API; номери не вигадувалися.

## Виправлені дефекти v9

- **RTNL deadlock**: `__hdd_mon_open()` під `ASSERT_RTNL` викликав
  `hdd_open_adapter(..., rtnl_held=false)` → `register_netdev()` →
  `rtnl_lock()`.
- **`sme_delete_mon_session(WLAN_UMAC_VDEV_ID_MAX)`**: видалення сесії за
  невалідним id, коли vdev ще не створено.
