# ROM compatibility

The kernel is installed over the ROM's **stock `boot`** and never touches
`system`, `vendor` or `data`. Compatibility therefore depends on two things:
which kernel features the Android userspace needs, and whether the vendor
kernel modules match what was built here.

**This is not "100 % works".** The build is blind: it has not been tested on
hardware. The wording below is "architecturally compatible" and "expected to
work", not a guarantee.

---

## What the ZIP actually replaces

The archive is built on AnyKernel3 and does exactly two things:

```sh
# anykernel.sh
BLOCK=boot;            # A-only, no A/B slots
IS_SLOT_DEVICE=0;
dump_boot;             # unpack the ROM's boot image
write_boot;            # swap in kernel + DTB, repack
```

- **The ramdisk is not patched.** `dump_boot`/`write_boot` run without touching
  `init.rc`, `fstab` or anything else: the ROM's own ramdisk stays, only the
  kernel and DTB are replaced.
- **No `fstab` is shipped.** Partitions and mount points come from the ROM, not
  from the kernel.
- **`vendor` is untouched.** Kernel modules in `vendor/lib/modules` stay the
  ones the ROM installed.
- **`vbmeta` is not patched.** `PATCH_VBMETA_FLAG=auto` in AnyKernel3 means
  "leave it alone" unless the flag is set explicitly
  (`tools/ak3-core.sh:468-472`).

The important consequence: in the boot chain the kernel **does not impose**
either AOSP or MIUI semantics. It inherits the ROM's userspace. Incompatibility
comes from specific kernel features and modules, not from the archive being
"AOSP-oriented".

---

## Dynamic partitions (super)

Since Android 11, `system`/`vendor`/`product` often live inside a `super`
partition mapped through device-mapper. The kernel needs three things for that:

| Requirement | Status | Evidence |
|---|---|---|
| `dm-linear` (slicing `super` into logical partitions) | present, built into `dm-mod` | `drivers/md/Makefile:6` — `dm-mod-y += ... dm-linear.o` unconditionally; `vmlinux` has `dm_linear_ctr`, `dm_linear_map` |
| `dm-verity` + Android AVB | present | `CONFIG_DM_VERITY=y`; `dm-verity-avb.o` and `dm-android-verity.o` are built, symbol `verity_ctr` |
| `dm-crypt` (`/data` encryption) | present | `CONFIG_DM_CRYPT=y` |

**A note on `CONFIG_DM_LINEAR`.** No such symbol exists in 4.14 — `dm-linear`
is not a separate option but part of `dm-mod`. So `grep CONFIG_DM_LINEAR` finds
nothing, and that does not mean the support is missing. Check the built kernel
instead:

```sh
llvm-nm out/vmlinux | grep dm_linear_ctr
```

The layout itself (`super`, logical partition sizes) comes from the ROM's
partition table, not from the kernel, so it neither lives here nor needs to.

---

## Android 10+ requirements

A modern userspace (lmkd, ZRAM, binder) needs specific options. All of them are
enabled in the final v13 config (`resolved.config`):

| Option | Value | Why |
|---|---|---|
| `CONFIG_PSI` | `y` | Pressure Stall Information — required by `lmkd` on Android 10+ |
| `CONFIG_MEMCG`, `CONFIG_MEMCG_SWAP` | `y` | per-cgroup memory accounting |
| `CONFIG_ANDROID_LOW_MEMORY_KILLER` | `y` | stock LMK |
| `CONFIG_ZRAM`, `CONFIG_ZSMALLOC` | `y` | zram for swap |
| `CONFIG_ZSWAP` | `y` | compressed swap |
| `CONFIG_ANDROID_BINDERFS` | `y` | `binderfs`, required from Android 11 on |
| `CONFIG_ANDROID_BINDER_DEVICES` | `"binder,hwbinder,vndbinder"` | all three binder domains |
| `CONFIG_SECURITY_SELINUX` | `y` | SELinux |
| `CONFIG_F2FS_FS` (+`XATTR`, `POSIX_ACL`, `SECURITY`) | `y` | `/data` on F2FS |
| `CONFIG_EXT4_FS` | `y` | `/system`, `/vendor` on ext4 |
| `CONFIG_OVERLAY_FS` | `y` | overlayfs |

The kernel version is `4.14.357`, which is exactly the branch every trinket
(willow/ginkgo) ROM is built on, Android 13-17 included: the device never moved
to GKI or `vendor_boot`, so a "newer" kernel is not required.

---

## Known limitations

Honest about what may break a specific ROM:

- **EROFS is not enabled.** `# CONFIG_EROFS_FS is not set`, even though the
  sources are in `fs/erofs` and the stock `trinket-perf_defconfig:5461` enables
  it. If a ROM uses EROFS images for `system`/`vendor`, the kernel **cannot
  mount them** and will bootloop. Fixable by enabling the option in a future
  build; tell us if your ROM is on EROFS.
- **SquashFS is not enabled** (`# CONFIG_SQUASHFS is not set`). Rarely needed,
  but some `system` images use it.
- **Blind build.** The kernel has not run on hardware. Everything above is a
  static analysis of the configuration and symbols, not a test result.

---

## Why MIUI and HyperOS are not supported

This is an architectural conclusion, not "we did not try". Three independent
reasons:

1. **`CONFIG_MODVERSIONS=y`.** Kernel modules are CRC-checked per symbol. The
   modules in MIUI's `vendor/lib/modules` were built against the stock MIUI
   kernel with a different config. Their CRCs will not match this kernel and
   they will refuse to load (`disagrees about version of symbol`). In an AOSP
   ROM those same modules are built from the same tree as the kernel, so they
   match.
2. **MIUI-specific interfaces.** Part of the functionality (thermal, charging,
   performance) lives in vendor modules on MIUI and expects specific sysfs/procfs
   nodes of the stock kernel. The tree does have `CONFIG_MACH_XIAOMI=y` and the
   touch driver `CONFIG_TOUCHSCREEN_XIAOMI_C3J=y`, but that is not enough for
   the rest.
3. **AVB / dm-verity.** The MIUI system is integrity-protected with MIUI keys.
   Replacing the kernel changes the boot image hash; without disabling
   verification that is a bootloop, and disabling it is no longer a "supported"
   configuration.

MIUI ports and HyperOS inherit the same limitations.

---

## Compatibility table

| ROM | Status | Why |
|---|---|---|
| **AOSP 11-13** (dynamic partitions, super) | Architecturally compatible | `dm-linear`/`dm-verity`/`dm-crypt` present; PSI, memcg, zram, binderfs enabled |
| **AOSP 14-17** (dynamic partitions) | Architecturally compatible | same 4.14 kernel, same option set; the device uses neither GKI nor `vendor_boot` |
| **LineageOS, crDroid, PixelExperience, Project Infinity X** | Recommended (AOSP vendor) | built from the same trinket tree, vendor modules match the kernel |
| **AOSP ROM on EROFS** | Will not work without a rebuild | `CONFIG_EROFS_FS` is off — see "Known limitations" |
| **MIUI / HyperOS and their ports** | Not supported (bootloop risk) | vendor module CRCs, MIUI-specific interfaces, AVB/dm-verity |

---

## How to check your ROM

Before installing:

```sh
# Android version
adb shell getprop ro.build.version.release

# is there a super partition (dynamic partitions)?
adb shell ls /dev/block/by-name | grep -i super

# which filesystems the current kernel knows — compare with ours
adb shell cat /proc/filesystems | grep -E 'erofs|f2fs|ext4'

# which vendor modules the ROM ships
adb shell ls /vendor/lib/modules
```

If `erofs` is in that list and the ROM's images are EROFS, this build will not
work.

After installing, if something is wrong, grab the boot log:

```sh
adb shell dmesg | tail -100
```

---

## Summary

- **Expected to work:** AOSP ROMs 11-17 on trinket (willow/ginkgo) with the
  vendor from the same ROM, on ext4/F2FS.
- **Not supported:** MIUI, HyperOS and their ports.
- **Needs a rebuild:** ROMs using EROFS or SquashFS.

If your ROM does not boot, attach `dmesg` and the output of
`getprop ro.build.version.release`; they show what was missing.
