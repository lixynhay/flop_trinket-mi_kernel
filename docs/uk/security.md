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

## Виправлені дефекти v9

- **RTNL deadlock**: `__hdd_mon_open()` під `ASSERT_RTNL` викликав
  `hdd_open_adapter(..., rtnl_held=false)` → `register_netdev()` →
  `rtnl_lock()`.
- **`sme_delete_mon_session(WLAN_UMAC_VDEV_ID_MAX)`**: видалення сесії за
  невалідним id, коли vdev ще не створено.
