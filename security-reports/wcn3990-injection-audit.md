# Аудит безопасности: инъекция кадров WCN3990 (`wma_frame_inject.c`)

**Дата аудита:** 2026-12-07
**Обновлено:** 2026-12-08 (сверка с кодом v13, коммит `9c453bead`)
**Область:** `drivers/staging/qcacld-3.0/core/wma/src/wma_frame_inject.c` (577 строк),
`drivers/staging/qcacld-3.0/inc/wma_frame_inject.h` (121 строка),
`drivers/staging/qcacld-3.0/core/hdd/src/wlan_hdd_main.c` — `hdd_mon_hard_start_xmit()`
**Коммит аудита:** `d5f3bc72e` · **Текущий код:** `9c453bead` (ветка `floppy-unity`)
**Исполнитель:** SecAuditor

> **Актуальность.** Тело находок описывает код на момент аудита (`d5f3bc72e`).
> Строки, которые с тех пор изменились, помечены. Раздел
> «Статус исправления» и таблица ниже приведены к состоянию v13.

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

> **О номерах строк.** В SEC-01..SEC-05 они относятся к коммиту `d5f3bc72e`
> (код на момент аудита) и после правок v11–v13 сдвинулись. Актуальные номера
> даны в истории SEC-03, в находке DEEP-02 и в разделе «Статус исправления».
> Если номер не сходится, сверяйтесь по имени символа, а не по строке.

### SEC-01: workqueue не уничтожается при выгрузке модуля → UAF / паника — **HIGH**

- **Где (нумерация на момент аудита):** `wma_frame_inject.c:88`
  (`static qdf_work_t g_inject_work`), создаётся в `wma_inject_lazy_init()` на
  `:108` (`qdf_create_work(0, &g_inject_work, wma_inject_worker, NULL)`),
  ставится в очередь на `:384` (`qdf_sched_work(0, &g_inject_work)`). В v13:
  объявление `:99`, создание в `wma_inject_init()` `:151`, постановка `:482`.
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
- **Патч (применён в v11, `690362b3a`):** добавить в `wma_frame_inject.c` функцию
  `wma_inject_deinit()`, которая под `g_inject_inited` делает
  `qdf_cancel_work(0, &g_inject_work)` + `qdf_flush_work(0, &g_inject_work)`,
  затем `wma_inject_flush()`, `qdf_spinlock_destroy(&g_inject_lock)` и сбрасывает
  `g_inject_inited = false`; вызвать её из `wma_close()` рядом с
  `cds_flush_work(ack_cmp_work)`. `wma_inject_flush()` уже реализован.
- **Статус в v13:** закрыто. `wma_inject_deinit()` (`:528`) вызывается из
  `wma_close()`, `wma_stop()` (`wma_main.c:4295`) и безусловно из
  `cds_close()`; сам `deinit` начинается с `if (!wma_inject_ready()) return;`.

---

### SEC-02: блокировка неинициализированного спинлока в stats-API — **MEDIUM**

- **Где (нумерация на момент аудита):** `wma_frame_inject.c:389-397`
  (`wma_inject_get_stats`) и `399-404` (`wma_inject_reset_stats`).
  В v13: `:487-504` и `:506-521`.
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
- **Статус в v13:** закрыто. Обе функции проверяют `wma_inject_ready()`
  (`:496` и `:508`), а не `g_inject_inited` — переменной больше нет.

---

### SEC-03: гонка инициализации очереди из atomic-контекста — **MEDIUM**

- **Где (код на момент аудита):** `wma_frame_inject.c:101-110`
  (`wma_inject_lazy_init`), вызов с `:320` из `wma_inject_frame_via_vdev`.
  В текущем коде этой функции **больше нет**.
- **Сценарий:** `wma_inject_frame_via_vdev` вызывается из
  `hdd_mon_hard_start_xmit` (`wlan_hdd_main.c:5033`), то есть из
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

#### История фикса и регрессия DEEP-01

Фикс прошёл три итерации, и первые две были неверны — это стоит помнить при
чтении любых отчётов того периода.

1. **Итерация 1 (v11, `690362b3a`).** `bool g_inject_inited` заменён на
   `qdf_atomic_t g_inject_state` со значениями `UNINIT 0` / `READY 2`, а
   «кто первый» определялось через `qdf_atomic_inc_return() != 1`.
   Инициализация перенесена в `wma_start()` (process context), в
   atomic-пути остался lazy-fallback, который при проигрыше гонки отбрасывал
   кадр.
2. **Дефект итерации 1 (DEEP-01, аудит v12).** `qdf_atomic_inc_return()`
   возвращает **новое** значение. Второй параллельный вызывающий получал `2`,
   что совпадало с `WMA_INJECT_STATE_READY`, поэтому `wma_inject_ready()`
   возвращала `true` и поток работал с ещё не созданными списком, спинлоком и
   work-элементом. Побочно: повторный `wma_start()` без `deinit` давал `3`, и
   инъекция навсегда замолкала. То есть находка SEC-03 считалась закрытой,
   оставаясь открытой в другой форме.
3. **Итерация 2 (v13, `9c453bead`).** Состояние трёхступенчатое
   (`UNINIT 0` → `INIT 1` → `READY 2`), захват через
   `atomic_cmpxchg(UNINIT, INIT)`; `READY` публикуется только после создания
   объектов. `wma_inject_lazy_init()` удалена полностью — enqueue-путь
   инициализацией не занимается и спинлок не берёт, пока состояние не `READY`.
   Попутно убран захват `g_inject_lock` на пути отказа инициализации: лок в
   этот момент мог быть не создан (тот же класс, что SEC-02).
4. **Итерация 3 (v13).** `atomic_set`/`atomic_read` на arm64 — это relaxed
   `WRITE_ONCE`/`READ_ONCE`, поэтому гарантия «никто не увидит `READY` раньше
   очереди» не выполнялась: другой CPU мог прочитать флаг, не увидев результат
   `qdf_list_create()`, и разыграть `NULL anchor.prev` в `list_add_tail()`.
   Добавлены парные `qdf_wmb()` (перед публикацией `READY`, `:154`) и
   `qdf_rmb()` (после её наблюдения, `:115`).

Актуальный код: `wma_frame_inject.c:94-96` (константы), `:103-117`
(`wma_inject_ready`), `:119-158` (`wma_inject_init`), `:388-395` (enqueue).

---

### SEC-04: `rtap_len` без нижней границы — **LOW**

- **Где:** `wlan_hdd_main.c:5046-5048` в v13 (`:4968-4970` на момент аудита).
  ```c
  rtap_len = qdf_le16_to_cpu(rtap->it_len);
  if (rtap_len >= skb->len)
          goto drop;
  ```
- **Сценарий:** `it_len` = 0..7 проходит проверку (отбрасывается только
  `>= skb->len`). Тогда `skb->data + rtap_len` указывает **внутрь**
  radiotap-заголовка, и байты radiotap уходят в прошивку как «802.11 заголовок».
- **Почему это не OOB:** обе границы проверены (`skb->len < sizeof(*rtap)` на
  `:5042` в v13, `rtap_len >= skb->len` на `:5047`), поэтому чтение остаётся в
  пределах skb. Это семантическая ошибка, а не memory safety.
- **Статус в v13:** открыто, код не менялся.
- **Почему всё же находка:** на выходе получается кадр с мусорным `frame control`;
  при удачном раскладе прошивка может передать его в эфир, что ломает
  предположение «мы шлём только то, что просил userspace».
- **Патч:** добавить
  `if (rtap_len < sizeof(struct hdd_minimal_radiotap_header)) goto drop;`

---

### SEC-05: нет валидации типа 802.11-кадра — **LOW**

- **Где:** `wma_frame_inject.c:174-200` в v13 (`:113-150` на момент аудита,
  `wma_inject_find_peer`), `wma_inject_frame_via_vdev` (`:393`+).
- **Сценарий:** проверяется только длина (`len < sizeof(struct ieee80211_frame)`,
  `:186` в v13). Тип/подтип кадра (`frame control`) не проверяется — можно инжектить
  любой 802.11 кадр, включая data-кадры и кадры с несуществующими подтипами.
- **Почему Low:** инъекция требует root и открытого monitor-интерфейса; это и
  так «шлём произвольные кадры». Но defense-in-depth: если фича задумана как
  «только mgmt», отправить data-кадр не должно быть возможно.
- **Патч:** проверять `wh->i_fc[0] & IEEE80211_FC0_TYPE_MASK ==
  IEEE80211_FC0_TYPE_MGT`, если назначение — только management.
- **Статус в v13:** открыто, код не менялся.

---

### DEEP-02: гонка teardown/enqueue — **LOW** (найдено аудитом v12)

- **Где:** `wma_frame_inject.c:412` (проверка `ready()`) и `:482`
  (`qdf_sched_work`) против `wma_inject_deinit()` `:528-553`; отдельно
  `:215` (`wma_inject_ota_comp_cb`) берёт `g_inject_lock` без проверки
  готовности — единственное неохраняемое обращение к спинлоку.
- **Сценарий:** SSR или выгрузка модуля во время активной инъекции.
  `wma_inject_frame_via_vdev()` проверяет состояние и планирует work без
  синхронизации с `deinit`, а `deinit` идёт cancel → flush → destroy. Кадр
  может попасть в очередь после `qdf_spinlock_destroy`/`qdf_destroy_work`.
- **Почему Low:** окно узкое (netif-очереди обычно остановлены до teardown),
  `qdf_spinlock_destroy` — пустой макрос, `qdf_spinlock_create` —
  `spin_lock_init`, поэтому на боевом ядре нулевой BSS-спинлок рабочий.
  Проявляется под lockdep и требует воспроизведения на железе.
- **Статус:** открыто, перенесено на v14.

---

## 3. Проверено, дефекта нет

- **OOB при разборе radiotap.** `skb->len < sizeof(*rtap)` (`wlan_hdd_main.c:5042`
  в v13, `:4964` на момент аудита) до чтения `it_len`; `rtap_len >= skb->len`
  (`:5047` в v13, `:4969` тогда) до вычисления `skb->data + rtap_len`.
  Оба чтения в границах буфера. **OOB здесь нет.** Отсутствие нижней границы
  `rtap_len` — отдельная семантическая находка SEC-04, она остаётся открытой.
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
  (`wlan_hdd_main.c:2619-2620` в v13), поэтому `packet_snd` режет всё выше 1514 байт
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
2. **stats-API — по-прежнему мёртвый код.** `wma_inject_get_stats()` и
   `wma_inject_reset_stats()` объявлены в заголовке, но не вызываются ни из
   драйвера, ни из debugfs, поэтому счётчики (`dropped_full`, `fw_compl_err`,
   `high_watermark`) недоступны для диагностики. `wma_inject_flush()` это
   ограничение больше не затрагивает: с v11 он вызывается из
   `wma_inject_deinit()` (`wma_frame_inject.c:538`). Именно отсутствие вызова
   `flush` при teardown и приводило к SEC-01.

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
- **Graphify на момент аудита не использовался** (бинарника не было в PATH).
  На 2026-12-08 он установлен — `graphify` 0.9.127, граф
  `graphify-out/graph.json` (131 МБ, 98 985 узлов). Основной граф **не содержит**
  `drivers/staging/qcacld-3.0`, поэтому для аудита v12 построен отдельный граф:
  `graphify extract drivers/staging/qcacld-3.0 --code-only --no-cluster` →
  27 813 узлов. Трассировка `hdd_mon_hard_start_xmit() → wma_inject_frame_via_vdev()`
  подтверждена по графу; границы и владение объектами всё равно проверялись
  чтением кода.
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
| SEC-02 | Medium | проверка готовности очереди в `get_stats`/`reset_stats` — **сделано** (`wma_inject_ready()`) |
| SEC-03 | Medium | перенести инициализацию в `wma_start()` (process context), а не в `ndo_start_xmit` — **сделано в v13** |
| SEC-04 | Low | нижняя граница `rtap_len` |
| SEC-05 | Low | валидация типа кадра (если цель — только mgmt) |

---

## Статус исправления (сверено с v13, 2026-12-08)

| ID | Severity | Статус | Что сделано |
|---|---|---|---|
| SEC-01 | High | **ИСПРАВЛЕНО** | `wma_inject_deinit()` (cancel → flush → drain → destroy). Первый вариант фикса был неполным — см. SEC-06 |
| SEC-02 | Medium | **ИСПРАВЛЕНО** | `wma_inject_get_stats()` и `wma_inject_reset_stats()` возвращаются раньше, если очередь не готова. Проверка `!g_inject_inited` заменена на `!wma_inject_ready()` после перехода на трёхступенчатое состояние (v13) |
| SEC-03 | Medium | **ИСПРАВЛЕНО в v13, после регрессии** | Первый фикс (v11) заменил `bool g_inject_inited` на `qdf_atomic_t` с `UNINIT`/`READY`, но опирался на `qdf_atomic_inc_return() != 1`, а значение `2` совпадало с `READY` — это и есть **DEEP-01**, найденный аудитом v12. В v13 (`9c453bead`) состояние стало `UNINIT → INIT → READY` с захватом через `atomic_cmpxchg()`, lazy-путь удалён, добавлены `qdf_wmb()`/`qdf_rmb()` |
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

Полный отчёт гейтов v13 — `security-reports/v13-gates.md` (87 проверок для KSU,
74 для NoKSU, все пройдены). Находки аудита v12 — `security-reports/deep-audit-v12.md`,
ревью фиксов — `security-reports/FLOP-015-review.md`.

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
grep wma_inject_lazy_init → 0 совпадений (lazy-путь удалён в v13)
grep -c cmpxchg wma_frame_inject.c → 3   ← DEEP-01
objdump wma_inject_start → stlxr         ← cmpxchg скомпилирован
```

---

## Peer review

Независимое ревью этого отчёта — `security-reports/wcn3990-injection-audit-peer-review.md`.
Ключевой результат: SEC-02/03/04/05 подтверждены, раздел «дефекта нет»
(refcount, nbuf) подтверждён, но **фикс SEC-01 был неполным** — из этого выросла
находка SEC-06, исправленная до релиза.
