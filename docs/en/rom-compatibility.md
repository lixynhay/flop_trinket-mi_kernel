# ROM compatibility

The kernel is installed over the ROM's **stock `boot`** image. The `system` and
`vendor` partitions are not modified; `dtbo` is rewritten, and a systemless
module is installed into `/data` (see below). Compatibility therefore depends
on three things: which kernel features the userspace needs, whether the vendor
kernel modules match this kernel, and which filesystems the ROM uses.

**This is not "100 % works".** The build is blind: it has not been tested on
hardware. The wording below is "architecturally compatible" and "expected to
work", not a guarantee.

---

## What the ZIP actually does

The archive is built on AnyKernel3 and does three things:

```sh
# anykernel.sh
BLOCK=boot;            # A-only, no A/B slots
IS_SLOT_DEVICE=0;
dump_boot;             # unpack the ROM's boot image
write_boot;            # swap in kernel + DTB, repack
```

1. **Replaces the kernel and DTB inside `boot`.** The ramdisk is not patched:
   there are no edits to `init.rc`, `fstab` or anything else — the ROM's own
   ramdisk stays.
2. **Flashes `dtbo`.** `write_boot` calls `flash_generic dtbo`
   (`tools/ak3-core.sh:643`), and `dtbo.img` ships in the archive. The separate
   `dtbo` partition really is rewritten.
3. **Installs a systemless module into `/data`.** After writing boot, the
   archive mounts `/data` and copies `modules/` to
   `/data/adb/modules/flop_nethunter`, plus `service.sh` into
   `/data/adb/service.d` (`anykernel.sh:49-64`). That is how `wlan.ko`, the
   Realtek drivers and the scripts are delivered.

What does **not** happen:

- **No `fstab` is shipped.** Partitions and mount points come from the ROM.
- **`system` and `vendor` partitions are not modified.** Kernel modules in
  `vendor/lib/modules` stay the ones the ROM installed.
- **`vbmeta` is not patched.** `PATCH_VBMETA_FLAG=auto` means "leave it alone"
  unless the flag is set explicitly (`tools/ak3-core.sh:468-472`).

---

## Conditions for compatibility

This is the key section. If the conditions do not hold, the kernel will either
refuse the ROM's vendor modules or fail to mount its partitions.

### 1. Matching `vermagic`

A kernel module loads only if its `vermagic` matches the kernel. Our `wlan.ko`
is built with

```
vermagic=4.14.357 SMP preempt mod_unload modversions aarch64
```

If the ROM was built on a different kernel (say `4.14.190`), its modules in
`vendor/lib/modules` will report `version magic ... should be ...` and **will
not load**. Check in advance:

```sh
adb shell uname -r      # should be 4.14.357
```

### 2. Matching `CONFIG_MODVERSIONS`

Our kernel is built with `CONFIG_MODVERSIONS=y` and `CONFIG_MODULE_FORCE_LOAD`
is **off**. That has two consequences in `kernel/module.c`:

- a module built **without** `MODVERSIONS` has no `__versions` section
  (`versindex == 0`) → `try_to_force_load()` → without `FORCE_LOAD` it returns
  `-ENOEXEC` (`kernel/module.c:1297-1298, 1263-1271`) → **the module will not
  load**;
- a module with `MODVERSIONS` but built against a different tree gets
  `disagrees about version of symbol` (`kernel/module.c:1325-1328`) → **it will
  not load either**.

The stock `arch/arm64/configs/vendor/trinket-perf_defconfig:370` contains
`# CONFIG_MODVERSIONS is not set`. So if your ROM is built from that config
unmodified, its vendor modules will not match.

There is no way to read the ROM's kernel config from userspace. A practical
sign: if `dmesg` fills with `disagrees about version of symbol` or `no symbol
version for` after installing, this is the cause.

### 3. Filesystems

The ROM must use filesystems this kernel can mount: **ext4**, **F2FS**,
**EROFS** or **SquashFS**. All four are enabled from v14 on.

### 4. Dynamic partitions

Support is present; there is no extra condition:

| Requirement | Status | Evidence |
|---|---|---|
| `dm-linear` (slicing `super`) | present, built into `dm-mod` | `drivers/md/Makefile:6` — `dm-mod-y += ... dm-linear.o` unconditionally; `vmlinux` has `dm_linear_ctr`, `dm_linear_map` |
| `dm-verity` (the target itself) | present | `CONFIG_DM_VERITY=y`; `verity_ctr` in `vmlinux`; `dm-verity-target.o` and `dm-verity-fec.o` built |
| `dm-verity` for AVB hashtrees from `vbmeta` | **disabled** | `# CONFIG_DM_VERITY_AVB is not set`; `CONFIG_DM_ANDROID_VERITY` absent; no `dm-verity-avb.o` / `dm-android-verity.o` in the build |
| `dm-crypt` (`/data` encryption) | present | `CONFIG_DM_CRYPT=y` |

**A note on `CONFIG_DM_LINEAR`.** No such symbol exists in 4.14: `dm-linear`
is not a separate option but part of `dm-mod`. So `grep CONFIG_DM_LINEAR` finds
nothing, and that does not mean the support is missing. Check the built kernel
instead:

```sh
llvm-nm out/vmlinux | grep dm_linear_ctr
```

**A note on AVB.** Base `dm-verity` is there, but the targets that read a
hashtree from `vbmeta` (`DM_VERITY_AVB`, `DM_ANDROID_VERITY`) are off. ROMs
that verify integrity through `vbmeta` may fail to mount their partitions. That
is a separate limitation, not "AVB is supported".

---

## Android 10+ requirements

A modern userspace (lmkd, ZRAM, binder) uses specific options. All of them are
enabled in the final v13 config (`resolved.config`):

| Option | Value | Why |
|---|---|---|
| `CONFIG_PSI` | `y` | Pressure Stall Information; `lmkd` uses PSI as its primary pressure source (there is a `vmpressure` fallback when absent) |
| `CONFIG_MEMCG`, `CONFIG_MEMCG_SWAP` | `y` | per-cgroup memory accounting |
| `CONFIG_ANDROID_LOW_MEMORY_KILLER` | `y` | stock LMK |
| `CONFIG_ZRAM`, `CONFIG_ZSMALLOC` | `y` | zram for swap |
| `CONFIG_ZSWAP` | `y` | compressed swap |
| `CONFIG_ANDROID_BINDERFS` | `y` | `binderfs`; needed by ROMs that mount it (typically from Android 11) |
| `CONFIG_ANDROID_BINDER_DEVICES` | `"binder,hwbinder,vndbinder"` | all three binder domains |
| `CONFIG_SECURITY_SELINUX` | `y` | SELinux |
| `CONFIG_F2FS_FS` (+`XATTR`, `POSIX_ACL`, `SECURITY`) | `y` | `/data` on F2FS |
| `CONFIG_EXT4_FS` | `y` | `/system`, `/vendor` on ext4 |
| `CONFIG_OVERLAY_FS` | `y` | overlayfs |

The kernel version is `4.14.357` (`Makefile`, `kernel.release`). This is the
4.14 branch trinket (willow/ginkgo) ROMs are built on; the device never moved to
GKI or `vendor_boot`, so the boot image stays a single-section `boot`
(`BLOCK=boot`, `IS_SLOT_DEVICE=0`).

---

## Known limitations

- **EROFS and SquashFS were disabled before v14.** v13 had
  `# CONFIG_EROFS_FS is not set` and `# CONFIG_SQUASHFS is not set`, even though
  the sources are in the tree and the stock `trinket-perf_defconfig:5461`
  enables EROFS. A ROM with EROFS images could not mount them. From v14 on both
  are enabled (`CONFIG_EROFS_FS=y`, `CONFIG_SQUASHFS=y`); verify with
  `grep EROFS /proc/filesystems` on the device.
- **AVB targets are disabled** (see above).
- **Blind build.** The kernel has not run on hardware. Everything above is a
  static analysis of the configuration and symbols, not a test result.

---

## Why MIUI and HyperOS are not supported

Three independent reasons, and the first applies beyond MIUI:

1. **Our `CONFIG_MODVERSIONS=y` against a different config on the ROM.** Modules
   are CRC-checked per symbol, and a module without a `__versions` section does
   not load at all (`kernel/module.c:1297-1298`). The same limitation hits any
   ROM built without `MODVERSIONS` — see "Conditions for compatibility".
2. **MIUI-specific interfaces.** Part of the functionality (thermal, charging,
   performance) lives in vendor modules on MIUI and expects specific sysfs/procfs
   nodes of the stock kernel. The tree does have `CONFIG_MACH_XIAOMI=y` and the
   touch driver `CONFIG_TOUCHSCREEN_XIAOMI_C3J=y`, but that is not enough for
   the rest.
3. **AVB / dm-verity.** If the bootloader verifies integrity with MIUI keys,
   replacing the kernel changes the boot image hash and bootloops. On an
   unlocked bootloader verification is usually disabled, and then this point
   does not apply — but the first two remain.

MIUI ports and HyperOS inherit the same limitations.

---

## Compatibility table

| ROM | Status | Why |
|---|---|---|
| **AOSP 11-13** (dynamic partitions, super) | Architecturally compatible | `dm-linear`/`dm-verity`/`dm-crypt` present; PSI, memcg, zram, binderfs, F2FS/ext4/overlayfs enabled. Requires matching `vermagic` and `MODVERSIONS` |
| **AOSP 14-17** (dynamic partitions) | Architecturally compatible | same 4.14 kernel and same option set; same `vermagic`/`MODVERSIONS` conditions |
| **LineageOS, crDroid, PixelExperience, Project Infinity X** | Recommended (AOSP vendor) | usually built from a fork of the stock trinket tree, so `vermagic` and the module config match; verify with `uname -r` |
| **AOSP ROM on EROFS / SquashFS** | Architecturally compatible from v14 | `CONFIG_EROFS_FS=y`, `CONFIG_SQUASHFS=y` from v14; both were off in v13 |
| **ROM verifying AVB through `vbmeta`** | May fail to mount partitions | `DM_VERITY_AVB`/`DM_ANDROID_VERITY` are off |
| **MIUI / HyperOS and their ports** | Not supported (bootloop risk) | vendor module CRCs, MIUI-specific interfaces, AVB/dm-verity |

---

## How to check your ROM

Before installing:

```sh
# kernel version — must match 4.14.357
adb shell uname -r

# Android version
adb shell getprop ro.build.version.release

# is there a super partition (dynamic partitions)?
adb shell ls /dev/block/by-name | grep -i super

# which filesystems the current kernel knows
adb shell cat /proc/filesystems | grep -E 'erofs|f2fs|ext4'

# which vendor modules the ROM ships
adb shell ls /vendor/lib/modules
```

If `uname -r` is not `4.14.357`, the vendor modules most likely will not match.
If `erofs` is in the filesystem list, v14 supports it; v13 could not mount such
images.

After installing, if something is wrong:

```sh
adb shell dmesg | tail -100
```

Look for `disagrees about version of symbol`, `no symbol version for` (module
problem) or mount errors (filesystem problem).

---

## Summary

- **Expected to work:** AOSP ROMs 11-17 on trinket (willow/ginkgo), provided
  their kernel is `4.14.357` and their vendor modules are built with a matching
  config, on ext4/F2FS.
- **Not supported:** MIUI, HyperOS and their ports.
- **Needs a rebuild:** only ROMs verifying AVB through `vbmeta` (EROFS and
  SquashFS are supported from v14).

If your ROM does not boot, attach `dmesg` and the output of `uname -r`; they
show what was missing.
