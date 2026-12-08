# Build

## Quick build

```sh
./build.sh ksu      # KernelSU variant
./build.sh noksu    # NoKSU variant
```

The script runs the full cycle: defconfig + fragments, `dtbs`, `Image.gz-dtb`,
`modules`, `dtbo.img`, ZIP packaging, then `gate_check.sh`.

Defaults: `CCACHE_DIR=/dev/shm/ccache`, `CC="ccache clang"`, `-j$(nproc)`
(capped at 12), `LD=aarch64-linux-gnu-ld`, `O=out` on ext4.

| Variable | Effect |
|---|---|
| `JOBS=N` | override the number of jobs |
| `NO_CCACHE=1` | disable ccache |
| `SKIP_GATES=1` | skip `gate_check.sh` |

## Manual build

```sh
make O=out ARCH=arm64 vendor/trinket_defconfig \
     vendor/xiaomi-trinket.config vendor/unified.config vendor/docker.config

make O=out ARCH=arm64 dtbs
make O=out ARCH=arm64 -j12 Image.gz-dtb modules
K=$PWD bash gate_check.sh
```

`dtbs` must be a separate pass: `Image.gz-dtb` embeds DTBs produced by it.

## Artifacts

| Path | Contents |
|---|---|
| `out/arch/arm64/boot/Image.gz-dtb` | kernel + 2 base DTBs |
| `out/arch/arm64/boot/dtbo.img` | DTBO overlay |
| `out/drivers/staging/qcacld-3.0/wlan.ko` | Wi-Fi driver |
| `out/**/*.ko` | modules |

## Toolchain

clang 21.1.8, aarch64 gcc 16.1.0, GNU Make 4.4.1, GNU `ld` linking.
LLD produces a `vmlinux` ~869 KiB larger with an identical config.

## Gates

`gate_check.sh` verifies artifacts, DTB/DTBO, module vermagic, USB configfs
symbols (Gate 4), qcacld monitor (Gate 5), KernelSU hook mode (Gate 6),
Docker and the injection queue (Gate 7), EROFS and SquashFS (Gate 8).
