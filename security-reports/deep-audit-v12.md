# Deep security audit — v12

**Дата:** 2026-12-08
**Baseline:** `cc40d18ef` (тег `v12-nethunter-beta` = `6bb1103a3`, сверху docs-коммит)
**Метод:** статический анализ. Graphify (`/root/.local/bin/graphify` v0.9.127) —
для `net/mac80211` и `drivers/kernelsu`; для `qcacld-3.0` построен изолированный
граф (27 813 узлов); `drivers/usb/gadget` и `fs/susfs.c` графом не покрыты —
анализ по коду.
**Исполнители:** SecAuditor (аудит), KernelArchitect (трассировка), Main Agent
(верификация находок, CVE-разведка, документация)

---

## 1. Матрица угроз

### 1.1 Wi-Fi (qcacld-3.0 + mac80211)

| | |
|---|---|
| **Атакующий** | Локальный root (NetHunter — штатное состояние) |
| **Граница доверия** | `AF_PACKET`/`SOCK_RAW` на monitor-netdev → `ndo_start_xmit` → WMA → WMI → прошивка |
| **Контролирует** | байты кадра, длину, радиотап-заголовок, адреса `i_addr1/2/3`, частоту вызовов |
| **Получает при успехе** | порча памяти ядра / паника; при штатной работе — произвольная передача кадров в эфир |
| **Не доступно без root** | инъекция: нужен `con_mode=4` (sysfs, root) или `change_iface` (CAP_NET_ADMIN) |

### 1.2 USB Gadget

| | |
|---|---|
| **Атакующий A** | USB-host (внешний компьютер) — контролирует управляющие запросы, CBW/SCSI, HID-отчёты |
| **Атакующий B** | локальный пользователь — пишет в `/config/usb_gadget` (configfs, права 0700, только root) |
| **Граница доверия** | EP0 setup-пакеты и bulk-данные от host'а; sysfs-атрибуты от root'а |
| **Контролирует** | `wLength`, `wValue`, LUN, CDB, длину отчёта |
| **Получает при успехе** | OOB в контексте ядра (softirq/IRQ) → паника; при root-доступе к configfs — чтение произвольного файла как образа диска |

### 1.3 Docker / namespaces

| | |
|---|---|
| **Атакующий** | непривилегированный локальный процесс (приложение в песочнице) |
| **Граница доверия** | `unshare(CLONE_NEWUSER)` → последующие namespace-операции |
| **Контролирует** | uid/gid-маппинг, mount-операции внутри userns, сетевые namespace-объекты |
| **Получает при успехе** | повышение до root в хостовом namespace (классические LPE через userns) |
| **Смягчение в дереве** | `user.max_user_namespaces` (`kernel/ucount.c:71`); `CONFIG_USER_NS_UNPRIVILEGED` в 4.14 **отсутствует** |

### 1.4 KernelSU / SUSFS

| | |
|---|---|
| **Атакующий** | непривилегированный процесс, пытающийся получить su или обойти seccomp |
| **Граница доверия** | syscall-хуки `ksu_handle_*` в `kernel/`, `fs/` |
| **Контролирует** | аргументы `setresuid`, `reboot`, `execveat`, `faccessat`, `stat`, `read` |
| **Получает при успехе** | root-права или обход SELinux/seccomp-политики |
| **Модель** | manual hook: прямые вызовы в код ядра, без kprobes |

---

## 2. Находки

### DEEP-01: коллизия значения состояния в `wma_inject` — **MEDIUM**

- **Где:** `core/wma/src/wma_frame_inject.c:92-93` (константы), `:118`
  (`qdf_atomic_inc_return(...) != 1`), `:101-104` (`wma_inject_ready`),
  `:141-152` (`wma_inject_lazy_init`), `:402` (вызов из enqueue).

- **Вектор:** два параллельных вызова `wma_inject_frame_via_vdev()` на разных
  TX-очередях (monitor-netdev создаётся `alloc_netdev_mq` с `NUM_TX_QUEUES`
  4–5, поэтому `ndo_start_xmit` не сериализуется одним qdisc-локом). Второй
  поток проходит проверку `ready()` и работает с неинициализированными
  списком, спинлоком и work.

- **Почему сработает:**

  ```c
  #define WMA_INJECT_STATE_UNINIT 0
  #define WMA_INJECT_STATE_READY  2

  static bool wma_inject_init(void)
  {
          if (qdf_atomic_inc_return(&g_inject_state) != 1)
                  return wma_inject_ready();   /* сравнивает с 2 */
          ...
  }
  ```

  `qdf_atomic_inc_return` = `atomic_inc_return` (`qdf/inc/qdf_atomic.h:140`,
  `qdf/linux/src/i_qdf_atomic.h:133`) и возвращает **новое** значение.

  | Вызов | `inc_return` | Результат |
  |---|---|---|
  | первый | 1 | `!= 1` ложно → выполняет инициализацию |
  | второй (параллельно) | **2** | `!= 1` истинно → `ready()` → `state == 2` → **true**, хотя инициализация ещё идёт |

  Второй поток идёт в `qdf_list_insert_back()` / `qdf_spin_lock_bh()` /
  `qdf_sched_work()` по неготовым объектам.

  Дополнительно: повторный `wma_inject_start()` без `deinit` даёт
  `inc → 3`, после чего `ready()` возвращает false навсегда и инъекция молча
  перестаёт работать.

- **Подтверждение:** прочитан код, сверена семантика `atomic_inc_return` по
  заголовкам QDF.

- **Патч (не применён):** убрать lazy-fallback и инициализировать только в
  `wma_start()` (process context); состояние вести через
  `qdf_atomic_test_and_set_bit()` либо `cmpxchg` из `UNINIT` в `INPROGRESS`,
  а `READY` выставлять отдельно после создания объектов.

- **Почему не исправлено сейчас:** Medium, не Critical. По правилам ТЗ
  (п.4) фиксируется, но не фиксится до окончания аудита.

### DEEP-02: гонка teardown/enqueue в инъекции — **LOW**

- **Где:** `wma_frame_inject.c:402` (проверка `ready()`) и `:476`
  (`qdf_sched_work`) против `wma_inject_deinit()` `:522-540`.

- **Вектор:** SSR или выгрузка модуля во время активной инъекции. Netdev
  monitor-интерфейса остаётся, `deinit` выполняет
  cancel → flush → destroy без общей блокировки с путём enqueue.

- **Почему возможно:** `wma_inject_frame_via_vdev()` проверяет `ready()` и
  планирует work без синхронизации с `deinit`; окно узкое (netif-очереди
  обычно остановлены до teardown), поэтому severity Low и требуется
  подтверждение на железе.

- **Патч:** общий `qdf_spinlock` вокруг проверки состояния и постановки work,
  либо `qdf_atomic_set(UNINIT)` первым шагом `deinit` под тем же локом.

### DEEP-03: `usb_arsenal.sh` исполняет недоверенный state-файл — **MEDIUM**

- **Где:** `AnyKernel3/modules/usb_arsenal.sh:29`
  (`STATE=/data/local/tmp/usb_arsenal.state`), `:106-113` (`read_state` →
  `. "$STATE"`), вызов из `cmd_boot` (`:373-378`).

- **Вектор:** `/data/local/tmp` доступен shell-пользователю. Подложенный
  `usb_arsenal.state` исполняется как shell-код при запуске от root — в том
  числе автоматически на загрузке, если включён `persist`.

- **Почему сработает:**

  ```sh
  read_state() {
      ...
      . "$STATE" 2>/dev/null
  ```

  Нет ни проверки владельца, ни прав, ни разбора по ключам. Класс:
  command injection → повышение shell → root.

- **Патч:** разбирать файл без `source` (`grep`/`sed` по `prev_gadget` и
  `prev_udc`), либо хранить состояние в root-only каталоге и проверять
  `stat -c %U`.

### DEEP-04: `ksu_handle_setresuid` выполняет побочные эффекты до проверки прав — **MEDIUM**

- **Где:** `kernel/sys.c:610-614` (хук вызывается **в начале**
  `SYSCALL_DEFINE3(setresuid)`), `drivers/kernelsu/kernel/hook/setuid_hook.c:115-132`.

- **Вектор:** непривилегированный процесс вызывает
  `setresuid(-1, X, -1)` с `X`, равным `ksu_manager_appid`. Значение
  перебираемо (0..99999).

- **Почему сработает:**

  ```c
  if (unlikely(is_uid_manager(new_uid))) {
          disable_seccomp();      /* очищает TIF_SECCOMP */
          ksu_install_fd();       /* выдаёт [ksu_driver] fd */
          return 0;
  }
  ```

  Хук отрабатывает **до** того, как ядро проверит право на смену uid. Сам
  syscall затем вернёт `-EPERM`, но `TIF_SECCOMP` уже снят и fd уже выдан.
  Следствие: обход seccomp-фильтра zygote и доступ к ioctl
  `GET_INFO` / `CHECK_SAFEMODE` (класс `always_allow`).

  Это расходится с гейтом в `supercall.c:239`
  (`uid != 0 && !allowed_for_su` → отказ).

- **Подтверждение:** прочитаны `setuid_hook.c`, `supercall/supercall.c`,
  `supercall/dispatch.c`, `policy/perm.c`, `policy/app_profile.c`.

- **Патч:** отложить `disable_seccomp()` и `ksu_install_fd()` до
  подтверждённой смены creds (например, из `task_fix_setuid` после проверки),
  либо проверять в хуке, что смена действительно разрешена.

#### Accepted Risk: DEEP-04 (upstream KSU)

Статус: **принятый риск, не блокирует релиз v13.** Код не наш — это
`drivers/kernelsu/`, синхронизированный с upstream KernelSU-Next.

- **Механизм.** `ksu_handle_setresuid()` вызывается в самом начале
  `SYSCALL_DEFINE3(setresuid)` (`kernel/sys.c:610-614`), до того как ядро
  проверит право на смену uid. Внутри
  (`drivers/kernelsu/kernel/hook/setuid_hook.c:115-132`) при совпадении
  `euid` с `ksu_manager_appid` выполняются `disable_seccomp()` и
  `ksu_install_fd()` и происходит `return 0`. Сам syscall при этом вернёт
  `-EPERM`, но `TIF_SECCOMP` уже снят, а fd уже выдан.
- **Эффект.** Процесс, перебравший appid (0..99999), получает обход
  seccomp-фильтра и fd с ioctl класса `always_allow` (`GET_INFO`,
  `CHECK_SAFEMODE`). Полноценного root это не даёт: `GRANT_ROOT` требует
  `allowed_for_su`, SUSFS-команды гейтятся `current_uid() == 0`.
- **Почему не исправляем здесь.** Правка `setuid_hook.c` разошлась бы с
  upstream и потерялась при следующей синхронизации KernelSU-Next. Правильное
  место фикса — upstream `rifsxd/KernelSU-Next`: перенести побочные эффекты
  из syscall-хука в LSM-хук `task_fix_setuid`, который вызывается уже после
  успешной проверки creds.
- **Митигация до апстрим-фикса.** Не устанавливать недоверенные приложения,
  которым запрошен root; не выдавать root-доступ приложениям вне доверенного
  набора. Привилегия `always_allow` не эскалирует до root, поэтому риск
  ограничен обходом defense-in-depth (seccomp) и утечкой метаданных
  (`GET_INFO`).

### DEEP-05: `CONFIG_USER_NS=y` на 4.14.357 — **MEDIUM (конфигурационный риск)**

- **Где:** `arch/arm64/configs/vendor/docker.config`,
  `artifacts/v12-ksu/resolved.config` (`CONFIG_USER_NS=y`,
  `CONFIG_OVERLAY_FS=y`, `CONFIG_MEMCG=y`, `CONFIG_VETH`/`BRIDGE`/`IP_VS`).

- **Суть:** непривилегированные user namespaces включены. В 4.14
  `CONFIG_USER_NS_UNPRIVILEGED` и Debian-патч
  `kernel.unprivileged_userns_clone` отсутствуют; единственная ручка —
  `user.max_user_namespaces` (`kernel/ucount.c:71`).

- **Проверенные смягчения:**
  - `ovl_fs_type` (`fs/overlayfs/super.c:1245-1250`) **не** имеет
    `FS_USERNS_MOUNT` → unprivileged overlayfs внутри userns напрямую не
    смонтировать.
  - `CONFIG_SECURITY_APPARMOR=y`, но при `DEFAULT_SECURITY_SELINUX=y`
    AppArmor не активен без `security=apparmor`.

- **Патч (документация, применён):** предупреждение добавлено в `README.md`,
  `docs/features.md`, `docs/en/features.md`, `docs/uk/features.md`:

  > Для минимизации рисков эскалации привилегий рекомендуется установить
  > `sysctl -w user.max_user_namespaces=0`, так как в ядре 4.14 отсутствует
  > `USER_NS_UNPRIVILEGED`.

### DEEP-06: wakelock монитора не отпускается при `ip link down` — **LOW (функциональное)**

- **Где:** acquire `wlan_hdd_cfg80211.c:17153-17155`; release `:17015-17019`
  и `:17311-17316`. Ветка monitor в `hdd_stop_adapter()`
  (`wlan_hdd_main.c:7105-7121`) лок не отпускает; `hdd_wlan_exit` отпускает
  только при `conparam == MONITOR` (`:9145-9149`).

- **Сценарий:** live-переключение в monitor (интерфейс up) → `ip link down` →
  wakelock остаётся захваченным до SSR или перезагрузки.

- **Следствие:** повышенный расход батареи. Не memory safety.

- **Патч:** отпускать лок в monitor-ветке `hdd_stop_adapter()` под условием
  `monitor_mode_wl_held`.

---

## 3. Проверено, дефекта нет

### Wi-Fi

| Проверка | Результат |
|---|---|
| `wma_inject_send_one`: refcount `psoc`/`pdev` | `try_get_ref`/`release_ref` на всех путях (`:258-347`) |
| Владение nbuf | освобождается только при `!handed_over` (`:350-351`), `entry` освобождается всегда |
| `wma_inject_find_peer` | проверка `len < sizeof(struct ieee80211_frame)` (`:178`) до доступа к addr |
| Радиотап в `hdd_mon_hard_start_xmit` | `skb->len < sizeof(*rtap)` (`:5042`), `rtap_len >= skb->len` (`:5046`) |
| `wma_fill_tx_stats` (кандидат на CVE «OOB in tx_stats») | границы проверены: `len <= dst_len && len <= param_len` (`wma_utils.c:1143,1157,1171,1185`), `num_entries > param_buf->num_tx_stats` (`:1205`), overflow-гейт `num_peer_*` (`:1445-1456`) |

### USB Gadget

| Проверка | Результат |
|---|---|
| `f_hid` `report_desc` store | `len > PAGE_SIZE` → `-ENOSPC`, затем `kmemdup` (`f_hid.c:978-1003`) |
| `f_hid` EP0-буфер | `USB_COMP_EP0_BUFSIZ = 4096` (`include/linux/usb/composite.h:61`), `composite_setup` клампит `wLength` (`composite.c:1771-1777`) |
| `f_mass_storage` SCSI | проверки `lba >= curlun->num_sectors` (`f_mass_storage.c:667,810,993,1191`), CBW signature/length (`:2106-2154`) |
| `u_ether` `ifname` | `len >= IFNAMSIZ` → `-E2BIG`, затем `dev_valid_name()` (`u_ether.c`) |
| configfs-доступ | только root (0700); непривилегированный вектор не создаётся |
| `usb_arsenal.sh` `read_state` (state-файл) | после DEEP-03: владелец `root:root`, режим `600|400`, разбор через `sed`, charset `[A-Za-z0-9_.-]`; `source` удалён |
| `usb_arsenal.sh` `MODE_FILE` (`usb_arsenal.mode`) | **дефекта нет** — см. примечание ниже |

#### Примечание: `usb_arsenal.mode` — отрицательный результат

В скрипте два разных файла состояния, и их легко перепутать:

| Файл | Назначение | Обработка |
|---|---|---|
| `/data/local/tmp/usb_arsenal.state` | `prev_gadget`, `prev_udc` для восстановления штатного гаджета | **был** уязвим (`source`), закрыт в DEEP-03 |
| `/data/local/tmp/usb_arsenal.mode` | строка режима, применяемая при загрузке | безопасен, см. ниже |

`usb_arsenal.mode` **не исполняется и не может привести к инъекции команд**.
Цепочка: `cmd_boot` читает его как `want=$(cat "$MODE_FILE")` (в кавычках,
без `eval`), передаёт в `cmd_on "$want"`, затем в `build_gadget`, где строка
делится по запятым и каждое имя проходит через `func_dir "$f"` — функцию с
whitelist. Неизвестное имя возвращает пустую строку, и скрипт пишет
`WARN: неизвестная функция '$f', пропускаю`. Спецсимволы (`;`, `$(...)`,
перевод строки) не исполняются, потому что нигде не происходит повторного
разбора строки шеллом; в худшем случае они попадут в имя каталога configfs,
которое ядро отклонит.

Дополнительно: файл создаётся только `cmd_persist` (`echo "$want" > "$MODE_FILE"`)
от root, а `service.sh` вызывает `"$ARSENAL" boot` только при его наличии.
Поэтому отдельного фикса для `usb_arsenal.mode` не требуется — правка
DEEP-03 закрывает единственный реальный путь исполнения кода.

**Итог: при будущих аудитах `usb_arsenal.mode` проверять не нужно как вектор
RCE; единственным опасным файлом был `usb_arsenal.state`.**

### Docker

| Проверка | Результат |
|---|---|
| overlayfs в userns | `FS_USERNS_MOUNT` отсутствует → смонтировать нельзя |
| `max_user_namespaces` | существует в 4.14 (`kernel/ucount.c:71`), применим как ограничитель |
| LSM по умолчанию | SELinux (`CONFIG_DEFAULT_SECURITY_SELINUX=y`) |

### KernelSU / SUSFS

| Проверка | Результат |
|---|---|
| `ksu_ioctl_handlers` | таблица с `perm_check` корректна (`supercall/dispatch.c:919-1105`) |
| `GRANT_ROOT` | `allowed_for_su` |
| `GET_INFO` / `CHECK_SAFEMODE` | `always_allow` (см. DEEP-04 — доступны при обходе) |
| SUSFS supercall | гейт `current_uid().val != 0` (`supercall.c:220-224`) → root-only |

---

## 4. CVE и известные классы

### Что искали

Context7 **не содержит** `qcacld-3.0` и документации ядра Linux — для CVE
непригоден (проверено многократно). `websearch` возвращает HTTP 402.

Использован GitHub commit search (`gh api search/commits`) — он индексирует
сообщения коммитов Android/Linux-деревьев.

### Что нашли

| Фикс в upstream | Применимо к нам? |
|---|---|
| `qcacld-3.0: Fix OOB in wma_scan_roam.c` | файл присутствует (`core/wma/src/wma_scan_roam.c`); в наших путях инъекции не участвует; проверены границы в `wma_fill_tx_stats` — фикс уже есть |
| `qcacld-3.0: Fix out-of-bounds in tx_stats` | **фикс присутствует**: `len <= dst_len && len <= param_len`, `num_entries > num_tx_stats`, overflow-гейт `num_peer_*` |
| `qcacld-3.0: Clamp mcsidx to prevent out-of-bounds access` | `mcsidx` в нашем дереве в контексте WMA не встречается |
| `qcacld-3.0: Fix slab-out-of-bounds in wma_handle_hw_mode_trans_ind` | функция в нашем дереве **отсутствует** |
| `qcacld-3.0: clear the cached association response on reject, CVE-2026-65073` | путь SME/CSR; наш код его не затрагивает |

Версия нашего драйвера: `QWLAN_VERSIONSTR = "5.2.022.12B"`.

### Что не подтверждено

**Номера CVE не подтверждены** для наших путей: NVD/MITRE недоступны,
Context7 не содержит драйвер. Единственный номер, встреченный в индексе
коммитов (`CVE-2026-65073`), относится к пути SME/CSR, которого наши
модификации не касаются. Выдумывать номера недопустимо — приведены классы.

### Ограничение метода

GitHub API упёрся в secondary rate limit после трёх запросов; полный обход
истории qcacld за 2019–2026 не выполнен.

---

## 5. Gate-отчёт

| Гейт | Статус |
|---|---|
| **Coverage** | Wi-Fi: да / USB: да / Docker: да / KSU: да — все 4 подсистемы |
| **Evidence** | у каждой находки указан `file:line` и логическая цепочка |
| **CVE** | Context7 непригоден (зафиксировано); GitHub commit search использован, 5 фиксов сверено с кодом |
| **COUNTER-SYNC** | baseline `cc40d18ef`; тег v12 = `6bb1103a3`; код соответствует v12 |

### Сводка по severity

| ID | Severity | Подсистема | Статус |
|---|---|---|---|
| DEEP-01 | Medium | Wi-Fi | открыт, фикс предложен |
| DEEP-02 | Low | Wi-Fi | открыт, требует проверки на железе |
| DEEP-03 | Medium | USB (userspace) | открыт, фикс предложен |
| DEEP-04 | Medium | KSU | открыт, фикс предложен |
| DEEP-05 | Medium | Docker | **документирован** (митигация в README и docs) |
| DEEP-06 | Low | Wi-Fi | открыт, функциональное |

Critical и High: **нет**.

### Ранее известные, не переоткрывались

SEC-04, SEC-05, SEC-09, SEC-10, NIT-2 (`dp_main.c:6958`) — подтверждены как
присутствующие, статус не менялся.

---

## 6. Что не удалось проверить

- Номера CVE для наших путей — источники недоступны (см. п.4).
- DEEP-02 — требует воспроизведения на железе (SSR во время активной
  инъекции). Blind build.
- DEEP-04 — реальная эксплуатация требует проверки того, что `is_uid_manager`
  действительно срабатывает на перебираемый appid в целевой прошивке.
- SUSFS (12 подфункций) детально не аудировался: доступ только от root, вне
  критического пути.
- Полная история фиксов qcacld не пройдена — GitHub API rate limit.
