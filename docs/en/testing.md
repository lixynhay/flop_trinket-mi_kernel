# Testing: monitor mode on WCN3990

## Prerequisites

| Requirement | Check |
|---|---|
| Kernel v9 or newer | `uname -r` → `4.14.357` |
| Root | `su -c id` → `uid=0` |
| `wlan` module loaded | `grep "^wlan " /proc/modules` |
| `boot` and `dtbo` backed up | TWRP/OrangeFox → Backup |

```sh
su -c 'grep -c " hdd_" /proc/kallsyms'
su -c 'cat /sys/module/wlan/parameters/con_mode'
```

Expected: a number greater than 0, then `0`.

## Enable at boot

```sh
su -c 'enable_monitor.sh persist on'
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

`803` is `ARPHRD_IEEE80211_RADIOTAP`.

## Verify reception

```sh
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
sleep 10
su -c 'cat /sys/class/net/wlan0/statistics/rx_packets'
```

The counter must increase.

## Channel

```sh
su -c 'iw dev wlan0 set channel 6'
su -c 'iw dev wlan0 info'
```

Only the 2.4 GHz band is available (`BandCapability=1`).

## Exit codes

`enable_monitor.sh`: `0` success, `1` error, `2` write hung (WEDGED),
`3` refused (`sys.boot_completed=1`).

`recover_wifi.sh`: `0` recovered, `1` failed, `2` reboot required.

## Rollback

```sh
su -c 'enable_monitor.sh persist off'
su -c 'recover_wifi.sh'
```

If that fails: reboot, reflash the ZIP, restore the `boot` backup,
`fastboot flash boot <stock_boot.img>`.
