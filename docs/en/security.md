# Security

Audits live in `security-reports/` in the repository.

## WCN3990 injection audit

`security-reports/wcn3990-injection-audit.md`

| ID | Severity | Defect | Status |
|---|---|---|---|
| SEC-01 | High | workqueue never destroyed on module unload → UAF | fixed |
| SEC-02 | Medium | uninitialised spinlock in the stats API | fixed |
| SEC-03 | Medium | lazy init race with `NUM_TX_QUEUES` > 1 | fixed |
| SEC-04 | Low | `rtap_len` without a lower bound | open |
| SEC-05 | Low | no 802.11 frame type validation | open |
| SEC-06 | Medium | SEC-01 fix missed early `return` and the `wma_needshutdown()` path | fixed |
| SEC-07 | Medium | worker held no `psoc`/`pdev` refs, SSR did not stop the queue | fixed |
| SEC-08 | Low | latent double free on `qdf_nbuf_put_tail()` failure | fixed |
| SEC-09 | Low | `desc->vdev_id` and WMI `vdev_id` desync | open |
| SEC-10 | Low | adapter/MAC leak on `hdd_start_adapter()` failure | open |

## FLOP-012: live monitor mode

`security-reports/FLOP-012-review.md` — verdict `APPROVE with nits`.

No blocking findings: no UAF, double-free or leak was found. Two remarks are
tracked separately: the wakelock in the live path (fixed in v12) and
`pdev->monitor_vdev` without a NULL check (`dp_main.c:6958`, pre-existing,
deferred to v13).

## Deep audit v12 (FLOP-014)

v14 build gates: `security-reports/v14-gates.md` — 101 checks for KSU and 88 for NoKSU, all passed. Gate 8 was added in v14 and verifies EROFS/SquashFS.

`security-reports/deep-audit-v12.md` — a static audit of every custom
modification in v12: Wi-Fi (qcacld-3.0 + mac80211), USB Gadget,
Docker/namespaces, KernelSU/SUSFS. All four subsystems are covered; a separate
call graph (27,813 nodes) was built for `qcacld-3.0` because the main graph does
not contain it.

| ID | Severity | Defect | Status |
|---|---|---|---|
| DEEP-01 | Medium | `wma_inject_init()`: `atomic_inc_return() != 1` collides with `READY = 2`, so a second concurrent caller saw "ready" and touched an uninitialised list, spinlock and work item | fixed in v13 |
| DEEP-02 | Low | enqueue/deinit race on SSR or module unload | known, v15 |
| DEEP-03 | Medium | `usb_arsenal.sh` sourced a state file from `/data/local/tmp`, writable by the shell user | fixed in v13 |
| DEEP-04 | Medium | `ksu_handle_setresuid()` runs `disable_seccomp()` and `ksu_install_fd()` before the permission check (upstream KernelSU-Next) | accepted risk |
| DEEP-05 | Medium | `CONFIG_USER_NS=y` on 4.14 without `USER_NS_UNPRIVILEGED` | mitigated in README |
| DEEP-06 | Low | monitor wakelock is not released on `ip link down` | known, v15 |

No Critical or High findings. Verified clean: `f_hid` report descriptor and EP0
buffer bounds, `f_mass_storage` SCSI LBA and CBW checks, `u_ether` `ifname`,
overlayfs without `FS_USERNS_MOUNT`, the KSU ioctl permission table, the SUSFS
root gate, injection refcount and nbuf ownership, and `wma_fill_tx_stats` (the
upstream OOB-in-tx_stats fix is already present).

## v14: ROM compatibility

v14 enables EROFS and SquashFS. Before that, a ROM whose `system`/`vendor`
images were EROFS could not mount them and bootlooped at startup. Both
filesystems are built in and verified by Gate 8 on every build: config symbols,
decompressors, symbols in `vmlinux`, and registered filesystem names.

Details: [ROM compatibility](rom-compatibility.md).

CVE numbers for our paths remain unconfirmed: Context7 has neither qcacld-3.0
nor kernel docs, and `websearch` is unavailable. Upstream commit messages were
compared via the GitHub API; no numbers were invented.

## v9 defects fixed

- **RTNL deadlock**: `__hdd_mon_open()` under `ASSERT_RTNL` called
  `hdd_open_adapter(..., rtnl_held=false)` → `register_netdev()` →
  `rtnl_lock()`.
- **`sme_delete_mon_session(WLAN_UMAC_VDEV_ID_MAX)`**: session deletion with an
  invalid id when no vdev existed.
