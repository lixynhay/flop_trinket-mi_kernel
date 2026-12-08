# FlopKernel NetHunter

Linux kernel for Xiaomi Redmi Note 8 / Note 8T (Qualcomm trinket platform).

| Parameter | Value |
|---|---|
| Version | `v14-nethunter-beta` |
| Kernel version | `4.14.357-openela` |
| Devices | `ginkgo` (Redmi Note 8), `willow` (Redmi Note 8T) |
| SoC | Qualcomm SM6125 (trinket) |
| Architecture | `arm64` / `aarch64` |
| Delivery format | AnyKernel3 ZIP (boot + dtbo) |
| Target ROMs | AOSP Android 11–17 |

## Navigation

- [Build](build.md) — `build.sh`, manual recipe, artifacts
- [Features](features.md) — drivers, patches, KSU/SUSFS, Docker, USB
- [ROM compatibility](rom-compatibility.md) — AOSP 11–17, MIUI/HyperOS
- [Testing](testing.md) — monitor mode on WCN3990
- [Security](security.md) — audits and fixed defects
- [Benchmarks](benchmarks.md) — build time measurements

## Releases

https://github.com/lixynhay/flop_trinket-mi_kernel/releases

## Status

Blind build: there is no physical device, the kernel has not been tested on
hardware. Back up the `boot` and `dtbo` partitions before flashing.
