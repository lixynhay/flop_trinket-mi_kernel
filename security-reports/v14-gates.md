# v14 gate report

**Дата:** 2026-12-08
**Commit:** `98ceba58f` (сборка), документация — `d8dde567b`
**Ядро:** Linux 4.14.357 (trinket / willow / ginkgo)
**Сборка:** blind build, на устройстве не проверялась

## Сводка

| Вариант | PASS | FAIL | Время | Результат |
|---|---|---|---|---|
| KSU | 101 | 0 | 400 s | ALL GATES PASSED |
| NoKSU | 88 | 0 | 429 s | ALL GATES PASSED |

Gate 8 добавлен в v14: до него было 87 и 74 проверки, Gate 8 добавляет 14.

## Артефакты

| Файл | Размер | sha256 |
|---|---|---|
| `FlopKernel_NetHunter_willow_v14_KSU.zip` | 25272857 B | `9ef6e0c34897450a108b8600219c7fafe234c9631e570c3e5ddedabb63623033` |
| `FlopKernel_NetHunter_willow_v14_NoKSU.zip` | 25212059 B | `6d402b76901036ddda494831f742cd261329006ae4401f180beeed14cb03185b` |
| `Image.gz-dtb` (ksu) | 17621926 B | `6192daa78df697a2bb4dfdbbfedbaaa8d62d722f0fe932b9306fb895012cbb74` |
| `Image.gz-dtb` (noksu) | 17560397 B | `25b49e9f38a9795dae83cdee48eaf3351400aa2641e60e3ee1c4ed7828c62476` |

## Gate 8: файловые системы

Добавлен в v14 вместе с EROFS/SquashFS. Проверяет не только конфиг, но и
собранное ядро:

```
  PASS: fs: CONFIG_EROFS_FS=y
  PASS: fs: CONFIG_EROFS_FS_XATTR=y
  PASS: fs: CONFIG_EROFS_FS_POSIX_ACL=y
  PASS: fs: CONFIG_EROFS_FS_SECURITY=y
  PASS: fs: CONFIG_EROFS_FS_ZIP=y
  PASS: fs: CONFIG_SQUASHFS=y
  PASS: fs: CONFIG_SQUASHFS_XATTR=y
  PASS: fs: CONFIG_SQUASHFS_ZLIB=y
  PASS: fs: CONFIG_LZ4_DECOMPRESS=y (decompressor)
  PASS: fs: CONFIG_ZLIB_INFLATE=y (decompressor)
  PASS: fs: erofs symbols in vmlinux (55)
  PASS: fs: squashfs symbols in vmlinux (47)
  PASS: fs: 'erofs' filesystem name registered
  PASS: fs: 'squashfs' filesystem name registered
```

## Гейты KSU

```
PASS: Image.gz-dtb (17621926 bytes)
PASS: vmlinux (51073704 bytes)
PASS: kernel.release = 4.14.357
PASS: DTB payload valid (trinket msm-id present, base has __symbols__)
PASS: dtbo.img valid (trinket msm-id 394, board-id 34)
PASS: all 17 modules match UTS_RELEASE 4.14.357
PASS: 88XXau.ko present (4.14.357 SMP preempt mod_unload modversions aarch64)
PASS: 8188eu.ko present (4.14.357 SMP preempt mod_unload modversions aarch64)
PASS: built-in: mt7601u_driver
PASS: built-in: mt76x0_driver
PASS: built-in: mt76x2u_driver
PASS: built-in: rt2800usb_driver
PASS: built-in: ath9k_hif_usb_driver
PASS: built-in: rtl8192cu_driver
PASS: built-in: rtl8xxxu_driver
PASS: config: CONFIG_USB_CONFIGFS=y
PASS: config: CONFIG_USB_CONFIGFS_MASS_STORAGE=y
PASS: config: CONFIG_USB_CONFIGFS_RNDIS=y
PASS: config: CONFIG_USB_CONFIGFS_ECM=y
PASS: config: CONFIG_USB_CONFIGFS_ECM_SUBSET=y
PASS: config: CONFIG_USB_CONFIGFS_SERIAL=y
PASS: config: CONFIG_USB_CONFIGFS_ACM=y
PASS: config: CONFIG_CONFIGFS_FS=y
PASS: object: usb_f_mass_storage.o
PASS: object: usb_f_rndis.o
PASS: object: usb_f_ecm.o
PASS: object: usb_f_ecm_subset.o
PASS: object: usb_f_acm.o
PASS: object: usb_f_serial.o
PASS: object: usb_f_hid.o
PASS: built-in: fsg_bind
PASS: built-in: rndis_bind
PASS: built-in: ecm_bind
PASS: built-in: geth_bind
PASS: built-in: acm_bind
PASS: built-in: gser_bind
PASS: built-in: hidg_bind
PASS: config: CONFIG_QCA_CLD_WLAN=m
PASS: module: wlan.ko (5854600 bytes)
PASS: module: wma_inject_frame_via_vdev defined (injection patch applied)
PASS: module: monitor mode compiled in
PASS: module: vermagic matches kernel (4.14.357)
PASS: vmlinux: qcacld absent, driver lives in wlan.ko
PASS: config: CONFIG_KSU_NEXT=y
PASS: config: CONFIG_KSU_MANUAL_HOOK=y (manual hook)
PASS: manual hook: ksu_handle_sys_reboot present in kernel/reboot.c
PASS: manual hook site: ksu_handle_setresuid (kernel/sys.c)
PASS: manual hook site: ksu_handle_execveat (fs/exec.c)
PASS: manual hook site: ksu_handle_faccessat (fs/open.c)
PASS: manual hook site: ksu_handle_stat (fs/stat.c)
PASS: manual hook site: ksu_handle_sys_read (fs/read_write.c)
PASS: config: SUSFS enabled (12 symbols)
PASS: built-in: ksu_handle_sys_reboot
PASS: built-in: ksu_handle_execveat
PASS: built-in: ksu_handle_setresuid
PASS: built-in: susfs_init
PASS: docker: CONFIG_USER_NS=y
PASS: docker: CONFIG_PID_NS=y
PASS: docker: CONFIG_IPC_NS=y
PASS: docker: CONFIG_OVERLAY_FS=y
PASS: docker: CONFIG_VETH=y
PASS: docker: CONFIG_IP_VS=y
PASS: docker: CONFIG_SECURITY_APPARMOR=y
PASS: docker: CONFIG_CGROUP_PIDS=y
PASS: docker: CONFIG_POSIX_MQUEUE=y
PASS: docker: CONFIG_MACVLAN=y
PASS: docker: CONFIG_IPVLAN=y
PASS: docker: CONFIG_VXLAN=y
PASS: docker: SELinux remains the default LSM
PASS: inject: wma_frame_inject.o built (19952 bytes)
PASS: inject: wma_inject_frame_via_vdev defined
PASS: inject: wma_inject_get_stats defined
PASS: inject: wma_inject_reset_stats defined
PASS: inject: wma_inject_flush defined
PASS: inject: no direct wmi_mgmt_unified_cmd_send call
PASS: inject: routes through wlan_mgmt_txrx_mgmt_frame_tx (pool-allocated desc_id)
PASS: inject: wma_inject_deinit defined
PASS: inject: wma_close() calls wma_inject_deinit
PASS: SEC-07: wlan_objmgr_psoc_try_get_ref used
PASS: SEC-07: wlan_objmgr_pdev_try_get_ref used
PASS: SEC-07: wlan_objmgr_psoc_release_ref used
PASS: SEC-07: wlan_objmgr_pdev_release_ref used
PASS: SEC-03: wma_inject_start defined
PASS: SEC-03: wma_start() initialises the queue in process context
PASS: SEC-03: state is atomic (g_inject_inited removed)
PASS: SEC-08: no double free on put_tail failure
PASS: inject: cds_close() calls wma_inject_deinit (needShutdown path)
PASS: fs: CONFIG_EROFS_FS=y
PASS: fs: CONFIG_EROFS_FS_XATTR=y
PASS: fs: CONFIG_EROFS_FS_POSIX_ACL=y
PASS: fs: CONFIG_EROFS_FS_SECURITY=y
PASS: fs: CONFIG_EROFS_FS_ZIP=y
PASS: fs: CONFIG_SQUASHFS=y
PASS: fs: CONFIG_SQUASHFS_XATTR=y
PASS: fs: CONFIG_SQUASHFS_ZLIB=y
PASS: fs: CONFIG_LZ4_DECOMPRESS=y (decompressor)
PASS: fs: CONFIG_ZLIB_INFLATE=y (decompressor)
PASS: fs: erofs symbols in vmlinux (55)
PASS: fs: squashfs symbols in vmlinux (47)
PASS: fs: 'erofs' filesystem name registered
PASS: fs: 'squashfs' filesystem name registered
```

## Гейты NoKSU

```
PASS: Image.gz-dtb (17560397 bytes)
PASS: vmlinux (50844960 bytes)
PASS: kernel.release = 4.14.357
PASS: DTB payload valid (trinket msm-id present, base has __symbols__)
PASS: dtbo.img valid (trinket msm-id 394, board-id 34)
PASS: all 17 modules match UTS_RELEASE 4.14.357
PASS: 88XXau.ko present (4.14.357 SMP preempt mod_unload modversions aarch64)
PASS: 8188eu.ko present (4.14.357 SMP preempt mod_unload modversions aarch64)
PASS: built-in: mt7601u_driver
PASS: built-in: mt76x0_driver
PASS: built-in: mt76x2u_driver
PASS: built-in: rt2800usb_driver
PASS: built-in: ath9k_hif_usb_driver
PASS: built-in: rtl8192cu_driver
PASS: built-in: rtl8xxxu_driver
PASS: config: CONFIG_USB_CONFIGFS=y
PASS: config: CONFIG_USB_CONFIGFS_MASS_STORAGE=y
PASS: config: CONFIG_USB_CONFIGFS_RNDIS=y
PASS: config: CONFIG_USB_CONFIGFS_ECM=y
PASS: config: CONFIG_USB_CONFIGFS_ECM_SUBSET=y
PASS: config: CONFIG_USB_CONFIGFS_SERIAL=y
PASS: config: CONFIG_USB_CONFIGFS_ACM=y
PASS: config: CONFIG_CONFIGFS_FS=y
PASS: object: usb_f_mass_storage.o
PASS: object: usb_f_rndis.o
PASS: object: usb_f_ecm.o
PASS: object: usb_f_ecm_subset.o
PASS: object: usb_f_acm.o
PASS: object: usb_f_serial.o
PASS: object: usb_f_hid.o
PASS: built-in: fsg_bind
PASS: built-in: rndis_bind
PASS: built-in: ecm_bind
PASS: built-in: geth_bind
PASS: built-in: acm_bind
PASS: built-in: gser_bind
PASS: built-in: hidg_bind
PASS: config: CONFIG_QCA_CLD_WLAN=m
PASS: module: wlan.ko (5854600 bytes)
PASS: module: wma_inject_frame_via_vdev defined (injection patch applied)
PASS: module: monitor mode compiled in
PASS: module: vermagic matches kernel (4.14.357)
PASS: vmlinux: qcacld absent, driver lives in wlan.ko
PASS: docker: CONFIG_USER_NS=y
PASS: docker: CONFIG_PID_NS=y
PASS: docker: CONFIG_IPC_NS=y
PASS: docker: CONFIG_OVERLAY_FS=y
PASS: docker: CONFIG_VETH=y
PASS: docker: CONFIG_IP_VS=y
PASS: docker: CONFIG_SECURITY_APPARMOR=y
PASS: docker: CONFIG_CGROUP_PIDS=y
PASS: docker: CONFIG_POSIX_MQUEUE=y
PASS: docker: CONFIG_MACVLAN=y
PASS: docker: CONFIG_IPVLAN=y
PASS: docker: CONFIG_VXLAN=y
PASS: docker: SELinux remains the default LSM
PASS: inject: wma_frame_inject.o built (19952 bytes)
PASS: inject: wma_inject_frame_via_vdev defined
PASS: inject: wma_inject_get_stats defined
PASS: inject: wma_inject_reset_stats defined
PASS: inject: wma_inject_flush defined
PASS: inject: no direct wmi_mgmt_unified_cmd_send call
PASS: inject: routes through wlan_mgmt_txrx_mgmt_frame_tx (pool-allocated desc_id)
PASS: inject: wma_inject_deinit defined
PASS: inject: wma_close() calls wma_inject_deinit
PASS: SEC-07: wlan_objmgr_psoc_try_get_ref used
PASS: SEC-07: wlan_objmgr_pdev_try_get_ref used
PASS: SEC-07: wlan_objmgr_psoc_release_ref used
PASS: SEC-07: wlan_objmgr_pdev_release_ref used
PASS: SEC-03: wma_inject_start defined
PASS: SEC-03: wma_start() initialises the queue in process context
PASS: SEC-03: state is atomic (g_inject_inited removed)
PASS: SEC-08: no double free on put_tail failure
PASS: inject: cds_close() calls wma_inject_deinit (needShutdown path)
PASS: fs: CONFIG_EROFS_FS=y
PASS: fs: CONFIG_EROFS_FS_XATTR=y
PASS: fs: CONFIG_EROFS_FS_POSIX_ACL=y
PASS: fs: CONFIG_EROFS_FS_SECURITY=y
PASS: fs: CONFIG_EROFS_FS_ZIP=y
PASS: fs: CONFIG_SQUASHFS=y
PASS: fs: CONFIG_SQUASHFS_XATTR=y
PASS: fs: CONFIG_SQUASHFS_ZLIB=y
PASS: fs: CONFIG_LZ4_DECOMPRESS=y (decompressor)
PASS: fs: CONFIG_ZLIB_INFLATE=y (decompressor)
PASS: fs: erofs symbols in vmlinux (55)
PASS: fs: squashfs symbols in vmlinux (47)
PASS: fs: 'erofs' filesystem name registered
PASS: fs: 'squashfs' filesystem name registered
```
