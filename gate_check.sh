#!/bin/bash
# FlopKernel static gates (trinket / ginkgo / willow)
# Run from the kernel tree root, e.g.:  bash gate_check.sh
set -u

K="${K:-$(pwd)}"
OUT="$K/out"
BOOT="$OUT/arch/arm64/boot"
IMG="$BOOT/Image.gz-dtb"
DTBO="$BOOT/dtbo.img"
RELEASE_FILE="$OUT/include/config/kernel.release"
DTBO_SRC="$OUT/arch/arm64/boot/dts/xiaomi/ginkgo-trinket-overlay.dtbo"

fail=0
ok()  { printf 'PASS: %s\n' "$*"; }
bad() { printf 'FAIL: %s\n' "$*"; fail=1; }
info(){ printf '      %s\n' "$*"; }

echo "=============================================================="
echo " Gate 0: build artifacts"
echo "=============================================================="
if [ -f "$IMG" ]; then
  ok "Image.gz-dtb ($(stat -c%s "$IMG") bytes)"
else
  bad "Image.gz-dtb missing: $IMG"
fi
[ -f "$OUT/vmlinux" ] && ok "vmlinux ($(stat -c%s "$OUT/vmlinux") bytes)" || bad "vmlinux missing"
[ -f "$RELEASE_FILE" ] && ok "kernel.release = $(cat "$RELEASE_FILE")" || bad "kernel.release missing"

echo
echo "=============================================================="
echo " Gate 1: DTB payload inside Image.gz-dtb"
echo "=============================================================="
# NOTE: the string "willow" does not exist anywhere in this tree's DTS
# (ginkgo and willow share the same trinket DTS), so the check is done on
# the real selection keys used by the Qualcomm bootloader: msm-id/board-id,
# plus __symbols__ which the bootloader needs to apply the dtbo overlay.
if [ -f "$IMG" ]; then
  python3 - "$IMG" <<'PY'
import sys, zlib, struct

path = sys.argv[1]
data = open(path, "rb").read()
d = zlib.decompressobj(16 + zlib.MAX_WBITS)
d.decompress(data)
rest = d.unused_data

if len(rest) < 8:
    print("FAIL: no appended DTB region (image is kernel-only)")
    sys.exit(1)

def parse(blob):
    hdr = struct.unpack(">10I", blob[:40])
    off_struct, off_strings = hdr[2], hdr[3]
    size_strings, size_struct = hdr[8], hdr[9]
    strs = blob[off_strings:off_strings + size_strings]
    def s(o):
        e = strs.index(b"\x00", o)
        return strs[o:e].decode("latin-1")
    p, depth, props, end = off_struct, 0, {}, off_struct + size_struct
    while p + 4 <= end:
        tok, = struct.unpack(">I", blob[p:p+4]); p += 4
        if tok == 1:
            e = blob.index(b"\x00", p); p = (e + 1 + 3) & ~3; depth += 1
        elif tok == 2:
            depth -= 1
            if depth < 0: break
        elif tok == 3:
            ln, no = struct.unpack(">II", blob[p:p+8]); p += 8
            val = blob[p:p+ln]; p = (p + ln + 3) & ~3
            if depth == 1: props[s(no)] = val
        elif tok == 4:
            pass
        elif tok == 9:
            break
        else:
            break
    return props, b"__symbols__" in blob

def u32s(v, n):
    if len(v) < 4 * n: return None
    return struct.unpack(">%dI" % n, v[:4*n])

off, n, rows = 0, 0, []
while off + 8 <= len(rest):
    magic, = struct.unpack(">I", rest[off:off+4])
    if magic != 0xD00DFEED: break
    ts, = struct.unpack(">I", rest[off+4:off+8])
    blob = rest[off:off+ts]
    props, syms = parse(blob)
    model = props.get("model", b"").rstrip(b"\x00").decode("latin-1", "replace")
    msm = u32s(props.get("qcom,msm-id", b""), 2)
    bid = u32s(props.get("qcom,board-id", b""), 2)
    rows.append((n+1, ts, syms, model, msm, bid))
    n += 1; off += ts

if n == 0:
    print("FAIL: zero DTBs appended")
    sys.exit(1)

print("      %d DTB(s), %d bytes total" % (n, off))
for i, ts, syms, model, msm, bid in rows:
    m = "msm-id=%s" % ("/".join("0x%x" % x for x in msm) if msm else "?")
    b = "board-id=%s" % ("/".join("0x%x" % x for x in bid) if bid else "?")
    print("      #%-2d %7d B  symbols=%-5s %s %s  %s" % (i, ts, syms, m, b, model))

errs = []
if not any(r[2] for r in rows):
    errs.append("no appended DTB carries __symbols__ (dtbo overlay cannot be applied)")
if not any(r[4] and r[4][0] == 394 for r in rows):
    errs.append("no appended DTB with qcom,msm-id = <394 ...> (trinket)")

for e in errs:
    print("FAIL: " + e)
sys.exit(1 if errs else 0)
PY
  if [ $? -eq 0 ]; then
    ok "DTB payload valid (trinket msm-id present, base has __symbols__)"
  else
    bad "DTB payload check failed (see above)"
  fi
else
  bad "skipped: Image.gz-dtb missing"
fi

echo
echo "=============================================================="
echo " Gate 2: dtbo.img"
echo "=============================================================="
if [ ! -f "$DTBO" ]; then
  bad "dtbo.img missing: $DTBO"
  info "this tree has no dtbo.img make target; build it explicitly:"
  info "  python3 scripts/dtc/libfdt/mkdtboimg.py create $DTBO \\"
  info "    --custom0=0x00000000 --custom1=0x00000000 --page_size=4096 $DTBO_SRC"
else
  python3 - "$DTBO" <<'PY'
import sys, struct

path = sys.argv[1]
buf = open(path, "rb").read()
if len(buf) < 32:
    print("FAIL: dtbo.img too small"); sys.exit(1)
magic, total, hsz, esz, cnt, eoff, psz, ver = struct.unpack(">8I", buf[:32])
if magic != 0xD7B7AB1E:
    print("FAIL: bad dtbo magic 0x%08x" % magic); sys.exit(1)
print("      magic=0x%08x total=%d header=%d entry=%d count=%d page=%d ver=%d"
      % (magic, total, hsz, esz, cnt, psz, ver))
if cnt < 1:
    print("FAIL: dtbo.img has no entries"); sys.exit(1)

def root_props(blob):
    hdr = struct.unpack(">10I", blob[:40])
    off_struct, off_strings = hdr[2], hdr[3]
    size_strings, size_struct = hdr[8], hdr[9]
    strs = blob[off_strings:off_strings+size_strings]
    def s(o):
        e = strs.index(b"\x00", o); return strs[o:e].decode("latin-1")
    p, depth, props, end = off_struct, 0, {}, off_struct + size_struct
    while p + 4 <= end:
        tok, = struct.unpack(">I", blob[p:p+4]); p += 4
        if tok == 1:
            e = blob.index(b"\x00", p); p = (e+1+3) & ~3; depth += 1
        elif tok == 2:
            depth -= 1
            if depth < 0: break
        elif tok == 3:
            ln, no = struct.unpack(">II", blob[p:p+8]); p += 8
            val = blob[p:p+ln]; p = (p+ln+3) & ~3
            if depth == 1: props[s(no)] = val
        elif tok == 4: pass
        elif tok == 9: break
        else: break
    return props

def u32s(v, n):
    if len(v) < 4*n: return None
    return struct.unpack(">%dI" % n, v[:4*n])

ok = True
for i in range(cnt):
    o = eoff + i*esz
    dsz, doff = struct.unpack(">II", buf[o:o+8])
    eid, rev = struct.unpack(">II", buf[o+8:o+16])
    blob = buf[doff:doff+dsz]
    if len(blob) < 40 or struct.unpack(">I", blob[:4])[0] != 0xD00DFEED:
        print("FAIL: entry %d payload is not an FDT" % i); ok = False; continue
    pr = root_props(blob)
    msm = u32s(pr.get("qcom,msm-id", b""), 2)
    bid = u32s(pr.get("qcom,board-id", b""), 2)
    model = pr.get("model", b"").rstrip(b"\x00").decode("latin-1", "replace")
    print("      entry %d: %d B id=%d rev=%d msm-id=%s board-id=%s %s"
          % (i, dsz, eid, rev,
             "/".join("0x%x" % x for x in msm) if msm else "?",
             "/".join("0x%x" % x for x in bid) if bid else "?",
             model))
    if not (msm and msm[0] == 394):
        print("FAIL: entry %d has no trinket msm-id (394)" % i); ok = False
    if not (bid and bid[0] == 34):
        print("FAIL: entry %d board-id is not 34 (ginkgo/willow)" % i); ok = False
sys.exit(0 if ok else 1)
PY
  if [ $? -eq 0 ]; then
    ok "dtbo.img valid (trinket msm-id 394, board-id 34)"
  else
    bad "dtbo.img check failed (see above)"
  fi
fi

echo
echo "=============================================================="
echo " Gate 3: vermagic (kernel vs every .ko)"
echo "=============================================================="
if [ -f "$RELEASE_FILE" ]; then
  REL="$(cat "$RELEASE_FILE")"
  info "UTS_RELEASE = $REL"
  KOS=$(find "$OUT" -name '*.ko' | sort)
  NKO=$(printf '%s\n' "$KOS" | grep -c . || true)
  info "modules built: $NKO"
  mismatch=0
  for ko in $KOS; do
    v=$(strings "$ko" | grep -m1 '^vermagic=' | cut -d= -f2- | awk '{print $1}')
    if [ "$v" != "$REL" ]; then
      bad "$(basename "$ko"): vermagic='$v' != '$REL'"
      mismatch=1
    fi
  done
  [ "$mismatch" -eq 0 ] && ok "all $NKO modules match UTS_RELEASE $REL"

  for want in 88XXau 8188eu; do
    if printf '%s\n' "$KOS" | grep -q "/$want\.ko$"; then
      ok "$want.ko present ($(strings $(printf '%s\n' "$KOS" | grep "/$want\.ko$") | grep -m1 '^vermagic=' | cut -d= -f2-))"
    else
      bad "$want.ko not built"
    fi
  done
else
  bad "skipped: kernel.release missing"
fi

echo
echo "=============================================================="
echo " Info: built-in wireless drivers in vmlinux"
echo "=============================================================="
if [ -f "$OUT/vmlinux" ]; then
  for sym in mt7601u_driver mt76x0_driver mt76x2u_driver rt2800usb_driver ath9k_hif_usb_driver rtl8192cu_driver rtl8xxxu_driver; do
    if nm "$OUT/vmlinux" 2>/dev/null | grep -qw "$sym"; then
      ok "built-in: $sym"
    else
      bad "not built-in: $sym"
    fi
  done
fi

echo
echo "=============================================================="
echo " Gate 4: USB gadget arsenal (configfs functions)"
echo "=============================================================="
CFG_FILE="$OUT/.config"
if [ -f "$CFG_FILE" ]; then
  for s in USB_CONFIGFS USB_CONFIGFS_MASS_STORAGE USB_CONFIGFS_RNDIS USB_CONFIGFS_ECM \
           USB_CONFIGFS_ECM_SUBSET USB_CONFIGFS_SERIAL USB_CONFIGFS_ACM CONFIGFS_FS; do
    if grep -qx "CONFIG_$s=y" "$CFG_FILE"; then
      ok "config: CONFIG_$s=y"
    else
      bad "config: CONFIG_$s is not =y"
    fi
  done
else
  bad "skipped: $CFG_FILE missing"
fi

for o in usb_f_mass_storage.o usb_f_rndis.o usb_f_ecm.o usb_f_ecm_subset.o \
         usb_f_acm.o usb_f_serial.o usb_f_hid.o; do
  if [ -f "$OUT/drivers/usb/gadget/function/$o" ]; then
    ok "object: $o"
  else
    bad "object missing: $o"
  fi
done

if [ -f "$OUT/vmlinux" ]; then
  for sym in fsg_bind rndis_bind ecm_bind geth_bind acm_bind gser_bind hidg_bind; do
    if nm "$OUT/vmlinux" 2>/dev/null | grep -qw "$sym"; then
      ok "built-in: $sym"
    else
      bad "not built-in: $sym"
    fi
  done
fi

echo
echo "=============================================================="
echo " Gate 5: qcacld monitor mode (wlan.ko module)"
echo "=============================================================="
QCA_CFG="$OUT/.config"
if [ -f "$QCA_CFG" ]; then
  if grep -qx 'CONFIG_QCA_CLD_WLAN=m' "$QCA_CFG"; then
    ok "config: CONFIG_QCA_CLD_WLAN=m"
  elif grep -qx 'CONFIG_QCA_CLD_WLAN=y' "$QCA_CFG"; then
    info "config: CONFIG_QCA_CLD_WLAN=y (built-in; monitor works, injection does not)"
  else
    bad "config: CONFIG_QCA_CLD_WLAN not enabled"
  fi
  if grep -qx 'CONFIG_FEATURE_MONITOR_MODE_SUPPORT=y' "$QCA_CFG"; then
    ok "config: FEATURE_MONITOR_MODE_SUPPORT (profile default)"
  fi
else
  bad "skipped: $QCA_CFG missing"
fi

WLAN_KO="$OUT/drivers/staging/qcacld-3.0/wlan.ko"
if [ -f "$WLAN_KO" ]; then
  ok "module: wlan.ko ($(stat -c%s "$WLAN_KO") bytes)"

  if nm "$WLAN_KO" 2>/dev/null | grep -qw 'wma_inject_frame_via_vdev'; then
    ok "module: wma_inject_frame_via_vdev defined (injection patch applied)"
  else
    bad "module: wma_inject_frame_via_vdev MISSING (injection patch not applied)"
  fi

  if nm -u "$WLAN_KO" 2>/dev/null | grep -qw 'wma_inject_frame_via_vdev'; then
    bad "module: wma_inject_frame_via_vdev is UNDEFINED"
  fi

  if strings "$WLAN_KO" 2>/dev/null | grep -q 'Monitor mode not supported'; then
    bad "module: monitor support compiled OUT (#else branch present)"
  else
    ok "module: monitor mode compiled in"
  fi

  VM_KO=$(modinfo "$WLAN_KO" 2>/dev/null | awk '/^vermagic:/{print $2}')
  UTS=$(cat "$OUT/include/generated/utsrelease.h" 2>/dev/null | sed 's/.*"\(.*\)".*/\1/')
  if [ -n "$VM_KO" ] && [ "$VM_KO" = "$UTS" ]; then
    ok "module: vermagic matches kernel ($UTS)"
  else
    bad "module: vermagic mismatch (ko=$VM_KO kernel=$UTS)"
  fi
else
  info "module: no wlan.ko (driver built-in)"
fi

if [ -f "$OUT/vmlinux" ]; then
  if nm "$OUT/vmlinux" 2>/dev/null | grep -qw 'hdd_open_adapter'; then
    info "vmlinux: qcacld symbols present (built-in)"
  else
    ok "vmlinux: qcacld absent, driver lives in wlan.ko"
  fi
fi

echo
echo "=============================================================="
echo " Gate 6: KernelSU hook mode"
echo "=============================================================="
KSU_CFG="$OUT/.config"
if [ -f "$KSU_CFG" ]; then
  if grep -qx 'CONFIG_KSU_NEXT=y' "$KSU_CFG"; then
    ok "config: CONFIG_KSU_NEXT=y"

    if grep -qx 'CONFIG_KSU_MANUAL_HOOK=y' "$KSU_CFG"; then
      ok "config: CONFIG_KSU_MANUAL_HOOK=y (manual hook)"
      if grep -q 'ksu_handle_sys_reboot' "$K/kernel/reboot.c" 2>/dev/null; then
        ok "manual hook: ksu_handle_sys_reboot present in kernel/reboot.c"
      else
        bad "manual hook: ksu_handle_sys_reboot MISSING -> hook will not activate"
      fi
      for site in "kernel/sys.c:ksu_handle_setresuid" \
                  "fs/exec.c:ksu_handle_execveat" \
                  "fs/open.c:ksu_handle_faccessat" \
                  "fs/stat.c:ksu_handle_stat" \
                  "fs/read_write.c:ksu_handle_sys_read"; do
        f="${site%%:*}"; fn="${site##*:}"
        if grep -q "$fn" "$K/$f" 2>/dev/null; then
          ok "manual hook site: $fn ($f)"
        else
          bad "manual hook site missing: $fn ($f)"
        fi
      done
    elif grep -qx 'CONFIG_KSU_KPROBES_HOOK=y' "$KSU_CFG"; then
      info "config: CONFIG_KSU_KPROBES_HOOK=y (kprobes; upstream says not for <5.10)"
    else
      bad "config: no KernelSU hook mode selected"
    fi

    susfs=$(grep -c '^CONFIG_KSU_SUSFS.*=y' "$KSU_CFG" 2>/dev/null || echo 0)
    if [ "$susfs" -ge 10 ]; then
      ok "config: SUSFS enabled ($susfs symbols)"
    else
      bad "config: SUSFS symbols too few ($susfs)"
    fi
  else
    info "config: KernelSU Next not enabled (NoKSU variant)"
  fi
else
  bad "skipped: $KSU_CFG missing"
fi

if [ -f "$OUT/vmlinux" ]; then
  if grep -qx 'CONFIG_KSU_NEXT=y' "$KSU_CFG" 2>/dev/null; then
    for sym in ksu_handle_sys_reboot ksu_handle_execveat ksu_handle_setresuid; do
      if nm "$OUT/vmlinux" 2>/dev/null | grep -qw "$sym"; then
        ok "built-in: $sym"
      else
        bad "not built-in: $sym"
      fi
    done
    if nm "$OUT/vmlinux" 2>/dev/null | grep -qw 'susfs_init'; then
      ok "built-in: susfs_init"
    else
      bad "not built-in: susfs_init"
    fi
  fi
fi

echo
echo "=============================================================="
echo " Gate 7: Docker config + injection queue"
echo "=============================================================="
DOCKER_CFG="$OUT/.config"
if [ -f "$DOCKER_CFG" ]; then
  for sym in USER_NS PID_NS IPC_NS OVERLAY_FS VETH IP_VS SECURITY_APPARMOR \
             CGROUP_PIDS POSIX_MQUEUE MACVLAN IPVLAN VXLAN; do
    if grep -qx "CONFIG_$sym=y" "$DOCKER_CFG"; then
      ok "docker: CONFIG_$sym=y"
    else
      bad "docker: CONFIG_$sym is not =y"
    fi
  done
  if grep -qx 'CONFIG_DEFAULT_SECURITY_SELINUX=y' "$DOCKER_CFG"; then
    ok "docker: SELinux remains the default LSM"
  fi
else
  bad "skipped: $DOCKER_CFG missing"
fi

INJ_OBJ="$OUT/drivers/staging/qcacld-3.0/core/wma/src/wma_frame_inject.o"
if [ -f "$INJ_OBJ" ]; then
  ok "inject: wma_frame_inject.o built ($(stat -c%s "$INJ_OBJ") bytes)"
  for sym in wma_inject_frame_via_vdev wma_inject_get_stats \
             wma_inject_reset_stats wma_inject_flush; do
    if nm "$INJ_OBJ" 2>/dev/null | grep -qw "$sym"; then
      ok "inject: $sym defined"
    else
      bad "inject: $sym MISSING"
    fi
  done
  # The pool-leaking direct WMI call must be gone from the inject object.
  if nm -u "$INJ_OBJ" 2>/dev/null | grep -qw 'wmi_mgmt_unified_cmd_send'; then
    bad "inject: still calls wmi_mgmt_unified_cmd_send directly (desc_id leak)"
  else
    ok "inject: no direct wmi_mgmt_unified_cmd_send call"
  fi
  if nm -u "$INJ_OBJ" 2>/dev/null | grep -qw 'wlan_mgmt_txrx_mgmt_frame_tx'; then
    ok "inject: routes through wlan_mgmt_txrx_mgmt_frame_tx (pool-allocated desc_id)"
  else
    bad "inject: does not use wlan_mgmt_txrx_mgmt_frame_tx"
  fi

  # SEC-01: the worker must be torn down on module unload.
  if nm "$INJ_OBJ" 2>/dev/null | grep -qw 'wma_inject_deinit'; then
    ok "inject: wma_inject_deinit defined"
  else
    bad "inject: wma_inject_deinit MISSING (workqueue UAF on rmmod)"
  fi

  WMA_MAIN_OBJ="$OUT/drivers/staging/qcacld-3.0/core/wma/src/wma_main.o"
  if [ -f "$WMA_MAIN_OBJ" ]; then
    if nm -u "$WMA_MAIN_OBJ" 2>/dev/null | grep -qw 'wma_inject_deinit'; then
      ok "inject: wma_close() calls wma_inject_deinit"
    else
      bad "inject: wma_close() does NOT call wma_inject_deinit"
    fi
  fi

  # SEC-07: the worker must hold objmgr references on psoc/pdev.
  for sym in wlan_objmgr_psoc_try_get_ref wlan_objmgr_pdev_try_get_ref \
             wlan_objmgr_psoc_release_ref wlan_objmgr_pdev_release_ref; do
    if nm -u "$INJ_OBJ" 2>/dev/null | grep -qw "$sym"; then
      ok "SEC-07: $sym used"
    else
      bad "SEC-07: $sym missing (psoc/pdev not ref-protected)"
    fi
  done

  # SEC-03: init must happen in process context (wma_start) and be atomic.
  if nm "$INJ_OBJ" 2>/dev/null | grep -qw 'wma_inject_start'; then
    ok "SEC-03: wma_inject_start defined"
  else
    bad "SEC-03: wma_inject_start missing"
  fi
  if [ -f "$WMA_MAIN_OBJ" ]; then
    if nm -u "$WMA_MAIN_OBJ" 2>/dev/null | grep -qw 'wma_inject_start'; then
      ok "SEC-03: wma_start() initialises the queue in process context"
    else
      bad "SEC-03: wma_start() does not call wma_inject_start"
    fi
  fi
  if grep -q 'g_inject_inited' "$K/drivers/staging/qcacld-3.0/core/wma/src/wma_frame_inject.c" 2>/dev/null; then
    bad "SEC-03: non-atomic g_inject_inited still present"
  else
    ok "SEC-03: state is atomic (g_inject_inited removed)"
  fi

  # SEC-08: no qdf_nbuf_free() on the qdf_nbuf_put_tail() failure path.
  if awk '/dst = qdf_nbuf_put_tail/,/return QDF_STATUS_E_NOMEM/' \
       "$K/drivers/staging/qcacld-3.0/core/wma/src/wma_frame_inject.c" \
       2>/dev/null | grep -q 'qdf_nbuf_free'; then
    bad "SEC-08: qdf_nbuf_free on put_tail failure (double free)"
  else
    ok "SEC-08: no double free on put_tail failure"
  fi

  # SEC-06: wma_close() is skipped entirely when needShutdown is set, so
  # cds_close() must tear the worker down unconditionally.
  CDS_OBJ="$OUT/drivers/staging/qcacld-3.0/core/cds/src/cds_api.o"
  if [ -f "$CDS_OBJ" ]; then
    if nm -u "$CDS_OBJ" 2>/dev/null | grep -qw 'wma_inject_deinit'; then
      ok "inject: cds_close() calls wma_inject_deinit (needShutdown path)"
    else
      bad "inject: cds_close() does NOT call wma_inject_deinit (SEC-06)"
    fi
  fi
else
  bad "inject: wma_frame_inject.o missing"
fi

echo
echo "=============================================================="
echo " Gate 8: ROM filesystems (EROFS / SquashFS)"
echo "=============================================================="
FS_CFG="$OUT/.config"
if [ -f "$FS_CFG" ]; then
  for sym in EROFS_FS EROFS_FS_XATTR EROFS_FS_POSIX_ACL EROFS_FS_SECURITY \
             EROFS_FS_ZIP SQUASHFS SQUASHFS_XATTR SQUASHFS_ZLIB; do
    if grep -qx "CONFIG_$sym=y" "$FS_CFG"; then
      ok "fs: CONFIG_$sym=y"
    else
      bad "fs: CONFIG_$sym is not =y (ROM image will not mount)"
    fi
  done
  # EROFS_FS_ZIP and SQUASHFS_ZLIB select these; check they really landed.
  for sym in LZ4_DECOMPRESS ZLIB_INFLATE; do
    if grep -qx "CONFIG_$sym=y" "$FS_CFG"; then
      ok "fs: CONFIG_$sym=y (decompressor)"
    else
      bad "fs: CONFIG_$sym is not =y (compressed images unreadable)"
    fi
  done
else
  bad "skipped: $FS_CFG missing"
fi

# Config symbols alone do not prove the code is linked in: check vmlinux.
if [ -f "$OUT/vmlinux" ]; then
  for fs in erofs squashfs; do
    n=$(nm "$OUT/vmlinux" 2>/dev/null | grep -cE " [Tt] ${fs}_")
    if [ "${n:-0}" -gt 0 ]; then
      ok "fs: $fs symbols in vmlinux ($n)"
    else
      bad "fs: no $fs symbols in vmlinux (option set but code absent)"
    fi
  done
  for name in erofs squashfs; do
    if strings "$OUT/vmlinux" 2>/dev/null | grep -qx "$name"; then
      ok "fs: '$name' filesystem name registered"
    else
      bad "fs: '$name' filesystem name not registered"
    fi
  done
fi

echo
echo "=============================================================="
if [ "$fail" -eq 0 ]; then
  echo " RESULT: ALL GATES PASSED"
else
  echo " RESULT: FAILED"
fi
echo "=============================================================="
exit "$fail"
