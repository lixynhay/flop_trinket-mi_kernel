# FLOP-012: Live Monitor Mode (vdev-level) - реализация

**Дата:** 2026-12-08
**База:** `cbcb7d4df` (ветка `floppy-unity`), рабочее дерево изменено, не закоммичено
**Область:** `core/hdd/inc/wlan_hdd_main.h`, `core/hdd/src/wlan_hdd_main.c`,
`core/hdd/src/wlan_hdd_cfg80211.c`

---

## 0. Расхождение с ТЗ

ТЗ (AC-1) указывает `core/hdd/src/wlan_hdd_main.c` как место `hdd_is_client_mode()`.
Фактически функция - `static` в **`core/hdd/src/wlan_hdd_cfg80211.c:17046`**
(до правок - 17038; сместилась из-за добавленного блока в
`hdd_change_adapter_mode`). Правка выполнена там.

---

## 1. Что изменено

### 1.1 `core/hdd/inc/wlan_hdd_main.h` (+51)

| Строка | Суть |
|---|---|
| 2656-2677 | Прототипы `hdd_mon_mode_ether_setup()`, `hdd_mon_restore_ether_setup()`, `hdd_set_managed_ops()` - безусловные |
| 2681-2694 | Под `#ifdef FEATURE_MONITOR_MODE_SUPPORT`: `hdd_set_mon_ops()`, `hdd_enable_monitor_rx()` |
| 2696-2703 | `#else`: inline-заглушки для обоих (сборка без фичи не падает) |

### 1.2 `core/hdd/src/wlan_hdd_main.c` (+127/-7)

| Строка | Суть |
|---|---|
| 2600-2630 | `hdd_mon_mode_ether_setup()`: снят `static`; сохраняется бит `IFF_UP` (иначе `dev->flags = ...` сбрасывал бы административный UP у уже поднятого netdev) |
| 2632-2652 | **ново**: `hdd_mon_restore_ether_setup()` - `ether_setup()` + `tx_queue_len = HDD_NETDEV_TX_QUEUE_LEN` + восстановление `IFF_UP` |
| 48-49, 4992-4993 | `hdd_inject_get_tx_vdev_id(hdd_ctx, bool rtnl_held)` - **фикс дефекта v9** (см. 6.1) |
| 2688 | `__hdd_mon_open()`: `con_mode == QDF_GLOBAL_MONITOR_MODE` -> `adapter->device_mode == QDF_MONITOR_MODE` (убрана скрытая зависимость от глобального conparam) |
| 2766-2818 | **ново**: `hdd_enable_monitor_rx()` - PS/WoW off, `hdd_set_mon_rx_cb()`, `hdd_enable_monitor_mode()`, старт очередей/carrier, best-effort inject-vdev |
| 5115-5133 | **ново**: `hdd_set_managed_ops()` - явные station `netdev_ops`, без чтения conparam |
| 5135-5150 | **ново**: `hdd_set_mon_ops()` - явные `wlan_mon_drv_ops` |
| 7108-7120 | `hdd_stop_adapter()` ветка `QDF_MONITOR_MODE`: teardown только при `SME_SESSION_OPENED` - **фикс дефекта v9** (см. 6.2) |

### 1.3 `core/hdd/src/wlan_hdd_cfg80211.c` (+137/-1)

| Строка | Суть |
|---|---|
| 17046-17068 | **AC-1**: `QDF_MONITOR_MODE` добавлен в `hdd_is_client_mode()` |
| 17004-17016 | `hdd_change_adapter_mode()`: `old_mode` + восстановление ether-фрейминга и явных ops при выходе из monitor |
| 17082-17172 | **AC-2/AC-4**: новая `hdd_switch_to_monitor()` с rollback |
| 17247-17262 | **AC-2**: перехват `new_mode == QDF_MONITOR_MODE` ДО state machine |
| 17284-17285 | AP-ветка: восстановление ether-фрейминга при выходе из monitor |
---

## 2. AC-1 - `hdd_is_client_mode()`

```c
static bool hdd_is_client_mode(enum QDF_OPMODE mode)
{
	switch (mode) {
	case QDF_STA_MODE:
	case QDF_P2P_CLIENT_MODE:
	case QDF_P2P_DEVICE_MODE:
	case QDF_IBSS_MODE:
		/*
		 * Monitor shares the station vdev lifecycle: it is started with
		 * hdd_start_station_adapter() and torn down by the station branch of
		 * hdd_stop_adapter()/hdd_deinit_adapter(). Treating it as a client
		 * mode lets monitor->STA/AP transitions reuse that lifecycle.
		 *
		 * A switch *to* monitor never reaches the client->client path: it
		 * is intercepted earlier in __wlan_hdd_cfg80211_change_iface().
		 */
	case QDF_MONITOR_MODE:
		return true;
	default:
		return false;
	}
}
```

**Обоснование безопасности.** Утверждение "MONITOR не попадёт в client-to-client
путь" проверено кодом: перехват стоит на строке 17247, state machine начинается
на 17264 (`if (hdd_is_client_mode(adapter->device_mode))`), т.е. **раньше**.

```c
	policy_mgr_clear_concurrency_mode(hdd_ctx->psoc, adapter->device_mode);   /* 17245 */

	if (new_mode == QDF_MONITOR_MODE) {                                       /* 17247 */
		errno = hdd_switch_to_monitor(adapter, iff_up);
		if (errno)
			goto err;
		ndev->ieee80211_ptr->iftype = type;
		hdd_lpass_notify_mode_change(adapter);
		goto err;   /* общий хвост: policy_mgr_set_concurrency_mode() */
	}

	if (hdd_is_client_mode(adapter->device_mode)) {                           /* 17264 */
```

Роль AC-1 - только **обратные** переходы: при `device_mode == MONITOR` и
`new_mode == STA/P2P_*` нужен client-to-client путь (`hdd_change_adapter_mode`),
который и восстанавливает ether-фрейминг. При `new_mode == MONITOR` ветка
17247 срабатывает первой и в state machine управление не уходит.

Существующие переходы STA/SAP/P2P не затронуты: для всех них
`new_mode != QDF_MONITOR_MODE`, а `hdd_is_client_mode()` на их режимах даёт те же
значения, что и раньше.

---

## 3. AC-2 - переход client -> monitor

```c
static int hdd_switch_to_monitor(struct hdd_adapter *adapter, bool iff_up)
{
	struct hdd_context *hdd_ctx = WLAN_HDD_GET_CTX(adapter);
	struct net_device *dev = adapter->dev;
	int errno;

	hdd_enter_dev(dev);

	hdd_stop_adapter(hdd_ctx, adapter);         /* disconnect + vdev delete, синхронно */
	hdd_deinit_adapter(hdd_ctx, adapter, true);

	adapter->device_mode = QDF_MONITOR_MODE;
	memset(&adapter->session, 0, sizeof(adapter->session));
	adapter->wdev.iftype = NL80211_IFTYPE_MONITOR;

	hdd_mon_mode_ether_setup(dev);              /* ARPHRD_IEEE80211_RADIOTAP + mtu */
	hdd_set_mon_ops(dev);                       /* wlan_mon_drv_ops, без conparam */

	if (!iff_up) {
		hdd_exit();
		return 0;                           /* vdev создаст hdd_mon_open() */
	}

	errno = hdd_start_adapter(adapter);         /* vdev create + init_station_mode */
	if (errno) {
		hdd_err("Failed to start monitor adapter: %d", errno);
		goto restore_station;
	}

	errno = hdd_enable_monitor_rx(adapter);     /* set_mon_rx_cb + enable_monitor_mode */
	if (errno) {
		hdd_err("Failed to enable monitor RX: %d", errno);
		goto restore_station;
	}

	hdd_exit();
	return 0;

restore_station:
	...
}
```

Почему `hdd_enable_monitor_rx()` нужен отдельно: netdev уже `IFF_UP`,
`ndo_open` (`hdd_mon_open`) повторно **не вызывается**, поэтому RX-обвязка
monitor-режима не выполнится сама.

### 3.1 Обратный переход monitor -> client

`hdd_change_adapter_mode()`:

```c
	enum QDF_OPMODE old_mode = adapter->device_mode;
	...
	hdd_stop_adapter(hdd_ctx, adapter);
	hdd_deinit_adapter(hdd_ctx, adapter, true);
	adapter->device_mode = new_mode;
	memset(&adapter->session, 0, sizeof(adapter->session));

	if (old_mode == QDF_MONITOR_MODE) {
		hdd_mon_restore_ether_setup(netdev);
		hdd_set_managed_ops(netdev);
	} else {
		hdd_set_station_ops(netdev);
	}
```

monitor -> AP - в AP-ветке, до присваивания `device_mode`:

```c
	if (adapter->device_mode == QDF_MONITOR_MODE)
		hdd_mon_restore_ether_setup(adapter->dev);
	adapter->device_mode = new_mode;
```

`hdd_set_station_ops()` сознательно **не** используется в monitor-ветках: он
читает `cds_get_conparam()`, который при живом переключении остаётся равен
`QDF_GLOBAL_MISSION_MODE` (или `MONITOR` при загрузке в monitor) и не отражает
текущий тип интерфейса.
---

## 4. AC-3 - `pld_power_off` на новом пути не вызывается

`pld_power_off()` имеет ровно два вызова в HDD:

```
core/hdd/src/wlan_hdd_main.c:4028   (hdd_wlan_stop_modules, error path)
core/hdd/src/wlan_hdd_main.c:14136  (hdd_wlan_stop_modules)
```

Цепочка нового пути:

```
cfg80211_change_iface()                         net/wireless/util.c (ASSERT_RTNL)
  rdev_change_virtual_intf()
    _wlan_hdd_cfg80211_change_iface()           cfg80211.c (osif_vdev_sync_trans)
      __wlan_hdd_cfg80211_change_iface()
        hdd_trigger_psoc_idle_restart()         cfg80211.c:17238
          -> driver_status == DRIVER_MODULES_ENABLED ? return 0   <-- норма: no-op
          -> иначе pld_idle_restart(..., hdd_psoc_idle_restart)
                     hdd_psoc_idle_restart -> hdd_wlan_start_modules()  (power ON, не OFF)
        hdd_switch_to_monitor()                 cfg80211.c:17102
          hdd_stop_adapter()                    main.c:6927
          hdd_deinit_adapter()                  main.c:5860
          hdd_mon_mode_ether_setup()            main.c:2613
          hdd_set_mon_ops()                     main.c:5145
          hdd_start_adapter()                   main.c:2897
          hdd_enable_monitor_rx()               main.c:2781
            hdd_mon_turn_off_ps_and_wow()   -> ucfg_pmo_* (без PLD)
            hdd_set_mon_rx_cb()             -> cdp_vdev_register/cdp_peer_register
            hdd_enable_monitor_mode()       -> cdp_set_monitor_mode
            wlan_hdd_netif_queue_control()  -> netif_*
            hdd_inject_get_tx_vdev_id()     -> hdd_open_adapter/hdd_start_adapter
```

Проверено grep-ом: ни `hdd_stop_adapter`, ни `hdd_deinit_adapter`, ни
`hdd_start_adapter`, ни `hdd_open_adapter`, ни `hdd_enable_monitor_rx` не
содержат обращений к `pld_*` и не вызывают `hdd_wlan_stop_modules`.

`hdd_trigger_psoc_idle_restart` - **предсуществующий** вызов (был в
`change_iface` до правок, выполняется для всех смен типа, включая STA->SAP), и он
ведёт только к `hdd_wlan_start_modules` (power-on). Единственный `pld_power_off`
внутри `hdd_wlan_start_modules` - это error-rollback после неудачного
`pld_power_on`, т.е. недостижим на успешном пути.

**Вывод: путь `change_iface` -> monitor не доходит до `hdd_wlan_stop_modules`,
питание подсистемы не снимается, firmware не проходит cold-boot.**

---

## 5. AC-4 - rollback

Пошагово, при падении `hdd_start_adapter()` или `hdd_enable_monitor_rx()`:

1. `if (test_bit(SME_SESSION_OPENED, &adapter->event_flags))` -
   `hdd_start_adapter()` мог успеть создать vdev до отказа
   (`hdd_vdev_create()` -> `hdd_init_station_mode()`), поэтому teardown
   выполняется по фактическому наличию vdev, а не по факту вызова.
2. `hdd_stop_adapter()` - `device_mode` на этот момент ещё `QDF_MONITOR_MODE`,
   поэтому идёт ветка monitor: `sme_delete_mon_session` + `hdd_vdev_destroy`
   (с ожиданием `vdev_destroy_event`).
3. `hdd_deinit_adapter()` - `hdd_deinit_station_mode` (TX/RX, WMM).
4. `adapter->device_mode = QDF_STA_MODE`, `session` обнулён,
   `adapter->wdev.iftype = NL80211_IFTYPE_STATION`.
5. `hdd_mon_restore_ether_setup(dev)` - возврат `ARPHRD_ETHER`, `header_ops`,
   `mtu`, `tx_queue_len`; `IFF_UP` сохраняется.
6. `hdd_set_managed_ops(dev)` - `wlan_drv_ops` (не через conparam).
7. `hdd_start_adapter()` - best-effort возврат STA (ошибка только логируется:
   адаптер уже консистентен - vdev нет, `device_mode` = STA).
8. `return errno` (отрицательный) -> в `change_iface` `goto err` ->
   `policy_mgr_set_concurrency_mode(psoc, adapter->device_mode)` увидит **STA**,
   т.к. `device_mode` уже восстановлен. Маска конкуренции консистентна.

**Порядок относительно `policy_mgr_set_concurrency_mode`:** rollback выполняется
целиком внутри `hdd_switch_to_monitor()`, до возврата в `change_iface`; метка
`err:` срабатывает позже и всегда видит итоговый режим. Состояние
"vdev удалён, а `device_mode` уже MONITOR" невозможно: `device_mode`
переключается в MONITOR до старта, но при любом отказе сначала делается
teardown, потом присваивается STA.

`iff_up == false`: vdev не создаётся вовсе, `device_mode` = MONITOR, netdev
размечен как radiotap; `hdd_mon_open()` при последующем `ip link set up`
создаст vdev (проверка `adapter->device_mode == QDF_MONITOR_MODE`, main.c:2688).
---

## 6. Найденные дефекты v9 (исправлены попутно)

### 6.1 RTNL deadlock в `hdd_inject_get_tx_vdev_id()`

`__hdd_mon_open()` - это `ndo_open`, вызывается из `__dev_open()`
(`net/core/dev.c`), который делает `ASSERT_RTNL()`, т.е. **RTNL уже удерживается**.
Внутри вызывался `hdd_inject_get_tx_vdev_id()`, а тот -
`hdd_open_adapter(..., rtnl_held=false)` -> `hdd_register_interface(..., false)`
-> `register_netdev()` -> `rtnl_lock()` - **повторный захват RTNL, deadlock**.

Исправление: параметр `bool rtnl_held` проброшен в
`hdd_inject_get_tx_vdev_id()` и далее в `hdd_open_adapter()`. Вызовы из
`__hdd_mon_open()` и `hdd_enable_monitor_rx()` передают `true` (RTNL держится).

### 6.2 `hdd_stop_adapter()` для monitor без vdev

Ветка `QDF_MONITOR_MODE` безусловно делала
`sme_delete_mon_session(mac_handle, adapter->vdev_id)` и `hdd_vdev_destroy()`.
Если адаптер переключён в monitor при опущенном netdev, vdev ещё нет и
`adapter->vdev_id == WLAN_UMAC_VDEV_ID_MAX` (255) - в firmware уходил delete
несуществующего vdev. Добавлен guard по `SME_SESSION_OPENED`.

---

## 7. Риски и что не проверено

| Риск | Оценка |
|---|---|
| Принимает ли WCN3990 смену типа vdev in-place (delete+create без пересоздания pdev) | **не проверено**, только железо |
| Достаточно ли `hdd_mon_turn_off_ps_and_wow()` без `hdd_set_current_throughput_level()`/`pld_request_bus_bandwidth()` (они есть в `hdd_mon_open`, но не в live-пути) | не проверено; при нехватке BW возможны потери RX |
| Конкуренция MON+STA: `wlan_hdd_check_mon_concurrency()` блокирует только при `cds_is_pktcapture_enabled()` (в этой сборке PKT_CAPTURE выключен) | логика не менялась |
| `hdd_switch_to_monitor()` при `iff_up=false` оставляет `device_mode=MONITOR` без vdev | покрыто guard-ом в `hdd_stop_adapter` и ветвлением в `hdd_mon_open` |
| Смена `con_mode` во время live-monitor (одновременно) | DSC-транзакции driver/psoc взаимоисключащи (см. предыдущий отчёт, п.1.3) |
| Blind build: устройства нет | все выводы - статический анализ |

Сознательно **не** менялись: `.config`/defconfig, mac80211, KSU/SUSFS,
`policy_mgr`, `sme`/`wma`.

---

## 8. Сборка

```
make -j12 O=out ARCH=arm64 CC="ccache clang" CROSS_COMPILE=aarch64-linux-gnu- \
  CROSS_COMPILE_ARM32=arm-linux-gnueabi- CLANG_TRIPLE=aarch64-linux-gnu- \
  READELF=llvm-readelf OBJSIZE=llvm-size OBJDUMP=llvm-objdump \
  OBJCOPY=llvm-objcopy STRIP=llvm-strip NM=llvm-nm AR=llvm-ar \
  HOSTAR=llvm-ar HOSTAS=llvm-as HOSTNM=llvm-nm LD=aarch64-linux-gnu-ld \
  drivers/staging/qcacld-3.0/
```

```
  CC [M]  drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_cfg80211.o
  CC [M]  drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_main.o
  ...
  LD [M]  drivers/staging/qcacld-3.0/wlan.o
EXIT=0
```

Догонка модуля (`M=drivers/staging/qcacld-3.0 modules`) для modpost/линковки:

```
  MODPOST 1 modules
  CC      drivers/staging/qcacld-3.0/wlan.mod.o
  LD [M]  drivers/staging/qcacld-3.0/wlan.ko
EXIT=0
```

| Метрика | Значение |
|---|---|
| errors (qcacld + modules) | **0** |
| warnings в hdd/ и в qcacld целиком | **0** |
| warnings всего (modules.log) | 3, все в rtl8188eus и предсуществующие: rtw_cfgvendor.c:177 (x2), usb_halinit.c:287 |
| wlan.ko | собран: out/drivers/staging/qcacld-3.0/wlan.ko, 5 831 560 байт |

Предупреждений по новому коду нет: `hdd_info()` в `cfg80211.c` уже
использовался, новых non-static функций не появилось (добавлен только `bool`
в существующую структуру), `-Wmissing-prototypes` не задет.

---

## 9. Изменения NIT-1 (wakelock в live-пути)

Причина: `monitor_mode_wakelock` захватывался только в
`hdd_driver_mode_change()` (`wlan_hdd_main.c:16682`) и освобождался в
`hdd_stop_present_mode()` (`:16514`). Live-путь через `change_iface` его не
трогал, поэтому при погашенном экране подсистема уходила в suspend и monitor
RX терял кадры.

### 9.1 `core/hdd/inc/wlan_hdd_main.h`

Добавлено поле в `struct hdd_context`:

| Строка | Содержимое |
|---|---|
| 2077-2081 | `bool monitor_mode_wl_held;` с комментарием |

Причина: два из трёх мест release находятся вне `hdd_switch_to_monitor()`,
локальная переменная туда не дотягивается. Флаг живёт столько же, сколько
сам лок: `qdf_wake_lock_create()` в `hdd_context_init` (`:11671`),
`qdf_wake_lock_destroy()` в `hdd_context_deinit` (`:9041`). `hdd_ctx`
выделяется `kzalloc()` в `wiphy_new()`, поэтому флаг стартует в `false`.

### 9.2 `core/hdd/src/wlan_hdd_cfg80211.c`

| Строки | Изменение |
|---|---|
| 17116 | локальный `bool wl_held = false;` |
| 17152-17156 | acquire после успешного `hdd_enable_monitor_rx()`, `monitor_mode_wl_held = true`, `wl_held = true` |
| 17167-17172 | release в rollback (`restore_station`) под `if (wl_held \|\| hdd_ctx->monitor_mode_wl_held)` |
| 17015-17020 | release в `hdd_change_adapter_mode()`, ветка `old_mode == QDF_MONITOR_MODE`, перед `hdd_mon_restore_ether_setup()` |
| 17311-17317 | release в AP-ветке `__wlan_hdd_cfg80211_change_iface()` внутри `if (adapter->device_mode == QDF_MONITOR_MODE)` |

Двойное условие в rollback нужно потому, что `wl_held` покрывает неудачный
первый захват, а `monitor_mode_wl_held` — повторный `change_iface → monitor`,
когда лок был взят предыдущим успешным вызовом.

### 9.3 Почему release всегда под условием

`qdf_wake_lock_release()` на невзятом локе — самостоятельный дефект:
`__pm_relax()` на неактивном `wakeup_source` даёт warning. Если
`hdd_start_adapter()` или `hdd_enable_monitor_rx()` падают, захват ещё не
выполнен, и безусловный release в rollback был бы ошибкой. Поэтому оба флага
проверяются перед вызовом, и `monitor_mode_wl_held` сбрасывается в `false`
сразу после release.

### 9.4 Отсутствие двойного release с boot-путём

Проверено `grep` по всем 10 обращениям к `monitor_mode_wakelock` в дереве:

- Boot acquire (`wlan_hdd_main.c:16682`) идёт после
  `hdd_set_conparam(next_mode)` (`:16650`); boot release (`:16514`) выбирает
  ветку по `curr_mode` из `hdd_get_conparam()` (`:16634`). Это путь
  `con_mode`, он меняет глобальный conparam.
- Live-путь conparam не меняет: `hdd_set_conparam()` вызывается только из
  `16650, 16818, 16949, 17010, 17029`, ни одного вызова из `change_iface`.
- `hdd_change_adapter_mode()` имеет ровно двух вызывающих (`17289`, `17356`),
  оба внутри `__wlan_hdd_cfg80211_change_iface()`. Из boot-пути новый release
  недостижим.
- `hdd_context_deinit()` (`:9166`) отпускает лок только при
  `conparam == MONITOR`. После live-переключения conparam остаётся MISSION,
  поэтому пересечения нет. Следом `:9041` вызывает
  `qdf_wake_lock_destroy()` → `wakeup_source_drop()` → `__pm_relax()`, что
  безопасно и на активном локе.

**Вывод:** двойного release нет, баланс acquire/release сохраняется на всех
путях.

### 9.5 Сборка после NIT-1

| Метрика | Значение |
|---|---|
| errors (qcacld + modules) | **0** |
| warnings в `hdd/` | **0** |
| warnings всего | 3, все в `rtl8188eus` (предсуществующие) |
| `wlan.ko` | 5 831 560 байт, md5 `eb256dc59bc922554862aaca751a5c13` |
| Gate Symbols | `hdd_switch_to_monitor`, `hdd_enable_monitor_rx`, `hdd_mon_restore_ether_setup`, `hdd_set_mon_ops`, `hdd_nl_to_qdf_iface_type` — PRESENT |

---

## 10. Ограничения и что не проверено

| Пункт | Статус |
|---|---|
| iff_up = false: monitor поднимается позже через __hdd_mon_open(), лок не берётся, флаг остаётся false | баланс acquire/release сохраняется, но RX в этом сценарии при погашенном экране по-прежнему не защищён; вне scope NIT-1, кандидат на v13 |
| Повторный acquire при повторном change_iface - monitor | __pm_stay_awake() идемпотентен, счётчика нет |
| Реальное поведение WCN3990 (уходит ли подсистема в suspend) | **не проверено**, blind build |
| SSR во время удержания лока | статически: лок и флаг живут в hdd_context, teardown снимает лок через wakeup_source_drop |
Сознательно не менялись: hdd_driver_mode_change, hdd_stop_present_mode,
.config/defconfig, mac80211, KSU/SUSFS.
