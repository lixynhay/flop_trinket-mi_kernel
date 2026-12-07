# FLOP-012: security review

**Дата:** 2026-12-08
**Ревьюер:** SecAuditor (read-only)
**Baseline:** `4664c8f70`
**Объект:** незакоммиченные изменения FLOP-012
**Отчёт исполнителя:** `reports/FLOP-012-implementation.md`

---

## Вердикт

**APPROVE with nits.**

Блокирующих находок нет: ошибок компиляции нет, UAF, double-free и утечек
памяти в новой ветке не обнаружено. Два замечания — функциональные, не
memory safety; вынесены в отдельный раздел и не блокируют релиз.

---

## 1. RTNL: заявленный фикс v9 корректен — ПРОВЕРЕНО

`cfg80211_change_iface()` содержит `ASSERT_RTNL()`, а `nl80211_pre_doit`
захватывает `rtnl_lock()` для команд с `NEED_NETDEV`. Значит в
`change_iface` RTNL удерживается, и вызов
`hdd_enable_monitor_rx()` → `hdd_inject_get_tx_vdev_id(hdd_ctx, true)`
корректен.

`hdd_register_interface(adapter, rtnl_held)` выбирает `register_netdevice()`
вместо `register_netdev()` при `rtnl_held == true`. Оба вызова
`hdd_inject_get_tx_vdev_id` передают `true` (`wlan_hdd_main.c:2729`,
`:2807`). Третьих вызовов нет — `grep` подтвердил ровно два.

`hdd_trigger_psoc_idle_restart()` (`wlan_hdd_main.c:11798`) содержит
`QDF_BUG(rtnl_is_locked())`. И в `change_iface`, и в `__hdd_mon_open` RTNL
действительно удерживается, поэтому assert не сработает.

**Результат:** рекурсивного захвата RTNL нет, дефект v9 устранён.

## 2. AC-3: `pld_power_off` не достигается — ПРОВЕРЕНО

`pld_power_off` встречается ровно в двух местах:

| Место | Контекст |
|---|---|
| `wlan_hdd_main.c:4028` | error-rollback в `hdd_wlan_start_modules` |
| `wlan_hdd_main.c:14136` | `hdd_wlan_stop_modules`, под `IS_IDLE_STOP` |

Новая цепочка `hdd_switch_to_monitor()` → `hdd_stop_adapter()` /
`hdd_deinit_adapter()` / `hdd_start_adapter()` / `hdd_enable_monitor_rx()`
не вызывает `hdd_wlan_stop_modules()`. `hdd_trigger_psoc_idle_restart()`
при `driver_status == DRIVER_MODULES_ENABLED` — no-op, иначе ведёт только к
`hdd_wlan_start_modules()` (power on).

**Результат:** AC-3 выполнен.

## 3. Фикс `sme_delete_mon_session(WLAN_UMAC_VDEV_ID_MAX)` — ПРОВЕРЕНО

`hdd_stop_adapter()` (`wlan_hdd_main.c:7106-7123`): guard
`if (!test_bit(SME_SESSION_OPENED, &adapter->event_flags)) break;` стоит
перед `hdd_monitor_mode_vdev_status()` и `sme_delete_mon_session()`.
`hdd_vdev_destroy()` (`:5399`) сам проверяет тот же бит, поэтому guard
согласован и существующий путь не ломает.

## 4. `hdd_is_client_mode(MONITOR)`: регрессий нет — ПРОВЕРЕНО

Перехват `new_mode == QDF_MONITOR_MODE` стоит на
`wlan_hdd_cfg80211.c:17247`, до state machine (`:17258`), поэтому переход
*в* monitor в ветку client→client не попадает.

Обратные переходы:

| Переход | Путь | Корректность |
|---|---|---|
| MONITOR → STA/P2P_*/IBSS | `hdd_change_adapter_mode()`, ветка `old_mode == QDF_MONITOR_MODE` (`:17004-17016`) | восстанавливает ether-фрейминг и `wlan_drv_ops` |
| MONITOR → SAP/P2P_GO | AP-ветка (`:17284`), `hdd_mon_restore_ether_setup()` до присваивания `device_mode` | корректно |

**Результат:** все три места использования `hdd_is_client_mode` проверены,
регрессий нет.

## 5. Rollback по AC-4 — консистентен

`hdd_start_station_adapter()` (`wlan_hdd_main.c:12234`) при отказе
`hdd_vdev_create()` возвращает ошибку **без** установки `SME_SESSION_OPENED`.
Если падает `hdd_init_station_mode()`, vdev уже создан и бит установлен —
rollback через `hdd_stop_adapter()` (monitor-ветка) его снесёт. Логика
`test_bit(SME_SESSION_OPENED)` в метке `restore_station` правильная.

`hdd_mon_restore_ether_setup()` (`:2632`) через `ether_setup()`
восстанавливает `ARPHRD_ETHER`, `header_ops`, `mtu`, `tx_queue_len`,
`addr_len`; `IFF_UP` сохраняется явно. `hdd_set_managed_ops()` ставит
`wlan_drv_ops` без обращения к глобальному conparam.

Rollback целиком завершается внутри `hdd_switch_to_monitor()`, до возврата
в `change_iface`, поэтому `policy_mgr_set_concurrency_mode()` на метке `err:`
видит уже восстановленный `device_mode`.

## 6. Жизненный цикл `netdev_ops` при отказе старта — дефекта нет

Вопрос: остаётся ли `adapter->dev` с освобождёнными `netdev_ops`, если
`hdd_start_adapter()` упадёт после `hdd_deinit_adapter()`?

Ответ: `netdev_ops` — статический объект (`wlan_drv_ops` / `wlan_mon_drv_ops`
в `.rodata`), он не освобождается. `hdd_deinit_adapter()` не освобождает
`adapter->dev`: `net_device` живёт до `hdd_cleanup_adapter()`. При отказе
rollback выставляет `hdd_set_managed_ops()` до повторного
`hdd_start_adapter()`. UAF нет.

## 7. Утечки памяти — не найдено

- `hdd_enable_monitor_rx()`: при отказе `hdd_set_mon_rx_cb()` или
  `hdd_enable_monitor_mode()` выходит раньше `hdd_inject_get_tx_vdev_id()`;
  rollback в вызывающем снимает vdev.
- Inject-vdev: создаётся через `hdd_open_adapter()`; при отказе старта
  `hdd_inject_get_tx_vdev_id()` освобождает MAC (`wlan_hdd_release_intf_addr`)
  и возвращает `-1`. Регистрация vdev откатывается вместе с vdev.
- Wakelock: в live-пути **не берётся** — см. NIT-1 ниже (не утечка).

## 8. Контекст исполнения — корректно

`change_iface` — process context под `osif_psoc_sync`. `hdd_switch_to_monitor`
и `hdd_enable_monitor_rx` вызывают функции, которые могут спать
(`hdd_start_adapter`, `hdd_stop_adapter`, `qdf_wait_for_event_completion`).
В atomic/softirq путях они не вызываются: единственный вызов —
`__wlan_hdd_cfg80211_change_iface`, который сам в process context.

---

## Замечания (не блокирующие)

### NIT-1: wakelock не берётся в live-пути — функциональное ограничение

`monitor_mode_wakelock` захватывается только в `hdd_driver_mode_change()`
(`wlan_hdd_main.c:16682`) и освобождается в `:16514` и `:9166`.
`hdd_switch_to_monitor()` и `hdd_enable_monitor_rx()` его не трогают.

Следствие: при live-переключении с погашенным экраном подсистема может
уходить в suspend, и monitor RX будет терять кадры. На загрузочном пути
(`con_mode=4`) wakelock берётся, поэтому там проблемы нет.

Рекомендация: либо брать/освобождать wakelock в
`hdd_switch_to_monitor()`/`hdd_change_adapter_mode()`, либо явно
задокументировать ограничение. Не блокирует: это не memory safety.

### NIT-2: `pdev->monitor_vdev` без NULL-check — предсуществующее

`dp_get_mon_vdev_from_pdev_wifi3()` (`dp_main.c:6958`) разыменовывает
`pdev->monitor_vdev` без проверки на NULL. Если `cdp_vdev_attach` не успел
к моменту `hdd_enable_monitor_mode()`, возможен NULL-deref.

Тот же риск существует на загрузочном пути, то есть дефект не внесён
FLOP-012. На live-пути его стоит проверить на железе.

### NIT-3: остаточный RX после выхода из monitor — дефекта нет

Проверено: `hdd_set_mon_rx_cb()` регистрирует колбэки **per-vdev** через
`cdp_vdev_register(soc, adapter->vdev_id, ...)`. При
`hdd_change_adapter_mode()` вызывается `hdd_stop_adapter()` →
`hdd_vdev_destroy()`, который удаляет vdev и вместе с ним регистрацию в CDP.
Отдельного `hdd_disable_monitor_rx()` не требуется.

---

## Проверено, дефекта нет

- рекурсивный захват RTNL (дефект v9) — устранён;
- `pld_power_off` на новом пути — недостижим;
- `sme_delete_mon_session(WLAN_UMAC_VDEV_ID_MAX)` — закрыт guard'ом;
- регрессии в `hdd_is_client_mode` — отсутствуют;
- double-free / UAF в rollback — отсутствуют;
- утечки MAC при отказе inject-vdev — освобождается;
- остаточный monitor RX после выхода из режима — снимается с vdev.

## Gate Build (независимая пересборка)

Пересобрал qcacld самостоятельно (`-j12`, ccache, флаги из `build.sh`):

```
CC [M] .../wlan_hdd_cfg80211.o
CC [M] .../wlan_hdd_main.o
LD [M] .../wlan.o
MODPOST 17 modules
LD [M] .../wlan.ko
MODULES_RC=0
```

| Метрика | Значение |
|---|---|
| errors | **0** |
| warnings в `hdd/` | **0** |
| warnings всего | 3 — все в `rtl8188eus` (предсуществующие, см. README) |
| `wlan.ko` | 5 831 336 B, md5 `f0b18d0025a7fdf852a20436b1851fca` |

Gate Symbols:

```
hdd_nl_to_qdf_iface_type          PRESENT
hdd_enable_monitor_rx             T
hdd_mon_restore_ether_setup       T
hdd_set_mon_ops                   T
hdd_switch_to_monitor             t
```

Замечание по артефакту: независимая сборка дала `wlan.ko` на 48 байт больше
заявленного исполнителем (5 831 288 B, md5 `654ebe14...`). Разница —
подпись модуля/метаданные сборки; текущий исходник компилируется и линкуется
чисто, что и подтверждено пересборкой с нуля двух затронутых объектов.

## Что не удалось проверить

- Поведение на железе: принимает ли прошивка WCN3990 смену типа vdev
  in-place без пересоздания pdev. Blind build, устройства нет.
- Поддерживает ли firmware конкуренцию MON+STA (вне scope FLOP-012).
- NIT-2 на live-пути: успевает ли `cdp_vdev_attach` до
  `hdd_enable_monitor_mode()` при переключении на работающей системе.
- Context7 не содержит qcacld-3.0 и документации ядра; `websearch`
  недоступен (HTTP 402); graphify не установлен. Номера CVE не
  подтверждались.
