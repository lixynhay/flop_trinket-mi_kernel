# Можливості

## Wi-Fi: зовнішні USB-адаптери

Вбудовані в ядро (`=y`): `MT7601U`, `MT76x0U`, `MT76x2U`, `RT2800USB`,
`ATH9K_HTC`, `RTL8192CU`, `RTL8XXXU`.

Модулями (`=m`): `88XXau.ko` (RTL8812AU/8814AU/8821AU), `8188eu.ko`
(RTL8188EUS/ETV). Причина `=m` — конфлікт спільних символів `rtw_*` при `=y`.

## mac80211: ін'єкція кадрів

| Файл | Зміна |
|---|---|
| `net/mac80211/tx.c` | кадри з monitor-інтерфейсу позначаються `IEEE80211_TX_CTL_INJECTED`; вимкнено очікування ACK, пропущено перенумерацію sequence-номерів, не перезаписується QoS-заголовок |
| `net/mac80211/cfg.c` | знято умову `local->open_count == local->monitors` |
| `net/wireless/chan.c` | знято `-EBUSY` за наявності non-monitor інтерфейсу |

## qcacld-3.0: WCN3990

Драйвер зібрано як модуль (`CONFIG_QCA_CLD_WLAN=m`, `wlan.ko`) — це дозволяє
патчити його без перепрошивки boot.

| Компонент | Зміна |
|---|---|
| `core/hdd/src/wlan_hdd_main.c` | `ndo_start_xmit` для monitor; прихований STA-vdev; carrier і TX-черги; відновлення після SSR |
| `core/hdd/src/wlan_hdd_cfg80211.c` | live-перемикання в monitor без `pld_power_off` |
| `core/wma/src/wma_frame_inject.c` | черга ін'єкцій: глибина 64, workqueue, backpressure, retry, flush, статистика |
| `core/cds/src/cds_api.c` | teardown черги на шляху `wma_needshutdown()` |

Monitor mode вмикається записом `4` у `/sys/module/wlan/parameters/con_mode`
(`QDF_GLOBAL_MONITOR_MODE`) або live через `change_iface`.

## KernelSU Next + SUSFS

| Параметр | Значення |
|---|---|
| Джерело | гілка `legacy`, тег `v3.4.2-legacy` |
| Режим хука | `CONFIG_KSU_MANUAL_HOOK=y` (не kprobes: upstream не рекомендує нижче 5.10) |
| SUSFS | 12 підфункцій |

Варіант NoKSU не містить ані символів, ані рядків KernelSU/SUSFS.

## Docker (експериментально)

`USER_NS`, `PID_NS`, `IPC_NS`, cgroup v1, overlayfs, `veth`/`bridge`/`macvlan`/
`ipvlan`/`vxlan`, `IPVS`, AppArmor. LSM за замовчуванням — SELinux.

`CONFIG_USER_NS=y` розширює поверхню локальних атак; вмикати усвідомлено.


> **Пом'якшення ескалації привілеїв.** У ядрі 4.14 немає
> `CONFIG_USER_NS_UNPRIVILEGED` і Debian-патча `kernel.unprivileged_userns_clone`,
> тому єдиний доступний обмежувач — лічильник user namespaces:
>
> ```sh
> sysctl -w user.max_user_namespaces=0
> ```
>
> `0` повністю забороняє створення user namespaces непривілейованими процесами
> (і, як наслідок, `unshare -U` та rootless-контейнери). Якщо Docker потрібен —
> замість `0` задайте невеликий ліміт, наприклад `100`.

## Файлові системи

| ФС | Призначення |
|---|---|
| ext4 | `/system`, `/vendor` у більшості прошивок |
| F2FS | `/data` |
| **EROFS** (v14+) | стиснені read-only образи `system`/`vendor` в AOSP 11+ |
| **SquashFS** (v14+) | альтернатива EROFS у частині legacy-прошивок |

EROFS увімкнено з підопціями `XATTR`, `POSIX_ACL`, `SECURITY`, `ZIP` (остання
потребує `LZ4_DECOMPRESS`); SquashFS — з `XATTR`, `ZLIB`. До v14 обидві ФС були
відсутні в конфігу, тому прошивка з образами в EROFS не могла їх змонтувати.

## USB Gadget

`mass_storage`, `rndis`, `ecm`, `ecm_subset`, `serial` (`gser`), `acm`, `hid`
через `/config/usb_gadget`, керування — `usb_arsenal.sh`.
