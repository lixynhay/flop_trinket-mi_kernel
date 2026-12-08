#!/usr/bin/env bash
# FlopKernel ZIP packager.
#
# Usage:
#   scripts/make_zip.sh ksu|noksu [version]
#
# Assembles a flashable AnyKernel3 zip from out/ plus the AnyKernel3 tree.
# The single source of truth for usb_arsenal.sh is kernel/scripts/usb_arsenal.sh;
# it is copied into AnyKernel3/modules/ here, never edited there.
#
# Output: ../dist/FlopKernel_NetHunter_willow_<version>_<KSU|NoKSU>.zip

set -euo pipefail

VARIANT="${1:-}"
VERSION="${2:-v13}"

case "$VARIANT" in
ksu)   SUFFIX=KSU;   LABEL="KSU" ;;
noksu) SUFFIX=NoKSU; LABEL="NoKSU" ;;
*)
	printf 'usage: %s {ksu|noksu} [version]\n' "$0" >&2
	exit 2
	;;
esac

K="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AK="$K/../AnyKernel3"
OUT="$K/out"
DIST="$K/../dist"
NAME="FlopKernel_NetHunter_willow_${VERSION}_${SUFFIX}"
ZIP="$DIST/$NAME.zip"

die() { printf '[zip] error: %s\n' "$*" >&2; exit 1; }
say() { printf '[zip] %s\n' "$*"; }

[ -d "$AK" ] || die "AnyKernel3 not found at $AK"
[ -f "$OUT/arch/arm64/boot/Image.gz-dtb" ] || die "Image.gz-dtb missing; run build.sh first"
[ -f "$OUT/arch/arm64/boot/dtbo.img" ] || die "dtbo.img missing; run build.sh first"
[ -f "$OUT/drivers/staging/qcacld-3.0/wlan.ko" ] || die "wlan.ko missing; run build.sh first"
[ -f "$K/scripts/usb_arsenal.sh" ] || die "scripts/usb_arsenal.sh missing"

mkdir -p "$DIST"

# ---------------------------------------------------------------- payload
say "staging $NAME"

cp -f "$OUT/arch/arm64/boot/Image.gz-dtb" "$AK/Image.gz-dtb"
cp -f "$OUT/arch/arm64/boot/dtbo.img"     "$AK/dtbo.img"

# usb_arsenal.sh: tracked source -> packaging location
cp -f "$K/scripts/usb_arsenal.sh" "$AK/modules/usb_arsenal.sh"
chmod 755 "$AK/modules/usb_arsenal.sh"

# kernel modules listed in <project>/artifacts/modules.paths.txt
MODLIST="$K/../artifacts/modules.paths.txt"
mkdir -p "$AK/modules/system/lib/modules"
[ -f "$MODLIST" ] || die "modules list missing: $MODLIST"

# Never ship a module left over from a previous packaging run.
rm -f "$AK"/modules/system/lib/modules/*.ko

MISSING=0
COPIED=0
while read -r rel; do
	[ -n "$rel" ] || continue
	src="$OUT/$rel"
	if [ ! -f "$src" ]; then
		printf '[zip] warn: %s not built (built-in?), skipped\n' "$rel" >&2
		MISSING=$((MISSING + 1))
		continue
	fi
	cp -f "$src" "$AK/modules/system/lib/modules/$(basename "$rel")"
	COPIED=$((COPIED + 1))
done < "$MODLIST"

# wlan.ko is the whole point of this kernel; it is not in modules.paths.txt.
cp -f "$OUT/drivers/staging/qcacld-3.0/wlan.ko" \
      "$AK/modules/system/lib/modules/wlan.ko"
COPIED=$((COPIED + 1))

say "modules copied: $COPIED, skipped: $MISSING"
[ "$COPIED" -gt 1 ] || die "no kernel modules were staged"

# Guard against the v12-style mistake: a leftover wlan.ko would ship a kernel
# module that does not contain the fixes in this build.
STAGED="$AK/modules/system/lib/modules/wlan.ko"
[ -f "$STAGED" ] || die "wlan.ko was not staged"
SRC_SUM=$(sha256sum "$OUT/drivers/staging/qcacld-3.0/wlan.ko" | cut -d' ' -f1)
DST_SUM=$(sha256sum "$STAGED" | cut -d' ' -f1)
[ "$SRC_SUM" = "$DST_SUM" ] || die "staged wlan.ko differs from out/ ($DST_SUM vs $SRC_SUM)"
say "wlan.ko verified against out/: ${SRC_SUM:0:16}"

# variant identity
if [ -f "$AK/modules/module.prop" ]; then
	if [ "$VARIANT" = "ksu" ]; then
		DESC="Live Monitor Mode (vdev-level switch, no chip reboot). WCN3990 monitor + mgmt-frame injection (patched wlan.ko). KernelSU built in. External USB Wi-Fi injection, USB Gadget Arsenal, Docker (experimental). WireGuard, ZSWAP."
	else
		DESC="Live Monitor Mode (vdev-level switch, no chip reboot). WCN3990 monitor + mgmt-frame injection (patched wlan.ko). No built-in KernelSU - root via Magisk (REQUIRED). External USB Wi-Fi injection, USB Gadget Arsenal, Docker (experimental). WireGuard, ZSWAP."
	fi
	sed -i "s/^version=.*/version=${VERSION}-${LABEL}/" "$AK/modules/module.prop"
	sed -i "s/^versionCode=.*/versionCode=$(printf '%s' "$VERSION" | tr -dc '0-9')/" \
		"$AK/modules/module.prop"
	sed -i "s/^description=.*/description=${DESC}/" "$AK/modules/module.prop"
fi
sed -i "s/^kernel.string=.*/kernel.string=FloppyKernel NetHunter ${VERSION} ${LABEL} (ginkgo\/willow)/" \
	"$AK/anykernel.sh"

# ---------------------------------------------------------------- archive
rm -f "$ZIP"
( cd "$AK" && zip -qr9 "$ZIP" . -x '.git/*' -x '.git' -x '*.zip' )

say "created $ZIP ($(stat -c%s "$ZIP") B)"
say "sha256 $(sha256sum "$ZIP" | cut -d' ' -f1)"

# Final check: the archive must carry the tracked usb_arsenal.sh byte for byte.
ZIP_SUM=$(unzip -p "$ZIP" modules/usb_arsenal.sh | sha256sum | cut -d' ' -f1)
[ "$ZIP_SUM" = "$(sha256sum "$K/scripts/usb_arsenal.sh" | cut -d' ' -f1)" ] \
	|| die "usb_arsenal.sh in the zip differs from scripts/usb_arsenal.sh"
say "usb_arsenal.sh verified in zip: ${ZIP_SUM:0:16}"
