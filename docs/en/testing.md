# Testing

Checks you can run on the device. All commands are run as root
(`su -c '...'`).

> **Blind build.** The kernel was not run on hardware at release time.
> Everything below is a verification procedure, not a report of tests that
> passed. If something does not match, attach `dmesg` — see the last section.

---

## 0. Quick check after installing

Five commands covering every subsystem.

| What | Command | Expected |
|---|---|---|
| Kernel | `uname -r` | `4.14.357` |
| Wi-Fi driver | `grep "^wlan " /proc/modules` | a line is present |
| Filesystems | `cat /proc/filesystems \| grep -E 'erofs\|squashfs'` | both lines (v14+) |
| Root | `su -c id` | `uid=0` |
| USB gadget | `usb_arsenal.sh status` | `mode: ...` with no errors |

If `erofs` or `squashfs` is missing, the installed kernel is v13 or older;
EROFS and SquashFS arrived in v14.

---

## 1. Prerequisites

| Requirement | Check |
|---|---|
| Kernel v14 or newer | `uname -r` → `4.14.357` |
| Root (KernelSU Next or Magisk) | `su -c id` → `uid=0` |
| `wlan` module loaded | `grep "^wlan " /proc/modules` |
| `boot` and `dtbo` backed up | TWRP/OrangeFox → Backup |

Driver check:

```sh
su -c 'grep -c " hdd_" /proc/kallsyms'
su -c 'cat /sys/module/wlan/parameters/con_mode'
```

Expected: a number greater than 0, then `0` (station).

If `con_mode` is missing, `wlan.ko` is not loaded and monitor mode is
unavailable. Diagnose with `su -c 'dmesg | grep -iE "wlan|icnss"'`.

---

## 2. Monitor mode

### 2.1 Two paths

| | Boot path (`con_mode`) | Live (`change_iface`) |
|---|---|---|
| How | `enable_monitor.sh persist on` + reboot | `iw dev wlan0 set type monitor` |
| When it applies | before Android Wi-Fi starts | any time, the interface may be up |
| What happens to the chip | full driver teardown/rebuild | only the vdev is recreated, no chip restart |
| Risk | crashes the firmware if Wi-Fi is running | lower, but experimental |
| Since | v9 | v12 |

Both paths end with `iface type: 803` (`ARPHRD_IEEE80211_RADIOTAP`).

### 2.2 Boot path

Writing `con_mode=4` is not a flag but a synchronous driver teardown/rebuild.
With Android Wi-Fi running it crashes the firmware, so the mode is applied only
at boot, before `WifiService` starts.

```sh
su -c 'enable_monitor.sh persist on'
su -c 'cat /data/local/tmp/monitor_mode.enabled'   # → 4
su -c 'reboot'
su -c 'enable_monitor.sh status'
```

Expected output:

```
driver    : qcacld-3.0 (wlan) present
con_mode  : 4
interface : wlan0 present
iface type: 803 (monitor/radiotap)
persist   : 4
```

The mode is applied by `post-fs-data.sh` before Android Wi-Fi initialises.

### 2.3 Live switch (v12+)

The driver accepts an interface-type change through cfg80211; `STATION`,
`ADHOC`, `P2P_CLIENT`, `P2P_GO`, `AP` and `MONITOR` are supported.

```sh
su -c 'ip link set wlan0 down'
su -c 'iw dev wlan0 set type monitor'
su -c 'ip link set wlan0 up'
su -c 'iw dev wlan0 info'
```

Back to station:

```sh
su -c 'ip link set wlan0 down'
su -c 'iw dev wlan0 set type managed'
su -c 'ip link set wlan0 up'
```

The sign that the live path ran, rather than a chip restart, is in `dmesg`:

```sh
su -c 'dmesg | grep -i "Acquire wakelock for monitor mode"'
```

If the line is absent and Wi-Fi disappeared, a different path ran or the switch
rolled back; see section 9.

> `enable_monitor.sh on --live` is a separate option of the same script. It
> changes `con_mode` live rather than the interface type, and on WCN3990 fewer
> than half of those attempts survive without crashing the firmware. For a live
> switch, prefer `iw ... set type monitor`.

### 2.4 Verify reception

The driver can report `type monitor` without delivering frames. Check the
counter:

```sh
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
sleep 10
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
```

The counter must increase (beacons from nearby networks). Alternative:

```sh
su -c 'ip link set wlan0 up'
su -c 'tcpdump -i wlan0 -c 20 -e'
```

### 2.5 Channel

```sh
su -c 'iw dev wlan0 set channel 6'
su -c 'iw dev wlan0 info'
```

Expected: `channel 6 (2437 MHz)`. Only the 2.4 GHz band is available
(`BandCapability=1` in the stock firmware).

---

## 3. Frame injection

Injection is built into `wlan.ko`: `ndo_start_xmit` of the monitor interface
takes a frame that starts with a radiotap header, strips it, and sends the rest
through the hidden STA vdev.

### 3.1 How to verify

Two devices are needed: this one (transmitter) and a second adapter in monitor
mode on a separate host (receiver). The simplest check is whether the frame
shows up at the receiver.

To send from the phone, any tool that writes a raw 802.11 frame into `wlan0`
with a radiotap prefix will do. Minimal Python example:

```python
import socket

RADIOTAP = b"\x00\x00\x08\x00\x00\x00\x00\x00"  # version 0, len 8, no fields

def beacon():
    dst = src = bssid = b"\x02\x00\x00\x00\x00\x01"
    fc    = b"\x80\x00"          # frame control: beacon
    dur   = b"\x00\x00"
    seq   = b"\x00\x00"
    fixed = b"\x00" * 12         # timestamp + interval + capability
    return fc + dur + dst + src + bssid + seq + fixed

s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW)
s.bind(("wlan0", 0))
s.send(RADIOTAP + beacon())
```

Receiver:

```sh
tcpdump -i <mon_iface> -e -c 10
```

If the frame with your MAC/BSSID appears, injection works. If not, check
`dmesg`: `no tx vdev` means the hidden vdev was not created (usually because
monitor mode was enabled before the driver initialised).

### 3.2 Limits

- **Monitor MTU is 1500** (`ETH_DATA_LEN`), `hard_header_len` is 14
  (`ETH_HLEN`). `packet_snd` caps the buffer at 1514 bytes, so the 802.11 frame
  gets 1514 minus the radiotap header length. Longer frames are rejected with
  `EMSGSIZE`.
- **Do not raise the MTU above ~4080.** The skb becomes paged, and
  `hdd_mon_hard_start_xmit()` neither calls `skb_linearize()` nor checks
  `skb_headlen()` — that is an OOB-read. Recorded in
  `security-reports/wcn3990-injection-audit-peer-review.md`.
- **Injection counters are not exposed to userspace.** `wma_inject_get_stats()`
  exists but neither debugfs nor sysfs calls it, so `dropped_full`/`fw_compl_err`
  cannot be read on the device. Known limitation, see
  `security-reports/wcn3990-injection-audit.md`, section 4.

---

## 4. USB Gadget Arsenal

Switches the USB function set through configfs.

```sh
su -c 'usb_arsenal.sh status'
su -c 'usb_arsenal.sh on hid'
su -c 'usb_arsenal.sh on rndis,hid,mass_storage'
su -c 'usb_arsenal.sh off'
```

| Command | Effect |
|---|---|
| `status` | current mode and bound UDC |
| `on [list]` | enable a function set (default `rndis,hid,mass_storage`) |
| `off` | restore the ROM's stock gadget |
| `img [MB]` | create the backing image for `mass_storage` |
| `net` | configure the network (address, dnsmasq) |
| `persist <mode>` / `nopersist` | apply the mode on every boot / disable |
| `hal <a,b,c>` | switch through the stock HAL (`setprop sys.usb.config`) |

Available functions: `hid`, `rndis`, `ecm`, `ecm_subset`, `mass_storage`,
`serial`, `acm`.

Host side: `lsusb` should show a new device and the host `dmesg` a
`usb ... new high-speed USB device` line.

If a mode was saved with `persist`, it is applied at boot only when the mode
file is owned by `root:root` with mode `600`; otherwise the script ignores it
(the DEEP-03 protection).

---

## 5. Docker

```sh
su -c 'unshare -U true && echo userns-ok'
su -c 'cat /proc/sys/user/max_user_namespaces'
```

If `max_user_namespaces` is `0`, user namespaces are disabled and containers
will not start. Re-enable with:

```sh
su -c 'sysctl -w user.max_user_namespaces=100'
```

Check that the kernel exposes the required mechanisms:

```sh
su -c 'grep -E "overlay|cgroup" /proc/filesystems'
su -c 'cat /proc/cgroups | grep -E "memory|pids"'
```

Docker in this build is experimental and has not been tested on the device.

---

## 6. KernelSU / SUSFS

```sh
su -c 'id'                                  # uid=0
su -c 'grep -c "ksu_handle_" /proc/kallsyms'
su -c 'grep -c "susfs_init" /proc/kallsyms'
```

Expected: `uid=0` and a count above 0 on both lines. The NoKSU variant has none
of these symbols; there root comes from Magisk.

---

## 7. Filesystems (EROFS / SquashFS)

Added in v14. Check:

```sh
su -c 'cat /proc/filesystems | grep -E "erofs|squashfs"'
```

Both lines are expected. Check that images actually mount:

```sh
su -c 'mount | grep -E "erofs|squashfs"'
```

If the ROM is on EROFS and that output is empty, the kernel is older than v14.

---

## 8. Exit codes

### `enable_monitor.sh`

| Code | Meaning |
|---|---|
| 0 | Success |
| 1 | Error: `con_mode` did not change, interface did not appear, no `wlan.ko`, bad argument |
| 2 | `con_mode` write hung for more than 45 s (WEDGED). Reboot required |
| 3 | Refused: `sys.boot_completed=1`, Android Wi-Fi already running |

### `recover_wifi.sh`

| Code | Meaning |
|---|---|
| 0 | Wi-Fi recovered, interface back in station mode (`type=1`) |
| 1 | Automatic recovery failed |
| 2 | `con_mode` hung; reboot required |

---

## 9. Rollback

### Back to station mode

```sh
su -c 'enable_monitor.sh persist off'
su -c 'reboot'
```

Or without a reboot, if monitor was enabled live:

```sh
su -c 'ip link set wlan0 down'
su -c 'iw dev wlan0 set type managed'
su -c 'ip link set wlan0 up'
```

### Wi-Fi does not work

```sh
su -c 'recover_wifi.sh --status'   # diagnostics only
su -c 'recover_wifi.sh'
```

The script resets `con_mode`, runs `insmod wlan.ko` if needed and restarts
Android Wi-Fi. Log: `/data/local/tmp/recover_wifi.log`.

If that fails, in increasing order of severity:

1. Reboot the device.
2. Reflash the kernel ZIP (restores `wlan.ko`).
3. Restore the `boot` backup from recovery.
4. `fastboot flash boot <stock_boot.img>`.

### `--remove-ko`

```sh
su -c 'recover_wifi.sh --remove-ko'
```

Renames `wlan.ko` to `wlan.ko.disabled`. Only useful when the driver is built
into the kernel (boot v8 or older). From v9 on the driver is a module
(`CONFIG_QCA_CLD_WLAN=m`), so removing the file leaves the device without Wi-Fi.

---

## 10. What to attach to a report

```sh
su -c 'getprop ro.product.device; getprop ro.build.display.id'
su -c 'uname -r'
su -c 'enable_monitor.sh status'
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'   # two samples, 10 s apart
su -c 'cat /proc/filesystems | grep -E "erofs|squashfs"'
su -c 'dmesg | grep -iE "wlan|icnss|monitor|policy_mgr"' > /sdcard/dmesg.txt
```

Logs: `/data/local/tmp/enable_monitor.log`,
`/data/local/tmp/flop_nethunter_pfs.log`,
`/data/local/tmp/recover_wifi.log`, `/data/local/tmp/usb_arsenal.log`.
