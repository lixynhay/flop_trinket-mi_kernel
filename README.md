# FlopKernel — NetHunter Edition

Linux kernel for Xiaomi Redmi Note 8 / Note 8T (Qualcomm trinket platform).

> **Full documentation: https://lixynhay.github.io/flop_trinket-mi_kernel/**
>
> Available in [English](https://lixynhay.github.io/flop_trinket-mi_kernel/en/),
> [Русский](https://lixynhay.github.io/flop_trinket-mi_kernel/),
> [Українська](https://lixynhay.github.io/flop_trinket-mi_kernel/uk/).

| Parameter | Value |
|---|---|
| Kernel version | `4.14.357-openela` |
| Devices | `ginkgo` (Redmi Note 8), `willow` (Redmi Note 8T) |
| SoC | Qualcomm SM6125 (trinket) |
| Architecture | `arm64` / `aarch64` |
| Delivery format | AnyKernel3 ZIP (boot + dtbo) |
| Target ROMs | AOSP Android 11–17 |

Releases: https://github.com/lixynhay/flop_trinket-mi_kernel/releases

## Features

- **External USB Wi-Fi**: `mt7601u`, `mt76x0u`, `mt76x2u`, `rt2800usb`,
  `ath9k_htc`, `rtl8192cu`, `rtl8xxxu` built in; `88XXau.ko` and `8188eu.ko`
  as modules.
- **mac80211 frame injection**: `IEEE80211_TX_CTL_INJECTED` handling, no ACK
  wait, no sequence renumbering, QoS header preserved; monitor channel change
  allowed while a managed interface is up.
- **qcacld-3.0 / WCN3990**: monitor mode and management-frame injection.
  Built as a module (`CONFIG_QCA_CLD_WLAN=m`) so the driver can be patched
  without reflashing boot. Live switch to monitor without `pld_power_off`.
- **KernelSU Next + SUSFS** (KSU variant): `legacy` branch, manual hook,
  12 SUSFS subfeatures.
- **Docker (experimental)**: namespaces, cgroup v1, overlayfs, veth/bridge/
  macvlan/ipvlan/vxlan, IPVS, AppArmor.
- **USB Gadget**: mass storage, RNDIS, ECM, serial, ACM, HID via
  `/config/usb_gadget`.
- **WireGuard** 1.0.20220627, **ZRAM** + **ZSWAP**.

## Build

```sh
./build.sh ksu      # KernelSU variant
./build.sh noksu    # NoKSU variant
```

Defaults: `CCACHE_DIR=/dev/shm/ccache`, `CC="ccache clang"`, `-j$(nproc)`
(capped at 12), `LD=aarch64-linux-gnu-ld`, `O=out` on ext4, then
`gate_check.sh`. Overrides: `JOBS=N`, `NO_CCACHE=1`, `SKIP_GATES=1`.

A warm ccache build takes 89 s versus 321 s without a cache (4x). See
[benchmarks](https://lixynhay.github.io/flop_trinket-mi_kernel/en/benchmarks/).

## Install

1. Back up `boot` and `dtbo` (TWRP/OrangeFox → Backup).
2. Flash `FlopKernel_NetHunter_willow_v14_KSU.zip` or `..._NoKSU.zip`.
3. Wipe Cache / Dalvik.
4. Reboot.

The NoKSU variant requires a separate Magisk install: the kernel contains no
KernelSU, and without a root manager `post-fs-data.sh` cannot load `wlan.ko`.

## ROM compatibility

**Built for AOSP 11-17 (LineageOS, crDroid, PixelExperience, Project Infinity X).
MIUI/HyperOS are NOT supported.**

The zip replaces the kernel and DTB inside your ROM's `boot` image, flashes
`dtbo`, and installs a systemless module into `/data/adb`. It does not modify
the `system` or `vendor` partitions and does not patch `vbmeta`, so it inherits
the ROM's userspace and its vendor kernel modules. Dynamic partitions are
covered (`dm-linear`, `dm-verity`, `dm-crypt`), as are the Android 10+
requirements (PSI, memcg, zram, binderfs, F2FS/ext4/overlayfs).

Two conditions decide whether the ROM's vendor modules load at all, and both
must be checked before flashing:

- **`vermagic` must match.** Our modules are `4.14.357`; `adb shell uname -r`
  must report the same.
- **`CONFIG_MODVERSIONS` must match.** This kernel has it on, with
  `MODULE_FORCE_LOAD` off, so a module built without `__versions` is rejected
  (`kernel/module.c:1297-1298`). The stock `trinket-perf_defconfig` has it off.

MIUI and HyperOS are out of scope for three reasons: their vendor modules fail
the CRC check, MIUI expects its own kernel interfaces, and its AVB/dm-verity is
keyed to the stock kernel.

Filesystems: ext4, F2FS, EROFS and SquashFS are all enabled from v14 (v13 could
not mount EROFS or SquashFS images at all).

Known gap: the AVB targets (`DM_VERITY_AVB`, `DM_ANDROID_VERITY`) are off, so a
ROM that verifies integrity through `vbmeta` may fail to mount its partitions.
Full details and a pre-flight checklist: [ROM compatibility](docs/rom-compatibility.md).

## Constraints

| Constraint | Detail |
|---|---|
| Blind build | No physical device; the kernel has not been tested on hardware. |
| ROMs | AOSP Android 11–17 only. MIUI/HyperOS unsupported — see [ROM compatibility](docs/rom-compatibility.md). |
| WCN3990 | 2.4 GHz only (`BandCapability=1` in stock firmware). |
| `con_mode` | Boot-time only for the legacy path; live switch is vdev-level. |
| `wlan.ko` | Without the module loaded, Wi-Fi does not work at all. |
| Docker | `USER_NS` widens the local attack surface. Untested on device. |
| Required | A `boot` and `dtbo` backup before flashing. |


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

## Repository layout

| Path | Purpose |
|---|---|
| `arch/arm64/configs/vendor/` | defconfigs and fragments (`docker.config`) |
| `drivers/staging/qcacld-3.0/` | WCN3990 driver: HDD, WMA, injection patch |
| `drivers/staging/qca-wifi-host-cmn/` | shared qcacld layer (QDF, WMI, objmgr) |
| `drivers/kernelsu/` | KernelSU Next (`legacy` branch) |
| `fs/susfs.c`, `include/linux/susfs*.h` | SUSFS |
| `net/mac80211/`, `net/wireless/` | frame injection patch |
| `security-reports/` | security audits and peer reviews |
| `reports/` | architecture analyses |
| `docs/` | documentation site source (ru/en/ua) |
| `build.sh` | build entry point |
| `gate_check.sh` | static gates 0–7 |

## Troubleshooting

| Symptom | Action |
|---|---|
| Bootloop | Restore the `boot` and `dtbo` backup in recovery. |
| Wi-Fi gone | `su -c 'recover_wifi.sh'`; otherwise reflash the ZIP or the boot backup. |
| Monitor mode does not start | Check `post-fs-data.sh` and `/data/local/tmp/flop_nethunter_pfs.log`; `enable_monitor.sh status`. |

## Credits

- [FlopKernel](https://github.com/Flopster101/flop_ginkgo_kernel) (Flopster101) — original base
- [ex18a/qcacld-monitor-injection](https://github.com/ex18a/qcacld-monitor-injection) — qcacld injection patch (MIT)
- [flesh91/ticwatch-pro5-nethunter](https://github.com/flesh91/ticwatch-pro5-nethunter) — WCN3990 reports
- [KernelSU Next](https://github.com/KernelSU-Next/KernelSU-Next) — root solution
- [SUSFS](https://gitlab.com/simonpunk/susfs4ksu) (simonpunk) — hiding
- [aircrack-ng/rtl8812au](https://github.com/aircrack-ng/rtl8812au) — RTL8812AU driver
- [AnyKernel3](https://github.com/osm0sis/AnyKernel3) (osm0sis) — packaging

## License

GPLv2. Proprietary Qualcomm, Realtek, MediaTek and Atheros components remain
under their own licenses. The qcacld injection patch derives from
`ex18a/qcacld-monitor-injection` (MIT); the notice is preserved in the file
header.
