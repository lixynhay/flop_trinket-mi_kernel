# Возможности

## Wi-Fi: внешние USB-адаптеры

Встроены в ядро (`=y`): `MT7601U`, `MT76x0U`, `MT76x2U`, `RT2800USB`,
`ATH9K_HTC`, `RTL8192CU`, `RTL8XXXU`.

Модулями (`=m`): `88XXau.ko` (RTL8812AU/8814AU/8821AU), `8188eu.ko`
(RTL8188EUS/ETV). Причина `=m` — конфликт общих символов `rtw_*` при `=y`.

## mac80211: инъекция кадров

| Файл | Изменение |
|---|---|
| `net/mac80211/tx.c` | кадры из monitor-интерфейса помечаются `IEEE80211_TX_CTL_INJECTED`; отключено ожидание ACK, пропущена перенумерация sequence-номеров, не перезаписывается QoS-заголовок |
| `net/mac80211/cfg.c` | снято условие `local->open_count == local->monitors` |
| `net/wireless/chan.c` | снят `-EBUSY` при наличии non-monitor интерфейса |

## qcacld-3.0: WCN3990

Драйвер собран как модуль (`CONFIG_QCA_CLD_WLAN=m`, `wlan.ko`) — это позволяет
патчить его без перепрошивки boot.

| Компонент | Изменение |
|---|---|
| `core/hdd/src/wlan_hdd_main.c` | `ndo_start_xmit` для monitor; скрытый STA-vdev; carrier и TX-очереди; восстановление после SSR |
| `core/hdd/src/wlan_hdd_cfg80211.c` | live-переключение в monitor без `pld_power_off` |
| `core/wma/src/wma_frame_inject.c` | очередь инъекций: глубина 64, workqueue, backpressure, retry, flush, статистика |
| `core/cds/src/cds_api.c` | teardown очереди на пути `wma_needshutdown()` |

Monitor mode включается записью `4` в `/sys/module/wlan/parameters/con_mode`
(`QDF_GLOBAL_MONITOR_MODE`) либо live через `change_iface`.

## KernelSU Next + SUSFS

| Параметр | Значение |
|---|---|
| Источник | ветка `legacy`, тег `v3.4.2-legacy` |
| Режим хука | `CONFIG_KSU_MANUAL_HOOK=y` (не kprobes: upstream не рекомендует ниже 5.10) |
| SUSFS | 12 подфункций |

Вариант NoKSU не содержит ни символов, ни строк KernelSU/SUSFS.

## Docker (экспериментально)

`USER_NS`, `PID_NS`, `IPC_NS`, cgroup v1, overlayfs, `veth`/`bridge`/`macvlan`/
`ipvlan`/`vxlan`, `IPVS`, AppArmor. LSM по умолчанию — SELinux.

`CONFIG_USER_NS=y` расширяет поверхность локальных атак; включать осознанно.


> **Митигация эскалации привилегий.** В ядре 4.14 нет
> `CONFIG_USER_NS_UNPRIVILEGED` и Debian-патча `kernel.unprivileged_userns_clone`,
> поэтому единственный доступный ограничитель — счётчик user namespaces:
>
> ```sh
> sysctl -w user.max_user_namespaces=0
> ```
>
> Значение `0` полностью запрещает создание user namespaces непривилегированными
> процессами (и, как следствие, `unshare -U` / rootless-контейнеры). Если Docker
> нужен — вместо `0` задайте небольшой лимит, например `100`.

## Файловые системы

| ФС | Назначение |
|---|---|
| ext4 | `/system`, `/vendor` в большинстве прошивок |
| F2FS | `/data` |
| **EROFS** (v14+) | сжатые read-only образы `system`/`vendor` в AOSP 11+ |
| **SquashFS** (v14+) | альтернатива EROFS в части legacy-прошивок |

EROFS включён с подопциями `XATTR`, `POSIX_ACL`, `SECURITY`, `ZIP`
(последняя требует `LZ4_DECOMPRESS`); SquashFS — с `XATTR`, `ZLIB`.
До v14 обе ФС отсутствовали в конфиге, поэтому прошивка с образами в EROFS не
могла их смонтировать.

## USB Gadget

`mass_storage`, `rndis`, `ecm`, `ecm_subset`, `serial` (`gser`), `acm`, `hid`
через `/config/usb_gadget`, управление — `usb_arsenal.sh`.
