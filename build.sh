#!/usr/bin/env bash
# FlopKernel build script
#
# Usage:
#   ./build.sh ksu      build KernelSU variant
#   ./build.sh noksu    build NoKSU variant
#
# Environment:
#   JOBS=N        override parallel jobs (default: nproc, capped at 12)
#   NO_CCACHE=1   disable ccache
#   SKIP_GATES=1  skip gate_check.sh
#
# Output: out/arch/arm64/boot/{Image.gz-dtb,dtbo.img}, out/**/*.ko,
#         ../dist/FlopKernel_NetHunter_willow_<VERSION>_<KSU|NoKSU>.zip

set -euo pipefail

VARIANT="${1:-}"
VERSION="${VERSION:-v14}"
case "$VARIANT" in
ksu)   DEFCONFIG=vendor/trinket_defconfig ;;
noksu) DEFCONFIG=vendor/trinket_noksu_defconfig ;;
*)
	printf 'usage: %s {ksu|noksu}\n' "$0" >&2
	exit 2
	;;
esac

KERNEL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$KERNEL_DIR"

# ---------------------------------------------------------------- parallelism
NPROC="$(nproc)"
JOBS="${JOBS:-$NPROC}"
# 7 GiB RAM: more than 12 jobs risks the OOM killer on this tree.
if [ "$JOBS" -gt 12 ]; then
	JOBS=12
fi

# ---------------------------------------------------------------- ccache
if [ "${NO_CCACHE:-0}" = "1" ]; then
	CC_BIN=clang
	printf '[build] ccache: disabled\n'
else
	if ! command -v ccache >/dev/null 2>&1; then
		printf '[build] error: ccache not found (use NO_CCACHE=1 to skip)\n' >&2
		exit 1
	fi
	CCACHE_DIR="${CCACHE_DIR:-/dev/shm/ccache}"
	export CCACHE_DIR
	mkdir -p "$CCACHE_DIR"
	# Cap the cache so it cannot fill tmpfs and starve the compilers.
	ccache -M 2G >/dev/null 2>&1 || true
	CC_BIN="ccache clang"
	printf '[build] ccache: %s\n' "$CCACHE_DIR"
fi

# ---------------------------------------------------------------- toolchain
MAKE_ARGS=(
	ARCH=arm64
	O=out
	CC="$CC_BIN"
	CROSS_COMPILE=aarch64-linux-gnu-
	CROSS_COMPILE_ARM32=arm-linux-gnueabi-
	CLANG_TRIPLE=aarch64-linux-gnu-
	READELF=llvm-readelf
	OBJSIZE=llvm-size
	OBJDUMP=llvm-objdump
	OBJCOPY=llvm-objcopy
	STRIP=llvm-strip
	NM=llvm-nm
	AR=llvm-ar
	HOSTAR=llvm-ar
	HOSTAS=llvm-as
	HOSTNM=llvm-nm
	LD=aarch64-linux-gnu-ld
)

printf '[build] variant:   %s\n' "$VARIANT"
printf '[build] defconfig: %s\n' "$DEFCONFIG"
printf '[build] jobs:      %s\n' "$JOBS"

START=$(date +%s)

# ---------------------------------------------------------------- 1. config
printf '[build] 1/6 defconfig\n'
make -j"$JOBS" "${MAKE_ARGS[@]}" \
	"$DEFCONFIG" \
	vendor/xiaomi-trinket.config \
	vendor/unified.config \
	vendor/docker.config

# ---------------------------------------------------------------- 2. dtbs
# Must be a separate pass: Image.gz-dtb embeds DTBs produced by this step.
printf '[build] 2/6 dtbs\n'
make -j"$JOBS" "${MAKE_ARGS[@]}" dtbs

# ---------------------------------------------------------------- 3. kernel
printf '[build] 3/6 kernel + modules\n'
make -j"$JOBS" "${MAKE_ARGS[@]}" Image.gz-dtb modules

# ---------------------------------------------------------------- 4. image
printf '[build] 4/6 Image.gz-dtb\n'
make -j"$JOBS" "${MAKE_ARGS[@]}" Image.gz-dtb

# ---------------------------------------------------------------- 5. dtbo
printf '[build] 5/6 dtbo.img\n'
python3 scripts/dtc/libfdt/mkdtboimg.py create out/arch/arm64/boot/dtbo.img \
	--custom0=0x00000000 --custom1=0x00000000 --page_size=4096 \
	out/arch/arm64/boot/dts/xiaomi/ginkgo-trinket-overlay.dtbo

# ---------------------------------------------------------------- 6. package
# usb_arsenal.sh has a single source of truth in scripts/; it is copied into
# AnyKernel3/modules/ here so the flashable zip always carries the tracked copy.
printf '[build] 6/6 package\n'
bash scripts/make_zip.sh "$VARIANT" "$VERSION"

ELAPSED=$(( $(date +%s) - START ))

# ---------------------------------------------------------------- gates
if [ "${SKIP_GATES:-0}" = "1" ]; then
	printf '[build] gates: skipped (SKIP_GATES=1)\n'
	GATE_RC=0
else
	printf '[build] gates: gate_check.sh\n'
	set +e
	K="$KERNEL_DIR" bash gate_check.sh
	GATE_RC=$?
	set -e
fi

# ---------------------------------------------------------------- summary
printf '\n[build] artifacts\n'
for f in out/arch/arm64/boot/Image.gz-dtb \
         out/arch/arm64/boot/dtbo.img \
         out/drivers/staging/qcacld-3.0/wlan.ko; do
	if [ -f "$f" ]; then
		printf '  %-52s %10s B\n' "$f" "$(stat -c%s "$f")"
	else
		printf '  %-52s MISSING\n' "$f"
	fi
done

if [ "${NO_CCACHE:-0}" != "1" ]; then
	printf '\n[build] ccache statistics\n'
	ccache -s 2>/dev/null | sed 's/^/  /' || true
fi

printf '\n[build] elapsed: %ss (jobs=%s, variant=%s)\n' "$ELAPSED" "$JOBS" "$VARIANT"
if [ "$GATE_RC" -ne 0 ]; then
	printf '[build] RESULT: gates FAILED (rc=%s)\n' "$GATE_RC" >&2
	exit "$GATE_RC"
fi
printf '[build] RESULT: OK\n'
