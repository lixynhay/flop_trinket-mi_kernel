# Features

## Wi-Fi: external USB adapters

Built in (`=y`): `MT7601U`, `MT76x0U`, `MT76x2U`, `RT2800USB`, `ATH9K_HTC`,
`RTL8192CU`, `RTL8XXXU`.

As modules (`=m`): `88XXau.ko` (RTL8812AU/8814AU/8821AU), `8188eu.ko`
(RTL8188EUS/ETV). `=m` is required because both conflict on shared `rtw_*`
symbols when built in.

## mac80211: frame injection

| File | Change |
|---|---|
| `net/mac80211/tx.c` | monitor-interface frames are tagged `IEEE80211_TX_CTL_INJECTED`; ACK wait disabled, sequence renumbering skipped, QoS header not rewritten |
| `net/mac80211/cfg.c` | removed the `local->open_count == local->monitors` condition |
| `net/wireless/chan.c` | removed `-EBUSY` when a non-monitor interface exists |

## qcacld-3.0: WCN3990

The driver is built as a module (`CONFIG_QCA_CLD_WLAN=m`, `wlan.ko`), which
allows patching it without reflashing boot.

| Component | Change |
|---|---|
| `core/hdd/src/wlan_hdd_main.c` | `ndo_start_xmit` for monitor; hidden STA vdev; carrier and TX queues; recovery after SSR |
| `core/hdd/src/wlan_hdd_cfg80211.c` | live switch to monitor without `pld_power_off` |
| `core/wma/src/wma_frame_inject.c` | injection queue: depth 64, workqueue, backpressure, retry, flush, statistics |
| `core/cds/src/cds_api.c` | queue teardown on the `wma_needshutdown()` path |

Monitor mode is enabled by writing `4` to
`/sys/module/wlan/parameters/con_mode` (`QDF_GLOBAL_MONITOR_MODE`) or live via
`change_iface`.

## KernelSU Next + SUSFS

| Parameter | Value |
|---|---|
| Source | `legacy` branch, tag `v3.4.2-legacy` |
| Hook mode | `CONFIG_KSU_MANUAL_HOOK=y` (not kprobes: upstream does not recommend them below 5.10) |
| SUSFS | 12 subfeatures |

The NoKSU variant contains no KernelSU/SUSFS symbols or strings.

## Docker (experimental)

`USER_NS`, `PID_NS`, `IPC_NS`, cgroup v1, overlayfs, `veth`/`bridge`/`macvlan`/
`ipvlan`/`vxlan`, `IPVS`, AppArmor. The default LSM remains SELinux.

`CONFIG_USER_NS=y` widens the local attack surface; enable deliberately.


> **Privilege-escalation mitigation.** Kernel 4.14 has neither
> `CONFIG_USER_NS_UNPRIVILEGED` nor the Debian `kernel.unprivileged_userns_clone`
> patch, so the only available knob is the user-namespace counter:
>
> ```sh
> sysctl -w user.max_user_namespaces=0
> ```
>
> `0` blocks unprivileged user-namespace creation entirely (and therefore
> `unshare -U` and rootless containers). If Docker is needed, use a small limit
> such as `100` instead of `0`.

## Filesystems

| FS | Purpose |
|---|---|
| ext4 | `/system`, `/vendor` in most ROMs |
| F2FS | `/data` |
| **EROFS** (v14+) | compressed read-only `system`/`vendor` images in AOSP 11+ |
| **SquashFS** (v14+) | alternative to EROFS in some legacy ROMs |

EROFS is enabled with `XATTR`, `POSIX_ACL`, `SECURITY` and `ZIP` sub-options
(the last pulls in `LZ4_DECOMPRESS`); SquashFS with `XATTR` and `ZLIB`.
Before v14 neither filesystem was in the config, so a ROM with EROFS images
could not mount them.

## USB Gadget

`mass_storage`, `rndis`, `ecm`, `ecm_subset`, `serial` (`gser`), `acm`, `hid`
via `/config/usb_gadget`, controlled by `usb_arsenal.sh`.
