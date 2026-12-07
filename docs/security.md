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

## Исправленные дефекты v9

- **RTNL deadlock**: `__hdd_mon_open()` под `ASSERT_RTNL` вызывал
  `hdd_open_adapter(..., rtnl_held=false)` → `register_netdev()` →
  `rtnl_lock()`.
- **`sme_delete_mon_session(WLAN_UMAC_VDEV_ID_MAX)`**: удаление сессии по
  невалидному id при отсутствующем vdev.
