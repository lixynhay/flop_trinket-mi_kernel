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

## v9 defects fixed

- **RTNL deadlock**: `__hdd_mon_open()` under `ASSERT_RTNL` called
  `hdd_open_adapter(..., rtnl_held=false)` → `register_netdev()` →
  `rtnl_lock()`.
- **`sme_delete_mon_session(WLAN_UMAC_VDEV_ID_MAX)`**: session deletion with an
  invalid id when no vdev existed.
