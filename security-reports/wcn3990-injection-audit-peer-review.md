# Peer review аудита инъекций WCN3990

**Дата:** 2026-12-07
**Ревьюер:** SecAuditor (независимая сессия)
**Объект ревью:** `security-reports/wcn3990-injection-audit.md`
**Код:** `wma_frame_inject.c` в рабочем дереве, 474 строки (базовый отчёт писался
по версии в 435 строк — до фиксов SEC-01/SEC-02)

> Замечание по процессу: ревью упёрлось в лимит шагов субагента, файл отчёта
> им не был создан. Содержание ниже — его выводы, плюс моя собственная проверка
> ключевого утверждения SEC-06 (см. раздел «Верификация»).

> **Актуальность (2026-12-08).** Ревью выполнено по коду v11 (474 строки) и
> **не переписывалось**: это запись о том, что проверялось тогда. Два
> утверждения с тех пор перестали быть верными и сохранены только как
> исторические:
>
> - упоминания `g_inject_inited` — переменной больше нет, состояние
>   трёхступенчатое (`UNINIT → INIT → READY`) и проверяется через
>   `wma_inject_ready()`;
> - вывод «SEC-03 подтверждён, исправлен» относится к фиксу v11, который сам
>   оказался дефектным: `qdf_atomic_inc_return() != 1` давал `2`, совпадающее с
>   `READY`. Это **DEEP-01**, найденный аудитом v12 и закрытый в v13.
>
> Актуальное состояние находок — `wcn3990-injection-audit.md`, раздел «Статус
> исправления»; фиксы v13 — `FLOP-015-review.md`.

---

## Вердикт по исходным находкам

| ID | Вердикт ревью | Комментарий |
|---|---|---|
| SEC-01 | **Подтверждён, фикс неполный** | см. SEC-06 ниже |
| SEC-02 | **Подтверждён, исправлен** | в рабочем дереве уже есть guard `g_inject_inited` |
| SEC-03 | **Подтверждён** | и оценка даже занижена — см. уточнение |
| SEC-04 | **Подтверждён как функциональный** | не memory safety |
| SEC-05 | **Подтверждён** | Low |

### Уточнение по SEC-03 (важное)

В коде стоит комментарий:

```c
/*
 * Called from the enqueue path. ndo_start_xmit() is serialised per netdev
 * queue by the qdisc lock, so this cannot race with itself for our monitor
 * interface.
 */
```

**Это утверждение неверно для multi-queue.** Monitor-netdev создаётся через
`alloc_netdev_mq(..., NUM_TX_QUEUES)`, где `NUM_TX_QUEUES` = 4–5
(`wlan_hdd_main.h:154`). При нескольких TX-очередях `ndo_start_xmit` вызывается
параллельно на разных очередях, каждая со своим qdisc-локом. Значит ленивая
инициализация действительно может выполниться дважды параллельно.
Комментарий нужно исправить вместе с кодом.

### Уточнение по SEC-04

Добавить в отчёт: `mgmt_tx_dl_frm_len = 1532`
(`wmi_unified_param.h:42`) — кадры до 1532 байт проходят, усечения при MTU 1500
не будет. Это подтверждает, что SEC-04 — семантика, а не порча данных.

---

## Новые находки

### SEC-06: фикс SEC-01 не покрывает SSR и ранние `return` — **MEDIUM**

Две дыры в первом фиксе:

1. **Ранние `return` в `wma_close()`.** `wma_inject_deinit()` был вставлен
   **после** проверок `!wma_handle` и `!wma_handle->wmi_handle`. При NULL
   `wmi_handle` функция выходит, не вызвав deinit.
2. **Путь `needShutdown`.** `cds_close()` (`core/cds/src/cds_api.c:1370`):

   ```c
   if (true == wma_needshutdown()) {
           cds_err("Failed to shutdown wma");
   } else {
           qdf_status = wma_close();
           ...
   }
   ```

   При `needShutdown == true` (выставляется при сбоях SSR,
   `wma_main.c:6877`) `wma_close()` **не вызывается вообще**, значит
   `wma_inject_deinit()` не выполняется. Флаг нигде не сбрасывается.
   Итог: после неудачного SSR `rmmod` снова даёт UAF workqueue.

**Верификация (проверено лично):** обе ветки прочитаны в дереве,
`cds_api.c:1370-1378` и `wma_main.c:4418-4444` — подтверждено.

**Фикс:** вызывать `wma_inject_deinit()` (а) в самом начале `wma_close()`, до
любых проверок; (б) в `cds_close()` безусловно, перед `if (wma_needshutdown())`.
`deinit` идемпотентен (ранний выход по `!g_inject_inited`), поэтому двойной
вызов безопасен.

---

### SEC-07: worker не держит ссылок на `psoc`/`pdev`, SSR не флашит очередь — **MEDIUM**

`wma_inject_send_one()` обращается к `wma_handle->pdev` и `wma_handle->psoc`
без взятия ссылки objmgr. На SSR `wma_stop()` не флашит inject-work, а
`wma_close()` уничтожает объекты. Возможен UAF-чтение `pdev`/`psoc` из worker
при SSR во время активной инъекции.

Не подтверждено до конца: точный порядок уничтожения `pdev` относительно
worker (`hdd_wlan_stop_modules` / `hdd_component_psoc_close`) не дочитан.

---

### SEC-08: латентный двойной free при отказе `qdf_nbuf_put_tail` — **LOW**

`wma_inject_frame_via_vdev`: при неудаче `qdf_nbuf_put_tail` (внутри
`pskb_expand_head`) код вызывает `qdf_nbuf_free(entry->nbuf)`. Но
`pskb_expand_head` при ошибке сам освобождает skb (`dev_kfree_skb_any`) и
возвращает NULL — тогда повторное освобождение. Сейчас недостижимо
(tailroom == `frame_len`, расширение не требуется), но контракт API опасен:
при изменении аллокации дефект станет живым.

---

### SEC-09: рассинхрон `desc->vdev_id` и WMI `vdev_id` — **LOW (функциональный)**

`wlan_mgmt_txrx_mgmt_frame_tx` записывает в дескриптор `desc->vdev_id` из
**пира**, найденного по addr1/2/3, а WMI-команда уходит с `vdev_id` скрытого
STA-vdev. При подстановке чужого MAC peer резолвится в другой vdev — влияет на
`vlan_mgmt_txrx_vdev_drain`, не memory safety.

---

### SEC-10: утечка адаптера/MAC при неудаче и устаревший кэш vdev — **LOW**

`hdd_inject_get_tx_vdev_id`: если `hdd_start_adapter()` падает, адаптер и
выделенный MAC не освобождаются. Плюс `g_hdd_inject_tx_vdev_id` не сбрасывается
при SSR/смене режима — инъекция может уйти на чужой vdev с тем же id.

---

## Проверено, дефекта нет (подтверждено ревью)

- **Баланс refcount пира.** По `wlan_mgmt_txrx_utils_api.c:359-451`:
  `try_get_ref` берётся и отпускается на всех ветках ошибки; на успехе ref#2
  отпускает completion (`tgt_mgmt_txrx_tx_completion_handler`), ref#1 —
  наш код. Двойного release нет.
- **Владение nbuf.** На ошибке `wlan_mgmt_txrx_mgmt_frame_tx` делает
  `desc->nbuf = NULL` и не освобождает; на успехе освобождает наш
  `wma_inject_ota_comp_cb`. Один free.
- **Линейность skb.** `packet_snd` строит линейный skb, пока
  `prepad + len < PAGE_SIZE`; при MTU 1500 кадр ≤1514 < 4096, значит
  `skb->data` покрывает весь `skb->len`.

  > **Латентный риск:** при поднятии MTU выше ~4080 skb станет paged, а
  > `hdd_mon_hard_start_xmit` не вызывает `skb_linearize()` и не проверяет
  > `skb_headlen()` → OOB-read. Это ещё одна причина не поднимать MTU
  > без правки кода (см. «функциональные ограничения» в основном отчёте).

---

## Что не удалось проверить

- Точный порядок уничтожения `pdev`/`psoc` относительно worker при SSR
  (`hdd_wlan_stop_modules`, `hdd_component_psoc_close`) — SEC-07 остаётся
  «вероятно, но не доказано».
- Поведение `wlan_objmgr_get_peer` для broadcast/MAC не из таблицы — влияет
  на SEC-09.
- `__qdf_nbuf_alloc` с `osdev == NULL` (возможен при `QDF_MODULE_ID_QDF_DEVICE
  == NULL` в SSR): есть ли NULL-deref в `qdf_nbuf_map_single`.
- Context7 не содержит qcacld-3.0; `websearch` недоступен (HTTP 402);
  graphify не установлен. Номера CVE не подтверждались.
- Всё — статический анализ, blind build.

---

## Итог

Исходный отчёт в основном верен: SEC-02/03/04/05 подтверждены, раздел
«дефекта нет» подтверждён по refcount и nbuf.

Но **фикс SEC-01 был неполным** — это реальная находка ревью, а не придирка.
SEC-06 требует доработки до релиза. SEC-07 (Medium) — открытый вопрос,
требующий чтения SSR-пути; SEC-08/09/10 — Low, зафиксированы.
