# WCN3990: анализ live-переключения в monitor mode

**Дата:** 2026-12-07
**Коммит:** `690362b3a`
**Область:** `core/hdd/src/wlan_hdd_main.c` (`__hdd_driver_mode_change`,
`hdd_driver_mode_change`, `hdd_wlan_stop_modules`, `hdd_stop_adapter`),
`core/hdd/src/wlan_hdd_cfg80211.c` (`change_iface`),
`components/dsc/*`, `os_if/sync/*`, `core/pld/*`

---

## 1. Текущая архитектура

### 1.1 Путь вызова

```
userspace: echo 4 > /sys/module/wlan/parameters/con_mode
  → con_mode_handler()                          wlan_hdd_main.c
      hdd_parse_driver_mode()
      hdd_set_con_mode_cb(mode)                 = hdd_driver_mode_change
  → hdd_driver_mode_change()                    wlan_hdd_main.c:16583
      osif_driver_sync_trans_start_wait()       ← DSC: начало транзакции
      osif_driver_sync_wait_for_ops()           ← ждёт завершения текущих psoc-операций
  → __hdd_driver_mode_change()                  wlan_hdd_main.c:16341
```

### 1.2 Что делает `__hdd_driver_mode_change` (16341–16430)

| Шаг | Вызов | Строка |
|---|---|---|
| 1 | `wlan_hdd_validate_context()` | 16349 |
| 2 | `is_con_mode_valid()` | 16353 |
| 3 | проверка «уже в этом режиме» | 16358 |
| 4 | `hdd_psoc_idle_timer_stop()` | 16364 |
| 5 | **`hdd_stop_present_mode()`** — abort scan, stop+deinit всех адаптеров | 16367 |
| 6 | **`pld_idle_shutdown()`** → `hdd_wlan_stop_modules(ftm=true)` | 16371 |
| 7 | **`hdd_cleanup_present_mode()`** — close всех адаптеров (netdev destroyed) | 16381 |
| 8 | `hdd_set_conparam(next_mode)` | 16383 |
| 9 | **`pld_idle_restart()`** | 16385 |
| 10 | `hdd_open_adapters_for_mode()` | 16392 |
| 11 | для MONITOR: `hdd_start_adapter()` + wakelock | 16398–16417 |

**Это полный teardown/rebuild стека.** Шаг 6 приводит к:

```
hdd_wlan_stop_modules(ftm=true)                  wlan_hdd_main.c:13857
  → cds_dp_close()          датапас (CDP) закрыт
  → cds_close()             WMA, MAC, SME, HTC, dispatcher
  → pld_power_off()         wlan_hdd_main.c:14016  ← питание WLAN-подсистемы снято
```

`pld_idle_restart()` поднимает подсистему заново: `pld_power_on`, probe,
`cds_open`, `cds_dp_open`.

### 1.3 Синхронизация (DSC)

Две независимые транзакционные модели:

| Объект | API | Пользователи |
|---|---|---|
| Driver | `osif_driver_sync_*` | только `hdd_driver_mode_change` (1 вызов) |
| Psoc | `osif_psoc_sync_*` | все cfg80211-операции (20 вызовов в `wlan_hdd_cfg80211.c`) |

Проверка в `__dsc_psoc_can_trans()` (`components/dsc/src/wlan_dsc_psoc.c:143`):

```c
if (__dsc_trans_active_or_queued(&psoc->driver->trans))
        return QDF_STATUS_E_INVAL;      /* не ставится в очередь, а отвергается */
```

`__dsc_psoc_can_op` — это макрос-алиас `__dsc_psoc_can_trans`
(`wlan_dsc_psoc.c:123`).

**Следствие:** любая cfg80211-операция, пришедшая во время перехода драйвера,
получает `-EINVAL` немедленно (не блокируется, не ставится в очередь).
Текущие операции дожидаются через `osif_driver_sync_wait_for_ops()`.

### 1.4 Что НЕ уничтожается

`wiphy` переживает смену режима: регистрируется один раз при инициализации
(`wiphy_register`, `wlan_hdd_cfg80211.c:9328`), снимается только при выгрузке
модуля (`hdd_wlan_exit`, `wlan_hdd_main.c:9064`).

Уничтожаются и создаются заново: netdev-интерфейсы (`hdd_close_all_adapters`
→ `hdd_deinit_adapter` → `unregister_netdevice`), vdev'ы в прошивке,
датапас, WMA/MAC/SME.

---

## 2. Анализ

### 2.1 Проверено: host-side гонок нет

| Гипотеза | Проверка | Результат |
|---|---|---|
| cfg80211-операция выполнится во время teardown | `__dsc_psoc_can_op` → `E_INVAL` при активном driver-trans | **опровергнута** |
| Старая операция не дождётся | `osif_driver_sync_wait_for_ops()` перед `__hdd_driver_mode_change` | **опровергнута** |
| Disconnect не дожидается завершения | `hdd_stop_adapter` → `wlan_hdd_disconnect` → `wlan_hdd_wait_for_disconnect` → `wait_for_completion_timeout(disconnect_comp_var)` (`wlan_hdd_cfg80211.c:20915`) | **опровергнута** |
| vdev delete не дожидается | `hdd_vdev_destroy` → `wait_for_completion_timeout(vdev_destroy_event)` (`wlan_hdd_main.c:5328`) | **опровергнута** |
| Частичный teardown при `-EAGAIN` | `hdd_wlan_stop_modules(ftm=true)`: guard `IS_IDLE_STOP && !ftm_mode` не срабатывает, т.к. `ftm_mode=true` | **опровергнута** |

### 2.2 Настоящая причина: архитектурная, не гоночная

Переключение режима **снимает питание с WLAN-подсистемы**
(`pld_power_off`, `wlan_hdd_main.c:14016`) и поднимает её заново. Для смены
*типа vdev* это несоразмерно: firmware проходит полный cold-boot
(калибровка, загрузка образа, QMI handshake) при каждом переключении.

Три следствия:

1. **Прошивка.** WCN3990 получает power-down без graceful shutdown
   (`wmi_pdev_suspend`/`wmi_host_sw_mode` не отправляются). Если в прошивке
   осталось состояние (scan cache, roam, PMKSA), это приводит к assert.
   Наблюдение ex18a/flesh91: ~50% успешных попыток, крах 4–10 с или клин.

2. **Framework.** Netdev-интерфейсы уничтожаются и создаются заново —
   `ifindex` меняется. Android `wpa_supplicant`/`WifiService` держат netlink-
   и AF_PACKET-сокеты на старый ifindex. В окне пересоздания фреймворк шлёт
   команды, которые получают `-EINVAL` от DSC, и повторяет их.

3. **`con_mode` меняется до restart** (`16383` до `16385`). Если
   `pld_idle_restart` вернёт ошибку, функция выйдет с новым `con_mode` и
   неработающим стеком — состояние несогласовано.

### 2.3 Альтернативный путь в этом драйвере отсутствует

`hdd_nl_to_qdf_iface_type()` **умеет** отображать
`NL80211_IFTYPE_MONITOR → QDF_MONITOR_MODE`
(`wlan_hdd_main.c`, switch-case). То есть `iw dev wlan0 set type monitor`
доходит до state machine.

Но `__wlan_hdd_cfg80211_change_iface` (`wlan_hdd_cfg80211.c:17072`)
отвергает переход:

```c
if (hdd_is_client_mode(adapter->device_mode)) {        /* STA → true */
        if (hdd_is_client_mode(new_mode)) { ... }      /* MONITOR → false */
        else if (hdd_is_ap_mode(new_mode)) { ... }     /* MONITOR → false */
        else {
                hdd_err("Changing to device mode '%s' is not supported", ...);
                errno = -EOPNOTSUPP;                    /* строка 17180-17182 */
                goto err;
        }
}
```

`hdd_is_client_mode()` (`wlan_hdd_cfg80211.c:17038`) возвращает `true` только
для `STA`, `P2P_CLIENT`, `P2P_DEVICE`, `IBSS`. `QDF_MONITOR_MODE` там нет.

**Вывод: `iw dev wlan0 set type monitor` на работающей системе возвращает
`-EOPNOTSUPP`.** Эмуляции monitor поверх STA в этой версии драйвера нет —
её нужно реализовать.

---

## 3. Варианты решения

### Вариант A: транзакционный откат (косметика)

Добавить rollback при ошибке `pld_idle_restart` и перенести
`hdd_set_conparam()` после успешного `hdd_open_adapters_for_mode()`.

- Что даёт: устраняет несогласованное состояние при редком отказе restart.
- Чего не даёт: **не устраняет power-cycle**, то есть причину краха прошивки.
- Цена: ~30 строк. Риск: низкий.

### Вариант B: vdev-level переключение через `change_iface` (рекомендуется)

Реализовать ветку client→monitor в `__wlan_hdd_cfg80211_change_iface`:

```
hdd_stop_adapter(adapter)            // disconnect + vdev delete (уже синхронно)
adapter->device_mode = QDF_MONITOR_MODE
hdd_set_station_ops(ndev)            // → wlan_mon_drv_ops (ndo_start_xmit есть)
ndev->type = ARPHRD_IEEE80211_RADIOTAP
hdd_mon_mode_ether_setup(ndev)       // mtu, flags
hdd_start_adapter(adapter)           // создаёт vdev типа MONITOR
```

Прошивка получает vdev delete + vdev create с `WMI_VDEV_TYPE_MONITOR` —
без `pld_power_off`, без перезагрузки образа, без QMI handshake.

- Что даёт: убирает power-cycle; стек (WMA/MAC/SME/датпас) остаётся живым.
- Ограничения:
  - нужна проверка `policy_mgr` на конкуренцию (STA+MON);
  - `hdd_enable_monitor_mode()` должен вызваться для RX-callback;
  - `hdd_set_station_ops()` читает `cds_get_conparam()`, а не
    `adapter->device_mode` — придётся либо ставить `conparam`, либо
    переписать `hdd_set_station_ops` на явный аргумент (чище);
  - требует проверки на железе: принимает ли прошивка смену типа vdev
    без пересоздания pdev.
- Цена: ~150–200 строк. Риск: средний (blind build, проверить нечем).

### Вариант C: отдельный monitor-vdev параллельно STA

Создать второй vdev типа MONITOR, не трогая STA. Требует поддержки
`WMI_VDEV_TYPE_MONITOR` в конкуренции и `cds_is_pktcapture_enabled()`.

- Что даёт: переключение без разрыва соединения.
- Ограничения: `wlan_hdd_check_mon_concurrency()` уже блокирует STA+MON при
  включённом pkt_capture (`wlan_hdd_main.c:18047`); firmware WCN3990
  поддерживает ограниченное число vdev.
- Цена: высокая. Риск: высокий.

---

## 4. Рекомендация

**Вариант B.** Причина краха — `pld_power_off` на каждое переключение, а не
гонки: синхронизация DSC корректна (проверено в 2.1). Никакие дополнительные
mutex не помогут, пока смена режима снимает питание с подсистемы.

Порядок работ:

1. Вынести `hdd_set_station_ops()` на явный аргумент режима (сейчас читает
   глобальный `cds_get_conparam()` — скрытая зависимость).
2. Добавить ветку `new_mode == QDF_MONITOR_MODE` в `change_iface`.
3. Добавить `hdd_enable_monitor_mode()` в путь старта monitor-vdev.
4. Проверить `policy_mgr` на допустимость MON без STA.
5. Проверить на железе (сейчас невозможно — blind build).

Дополнительно, независимо от B: **Вариант A** как страховка от
несогласованного состояния при отказе restart.

Пока B не реализован, штатный путь — только `con_mode` на загрузке
(`post-fs-data.sh`), как сейчас.

---

## 5. Что не проверено

- Принимает ли прошивка WCN3990 смену типа vdev in-place или требует
  delete+create. Проверить можно только на устройстве.
- Поддерживает ли firmware конкуренцию MON+STA при выключенном pkt_capture.
- Точное поведение `pld_power_off` на SNOC: полный power-down или suspend.
  Код `icnss_idle_shutdown` в дереве не найден (внешний модуль).
- Поведение при `is_wiphy_suspended == true` (Android в suspend) — путь
  `hdd_wlan_stop_modules` с `ftm_mode=true` этот guard обходит, но косвенные
  эффекты не проверялись.
- Blind build: физического устройства нет, все выводы — статический анализ.
