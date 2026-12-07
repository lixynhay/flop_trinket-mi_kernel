# Аудит безопасности: инъекция кадров WCN3990 (`wma_frame_inject.c`)

**Дата:** 2026-12-07
**Область:** `drivers/staging/qcacld-3.0/core/wma/src/wma_frame_inject.c` (435 строк),
`drivers/staging/qcacld-3.0/inc/wma_frame_inject.h` (106 строк),
`drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_main.c` — `hdd_mon_hard_start_xmit()`
**Коммит:** `d5f3bc72e` (ветка `floppy-unity`)
**Исполнитель:** SecAuditor

---

## 1. Threat model

**Кто атакующий.** Для этого кода — только локальный root. Инъекция требует:
`con_mode=4` (пишется root'ом), открытого monitor-netdev и `CAP_NET_RAW` для
`AF_PACKET`/`SOCK_RAW`. Без root вектор недоступен.

**Что контролирует атакующий.** Полностью — содержимое и длину кадра:
`skb->data`, `skb->len`, радиотап-заголовок (`it_len`), адреса `i_addr1/2/3`.
Это единственная граница доверия в цепочке.

**Почему «нужен root» ≠ «не уязвимость».** В этом проекте root — штатное
состояние (NetHunter). Дефект memory safety здесь означает переход от
ограниченного root (контейнер, `su`-шелл с политикой) к полному контролю над
ядром, либо панику/отказ, переживающий смену драйвера.

**Ключевая особенность дерева.** `CONFIG_QCA_CLD_WLAN=m` — драйвер **модуль**,
и штатный рабочий сценарий проекта — `rmmod`/`insmod wlan.ko` при переключении
monitor/station. Поэтому жизненный цикл при выгрузке — не гипотеза, а рабочий
путь.

**Поток данных:**

```
userspace (AF_PACKET, SOCK_RAW)
  → ndo_start_xmit = hdd_mon_hard_start_xmit()      [wlan_hdd_main.c:4955]
      проверка skb->len < 8                         [:4964]
      rtap_len = it_len                             [:4968]
      проверка rtap_len >= skb->len                 [:4969]
  → wma_inject_frame_via_vdev(vdev, data+rtap_len, len-rtap_len)
      lazy_init()                                   [:101]
      qdf_nbuf_alloc(frame_len)                     [:345]
      очередь (глубина 64)                          [:368]
      qdf_sched_work()                              [:384]
  → workqueue: wma_inject_worker()
      wma_inject_send_one()
          wma_inject_find_peer()  (len >= 24)       [:121]
          wlan_mgmt_txrx_mgmt_frame_tx()            [qca-wifi-host-cmn]
  → прошивка
```

---

## 2. Находки

### SEC-01: workqueue не уничтожается при выгрузке модуля → UAF / паника — **HIGH**

- **Где:** `wma_frame_inject.c:88` (`static qdf_work_t g_inject_work`),
  создаётся в `wma_inject_lazy_init()` на `:108`
  (`qdf_create_work(0, &g_inject_work, wma_inject_worker, NULL)`),
  ставится в очередь на `:384` (`qdf_sched_work(0, &g_inject_work)`).
- **Сценарий:** root шлёт кадры в monitor-режиме → в очереди остаются элементы,
  work поставлен в `system_wq`. Затем выполняется `rmmod wlan` (штатный путь
  смены драйвера в этом проекте). Модуль выгружается, память его `.text`
  освобождается. `system_wq` доходит до `wma_inject_worker` → вызов по
  освобождённому адресу → kernel panic.
- **Почему сработает:** ни `wma_inject_flush()`, ни `qdf_destroy_work()`, ни
  `qdf_flush_work()` нигде не вызываются. Проверено:

  ```
  grep -rn 'wma_inject_flush|wma_inject_get_stats|wma_inject_reset_stats' \
       drivers/ | grep -v wma_frame_inject
  → пусто
  ```

  `wma_close()` (`core/wma/src/wma_main.c`) — точка teardown WMA — про
  `g_inject_work` не знает и его не трогает. При этом драйвер **умеет** это
  делать для своего work: `wma_main.c:4282` содержит
  `cds_flush_work(&wma_handle->ack_work_ctx->ack_cmp_work);`. То есть прецедент
  и API (`qdf_destroy_work`, `qdf_cancel_work`, `qdf_flush_work` — все
  PRESENT в `qdf_defer.h`) есть, а для инъекции не применены.
- **Подтверждение:** `CONFIG_QCA_CLD_WLAN=m` в `artifacts/v10-ksu/resolved.config:4590`;
  `module_exit(hdd_module_exit)` в `wlan_hdd_main.c:18284`; отсутствие
  teardown-вызовов — grep выше.
- **Патч (не применён):** добавить в `wma_frame_inject.c` функцию
  `wma_inject_deinit()`, которая под `g_inject_inited` делает
  `qdf_cancel_work(0, &g_inject_work)` + `qdf_flush_work(0, &g_inject_work)`,
  затем `wma_inject_flush()`, `qdf_spinlock_destroy(&g_inject_lock)` и сбрасывает
  `g_inject_inited = false`; вызвать её из `wma_close()` рядом с
  `cds_flush_work(ack_cmp_work)`. `wma_inject_flush()` уже реализован.

---

### SEC-02: блокировка неинициализированного спинлока в stats-API — **MEDIUM**

- **Где:** `wma_frame_inject.c:389-397` (`wma_inject_get_stats`) и
  `399-404` (`wma_inject_reset_stats`).
- **Сценарий:** любой вызов `wma_inject_get_stats()` **до** первой инъекции
  (то есть до того, как `wma_inject_lazy_init()` выполнится) берёт
  `qdf_spin_lock_bh(&g_inject_lock)` на статическом нулевом `qdf_spinlock_t`.
- **Почему дефект:** `g_inject_lock` (`:87`) — статическая переменная, то есть
  zero-initialized, но **не** прошедшая `qdf_spinlock_create()` (`:106`).
  `qdf_spin_lock_bh` на неинициализированном локе — undefined behaviour:
  на arm64 «работает» из-за нулевого unlocked-состояния, но ломает lockdep и
  любой отладочный конфиг, а при смене реализации QDF станет порчей памяти.
- **Сравнение:** `wma_inject_flush()` (`:406`) проверяет `g_inject_inited`
  на `:411` — то есть автор знал про проблему, но применил проверку только в
  одной из трёх функций.
- **Подтверждение:** строки `:394` и `:401` — `qdf_spin_lock_bh(&g_inject_lock)`
  без предшествующей проверки `g_inject_inited`.
- **Патч:** в обе функции добавить
  `if (!g_inject_inited) { qdf_mem_zero(out, sizeof(*out)); return; }`
  (для `get_stats`) и ранний `return` для `reset_stats`.

---

### SEC-03: гонка инициализации очереди из atomic-контекста — **MEDIUM**

- **Где:** `wma_frame_inject.c:101-110` (`wma_inject_lazy_init`),
  вызывается с `:320` из `wma_inject_frame_via_vdev`.
- **Сценарий:** `wma_inject_frame_via_vdev` вызывается из
  `hdd_mon_hard_start_xmit` (`wlan_hdd_main.c:4955`), то есть из
  `ndo_start_xmit` — **atomic/softirq-контекст**. Проверка
  `if (qdf_likely(g_inject_inited)) return;` (`:103`) и последующая запись
  `g_inject_inited = true` (`:109`) не синхронизированы.
- **Почему дефект:** при двух параллельных вызовах (второй monitor-netdev,
  либо `ndo_start_xmit` на разных CPU при `tx_queue_len = 1000`) обе копии
  пройдут проверку и выполнят `qdf_list_create()` + `qdf_create_work()`
  повторно. Повторный `qdf_list_create` на непустом списке обнулит его голову,
  потеряв элементы → утечка nbuf и «висящие» узлы.
- **Смягчающее:** `qdf_create_work` → `__qdf_init_work` → `INIT_WORK`, не
  спит, поэтому «atomic sleep» здесь нет. Проверено по
  `qdf/inc/qdf_defer.h:97-101`.
- **Патч:** инициализировать очередь не лениво, а один раз при загрузке модуля
  (из `wma_init()`/`wma_open()`, process context), либо защитить ленивую
  инициализацию отдельным `qdf_atomic_t`/`mutex` + `qdf_atomic_cmpxchg`.

---

### SEC-04: `rtap_len` без нижней границы — **LOW**

- **Где:** `wlan_hdd_main.c:4968-4970`.
  ```c
  rtap_len = qdf_le16_to_cpu(rtap->it_len);
  if (rtap_len >= skb->len)
          goto drop;
  ```
- **Сценарий:** `it_len` = 0..7 проходит проверку (отбрасывается только
  `>= skb->len`). Тогда `skb->data + rtap_len` указывает **внутрь**
  radiotap-заголовка, и байты radiotap уходят в прошивку как «802.11 заголовок».
- **Почему это не OOB:** обе границы проверены (`skb->len < sizeof(*rtap)` на
  `:4964`, `rtap_len >= skb->len` на `:4969`), поэтому чтение остаётся в
  пределах skb. Это семантическая ошибка, а не memory safety.
- **Почему всё же находка:** на выходе получается кадр с мусорным `frame control`;
  при удачном раскладе прошивка может передать его в эфир, что ломает
  предположение «мы шлём только то, что просил userspace».
- **Патч:** добавить
  `if (rtap_len < sizeof(struct hdd_minimal_radiotap_header)) goto drop;`

---

### SEC-05: нет валидации типа 802.11-кадра — **LOW**

- **Где:** `wma_frame_inject.c:113-150` (`wma_inject_find_peer`),
  `wma_inject_frame_via_vdev` (`:310`+).
- **Сценарий:** проверяется только длина (`len < sizeof(struct ieee80211_frame)`,
  `:121`). Тип/подтип кадра (`frame control`) не проверяется — можно инжектить
  любой 802.11 кадр, включая data-кадры и кадры с несуществующими подтипами.
- **Почему Low:** инъекция требует root и открытого monitor-интерфейса; это и
  так «шлём произвольные кадры». Но defense-in-depth: если фича задумана как
  «только mgmt», отправить data-кадр не должно быть возможно.
- **Патч:** проверять `wh->i_fc[0] & IEEE80211_FC0_TYPE_MASK ==
  IEEE80211_FC0_TYPE_MGT`, если назначение — только management.

---

## 3. Проверено, дефекта нет

- **OOB при разборе radiotap.** `skb->len < sizeof(*rtap)` (`:4964`) до чтения
  `it_len`; `rtap_len >= skb->len` (`:4969`) до вычисления `skb->data + rtap_len`.
  Оба чтения в границах буфера. **Дефекта нет.**
- **OOB при чтении адресов кадра.** `wma_inject_find_peer` проверяет
  `len < sizeof(struct ieee80211_frame)` (24 байта) до доступа к
  `i_addr1`/`i_addr2`/`i_addr3` (смещения 4/10/16). **Дефекта нет.**
- **Баланс refcount пира.** `wlan_objmgr_get_peer()` даёт ссылку №1.
  Внутри `wlan_mgmt_txrx_mgmt_frame_tx()` делается `try_get_ref` (ссылка №2).
  На успехе completion-handler отпускает №2, мы — №1. На **любой** ветке ошибки
  внутри (нет vdev/pdev/txrx_ctx, `desc_get` не дал дескриптор, `mgmt_tx_send`
  упал) функция сама вызывает `wlan_objmgr_peer_release_ref` и возвращает
  ошибку, после чего мы отпускаем №1. Двойного release нет. **Дефекта нет.**
- **Двойное освобождение nbuf.** Драйвер освобождает nbuf в completion только
  если **не** зарегистрирован ни один callback
  (`if (!tx_compl_cb && !ota_comp_cb) qdf_nbuf_free(nbuf);`). Мы регистрируем
  `wma_inject_ota_comp_cb`, который сам делает `qdf_nbuf_free`. На пути ошибки
  `wlan_mgmt_txrx_mgmt_frame_tx` обнуляет `desc->nbuf` и не освобождает —
  освобождаем мы (`handed_over == false`). **Дефекта нет.**
- **Утечка пула mgmt-TX (исходная проблема v11).** Дескриптор теперь берётся из
  `mgmt_desc_pool` внутри `wlan_mgmt_txrx_mgmt_frame_tx`, а не подставляется
  `session_id`. Подтверждено: в `nm -u wma_frame_inject.o` **нет**
  `wmi_mgmt_unified_cmd_send`, **есть** `wlan_mgmt_txrx_mgmt_frame_tx`.
  **Дефекта нет.**
- **Неограниченный `frame_len`.** Изначально выглядел как DoS, но `dev->mtu`
  для monitor-netdev = `ETH_DATA_LEN` (1500), `hard_header_len = ETH_HLEN` (14)
  (`wlan_hdd_main.c:2608-2609`), поэтому `packet_snd` режет всё выше 1514 байт
  с `EMSGSIZE`. Верхняя граница памяти: 64 элемента × ≤1514 Б ≈ 97 КБ.
  **Не уязвимость.** Рекомендация — явный cap на будущее, если MTU поднимут.

---

## 4. Функциональные ограничения (не уязвимости)

1. **MTU 1500 не даёт инжектить крупные кадры.** `dev->mtu = ETH_DATA_LEN`
   (`wlan_hdd_main.c:2609`) означает, что кадр длиннее ~1486 байт после
   radiotap отклоняется ядром (`EMSGSIZE`) ещё до `ndo_start_xmit`. Для
   management-кадров с большим набором IE (probe request с длинным SSID/IE,
   beacon) это реальное ограничение. Лечится поднятием MTU у monitor-netdev
   (например, до 2346), но это меняет поведение и требует проверки на железе.
2. **`wma_inject_flush()` и stats-API — мёртвый код.** Ни одна функция не
   вызывается из драйвера (grep пуст). Счётчики (`dropped_full`, `fw_compl_err`,
   `high_watermark`) недоступны для диагностики, `flush` не вызывается при
   teardown — что и приводит к SEC-01.

---

## 5. Источники и что не удалось проверить

- **Context7 — CVE не дал.** Запрос `resolve-library-id` по «qcacld-3.0»
  вернул нерелевантные результаты (`HunyuanImage-3.0`, `WEMIX 3.0`, `EPUB 3.0`,
  `Ning 3.0`, `WellCMS`). Библиотеки `qcacld-3.0` в Context7 нет. Вывод:
  **Context7 непригоден для поиска CVE по драйверам ядра** — он про
  документацию библиотек. Номера CVE поэтому **не приводятся**: подтвердить их
  имеющимися инструментами нельзя, а выдумывать недопустимо.
- **`websearch` недоступен** (HTTP 402). **`webfetch`** работает частично
  (часть сайтов отдаёт капчу), NVD/MITRE напрямую получить не удалось.
- **Graphify не установлен**: бинарника нет в PATH, `graphify-out/graph.json`
  отсутствует. Анализ путей вызова выполнен вручную (`grep`/`nm`/чтение кода),
  граф не использовался.
- **Класс уязвимости, похожий на известные проблемы qcacld** (без привязки к
  номеру CVE): в qcacld исторически встречались дефекты вокруг
  (а) обработки дескрипторов mgmt-TX и их освобождения при ошибках,
  (б) разбора кадров в monitor/pkt-capture режимах без проверки длины,
  (в) жизненного цикла vdev/peer при SSR. SEC-01 и SEC-02 относятся к классу (а)
  и к teardown-логике; SEC-04/SEC-05 — к классу (б). Это **не** утверждение о
  наличии конкретного CVE.
- **Не проверено на железе.** Всё выше — статический анализ; сборка blind.
  Реальный сценарий SEC-01 (rmmod с непустой очередью) требует проверки на
  устройстве, и делать её надо осторожно: паника при выгрузке модуля —
  ожидаемый результат, если дефект реален.

---

## Приоритет исправлений

| ID | Severity | Что делать |
|---|---|---|
| SEC-01 | **High** | `wma_inject_deinit()` + вызов из `wma_close()`; иначе `rmmod` при активной инъекции = panic |
| SEC-02 | Medium | проверка `g_inject_inited` в `get_stats`/`reset_stats` |
| SEC-03 | Medium | перенести инициализацию в `wma_open()` (process context) |
| SEC-04 | Low | нижняя граница `rtap_len` |
| SEC-05 | Low | валидация типа кадра (если цель — только mgmt) |

---

## Статус исправления (обновлено 2026-12-07)

| ID | Severity | Статус | Что сделано |
|---|---|---|---|
| SEC-01 | High | **ИСПРАВЛЕНО** | `wma_inject_deinit()` (cancel → flush → drain → destroy). Первый вариант фикса был неполным — см. SEC-06 |
| SEC-02 | Medium | **ИСПРАВЛЕНО** | `wma_inject_get_stats()` и `wma_inject_reset_stats()` возвращаются раньше, если `!g_inject_inited` |
| SEC-03 | Medium | **ИСПРАВЛЕНО** | `g_inject_inited` (`bool`) заменён на `qdf_atomic_t g_inject_state` (UNINIT/READY). Инициализация перенесена в `wma_start()` (process context); в atomic-пути остался только fallback, который при проигрыше гонки **отбрасывает кадр** вместо повторного `qdf_list_create`. Комментарий про qdisc-лок заменён на честный |
| SEC-04 | Low | Открыто | Нижняя граница `rtap_len` — отдельная задача. `mgmt_tx_dl_frm_len = 1532` (`wmi_unified_param.h:42`), усечения при MTU 1500 нет |
| SEC-05 | Low | Открыто | Валидация типа 802.11-кадра — отдельная задача |
| **SEC-06** | **Medium** | **ИСПРАВЛЕНО** | Фикс SEC-01 не покрывал (а) ранние `return` в `wma_close()` при NULL `wmi_handle` и (б) путь `wma_needshutdown()`, где `wma_close()` не вызывается вовсе. `deinit` перенесён в начало `wma_close()` и продублирован в `cds_close()` безусловно |
| SEC-07 | Medium | **ИСПРАВЛЕНО** | В `wma_inject_send_one()` взяты `wlan_objmgr_psoc_try_get_ref()` и `wlan_objmgr_pdev_try_get_ref()` (именно `try_`, чтобы не ассертить во время shutdown), освобождаются на всех путях через метку `free_nbuf`. В `wma_stop()` добавлен `wma_inject_deinit()` — worker отменяется и сливается до разрушения объектов |
| SEC-08 | Low | **ИСПРАВЛЕНО** | Убрано `qdf_nbuf_free()` на пути отказа `qdf_nbuf_put_tail()`; вместо этого `entry->nbuf = NULL`. Подтверждено чтением `__qdf_nbuf_put_tail()` (`qdf/linux/src/i_qdf_nbuf.h:969`): при отказе `pskb_expand_head()` вызывается `dev_kfree_skb_any(skb)` |
| SEC-09 | Low | Открыто | Рассинхрон `desc->vdev_id` (пир по addr1/2/3) и WMI `vdev_id` (скрытый STA). Функциональный |
| SEC-10 | Low | Открыто | Утечка адаптера/MAC при отказе `hdd_start_adapter`; кэш `g_hdd_inject_tx_vdev_id` не сбрасывается при SSR |

**Проверка фикса:**

```
nm wma_frame_inject.o  → T wma_inject_deinit
nm -u wma_main.o       → U wma_inject_deinit      (вызывается из wma_close)
nm -u cds_api.o        → U wma_inject_deinit      (вызывается из cds_close)
Gate 7                 → PASS inject: wma_inject_deinit defined
                       → PASS inject: wma_close() calls wma_inject_deinit
                       → PASS inject: cds_close() calls wma_inject_deinit
```

**Дополнительно (латентный риск, из peer review):** при MTU 1500 skb линеен
(`prepad + len < PAGE_SIZE`), поэтому `skb->data` покрывает весь `skb->len`.
Но при поднятии MTU выше ~4080 skb станет paged, а `hdd_mon_hard_start_xmit`
не вызывает `skb_linearize()` и не проверяет `skb_headlen()` → OOB-read.
**Не поднимать MTU без правки кода.**

Сборка qcacld после фикса: 0 ошибок, 0 предупреждений в затронутых файлах.

**Проверка SEC-03/07/08 (Gate 7):**

```
nm wma_frame_inject.o
  T wma_inject_start          ← SEC-03: init в process context
  T wma_inject_deinit
nm -u wma_frame_inject.o
  wlan_objmgr_psoc_try_get_ref     ← SEC-07
  wlan_objmgr_pdev_try_get_ref     ← SEC-07
  wlan_objmgr_psoc_release_ref     ← SEC-07
  wlan_objmgr_pdev_release_ref     ← SEC-07
nm -u wma_main.o
  U wma_inject_start          ← вызывается из wma_start()
  U wma_inject_deinit         ← вызывается из wma_stop() и wma_close()
grep g_inject_inited → 0 совпадений (состояние атомарное)
```

---

## Peer review

Независимое ревью этого отчёта — `security-reports/wcn3990-injection-audit-peer-review.md`.
Ключевой результат: SEC-02/03/04/05 подтверждены, раздел «дефекта нет»
(refcount, nbuf) подтверждён, но **фикс SEC-01 был неполным** — из этого выросла
находка SEC-06, исправленная до релиза.
