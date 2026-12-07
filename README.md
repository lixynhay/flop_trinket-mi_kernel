# FlopKernel — NetHunter Edition

Ядро Linux для Xiaomi Redmi Note 8 / Note 8T (платформа Qualcomm trinket).

| Параметр | Значение |
|---|---|
| Версия ядра | `4.14.357-openela` |
| Устройства | `ginkgo` (Redmi Note 8), `willow` (Redmi Note 8T) |
| SoC | Qualcomm SM6125 (trinket) |
| Архитектура | `arm64` / `aarch64` |
| Формат поставки | AnyKernel3 ZIP (boot + dtbo) |
| Целевые прошивки | AOSP Android 11–17 |

Релизы: https://github.com/lixynhay/flop_trinket-mi_kernel/releases

---

## Стек

### Wi-Fi: внешние USB-адаптеры

Встроены в ядро (`=y`):

| Опция | Драйвер | Чипсеты |
|---|---|---|
| `CONFIG_MT7601U` | `mt7601u` | MediaTek MT7601U |
| `CONFIG_MT76x0U` | `mt76x0u` | MediaTek MT7610U (бэкпорт mt76 из 4.19) |
| `CONFIG_MT76x2U` | `mt76x2u` | MediaTek MT7612U (бэкпорт mt76 из 4.19) |
| `CONFIG_RT2800USB` | `rt2800usb` | Ralink RT2870/3070/3572/5370/5372/5572 |
| `CONFIG_ATH9K_HTC` | `ath9k_htc` | Atheros AR9271 / AR7010 |
| `CONFIG_RTL8192CU` | `rtl8192cu` | Realtek RTL8192CU, RTL8188CU |
| `CONFIG_RTL8XXXU` | `rtl8xxxu` | Realtek RTL8192EU, RTL8723AU/BU |

Собраны модулями (`=m`):

| Опция | Модуль | Чипсеты |
|---|---|---|
| `CONFIG_88XXAU` | `88XXau.ko` | RTL8812AU / 8814AU / 8821AU |
| `CONFIG_RTL8188EU` | `8188eu.ko` | RTL8188EUS / ETV |

Причина `=m` для Realtek: конфликт общих символов `rtw_*` при `=y`. Загрузка —
`service.sh` (Magisk/KernelSU).

### mac80211: инъекция кадров

Патч адаптирован с `caturpamunqkas/kernel-miatoll-nethunter` под 4.14.357.

| Файл | Изменение |
|---|---|
| `net/mac80211/tx.c` | кадры из monitor-интерфейса помечаются `IEEE80211_TX_CTL_INJECTED`; отключено ожидание ACK, пропущена перенумерация sequence-номеров, не перезаписывается QoS-заголовок |
| `net/mac80211/cfg.c` | снято условие `local->open_count == local->monitors` в `ieee80211_set_monitor_channel` |
| `net/wireless/chan.c` | снят `-EBUSY` при наличии non-monitor интерфейса |
| `drivers/net/wireless/realtek/rtl818x/rtl8187/dev.c` | разрешена инъекция |
| `drivers/net/wireless/zydas/zd1211rw/zd_mac.c` | разрешена инъекция |

`CONFIG_RTL8187` и `CONFIG_ZD1211RW` в текущем конфиге отключены — правки не
компилируются, оставлены как задел.

### qcacld-3.0: встроенный WCN3990

Драйвер собран как модуль (`CONFIG_QCA_CLD_WLAN=m`, `wlan.ko`) — это позволяет
патчить его без перепрошивки boot.

| Компонент | Изменение |
|---|---|
| `core/hdd/src/wlan_hdd_main.c` | `wlan_mon_drv_ops` получил `ndo_start_xmit`; скрытый STA-vdev создаётся через `hdd_open_adapter()` / `hdd_start_adapter()`; подняты carrier и TX-очереди; vdev восстанавливается после SSR |
| `core/wma/src/wma_frame_inject.c` | очередь инъекций: глубина 64, workqueue, backpressure, 2 retry, обработка ошибок прошивки, flush, статистика; передача через `wlan_mgmt_txrx_mgmt_frame_tx()` |
| `core/cds/src/cds_api.c` | teardown очереди на пути `wma_needshutdown()` |

Monitor mode включается записью `4` в `/sys/module/wlan/parameters/con_mode`
(`QDF_GLOBAL_MONITOR_MODE`). Запись выполняет полный синхронный
teardown/rebuild драйвера, поэтому применяется только на загрузке — до старта
`WifiService` (`post-fs-data.sh`), не в `service.sh`.

### KernelSU Next + SUSFS

| Параметр | Значение |
|---|---|
| Источник | ветка `legacy`, тег в образе `v3.4.2-legacy` |
| Режим хука | `CONFIG_KSU_MANUAL_HOOK=y` (не kprobes: upstream не рекомендует kprobes ниже 5.10) |
| Точки хука | `kernel/reboot.c`, `kernel/sys.c`, `fs/exec.c`, `fs/open.c`, `fs/stat.c`, `fs/read_write.c` |
| SUSFS | 12 подфункций (`sus_path`, `sus_mount`, `sus_kstat`, `try_umount`, `spoof_uname`, `spoof_cmdline`, `open_redirect`, `sus_map`, `sus_memfd`, …) |

Вариант NoKSU не содержит ни символов, ни строк KernelSU/SUSFS.

### Docker

Экспериментально. Фрагмент `arch/arm64/configs/vendor/docker.config`.

| Категория | Опции |
|---|---|
| Namespaces | `USER_NS`, `PID_NS`, `IPC_NS`, `NET_NS`, `UTS_NS`, `NAMESPACES` |
| cgroup v1 | `CGROUPS`, `MEMCG`, `MEMCG_SWAP`, `CGROUP_PIDS`, `CGROUP_DEVICE`, `CGROUP_FREEZER`, `CGROUP_CPUACCT`, `BLK_CGROUP`, `CPUSETS` |
| Storage | `OVERLAY_FS` |
| Network | `VETH`, `BRIDGE`, `BRIDGE_NETFILTER`, `MACVLAN`, `IPVLAN`, `VXLAN`, `NET_L3_MASTER_DEV`, `DUMMY` |
| IPVS | `IP_VS`, `IP_VS_RR`, `IP_VS_NFCT`, `NETFILTER_XT_MATCH_IPVS` |
| Прочее | `SECCOMP`, `SECCOMP_FILTER`, `POSIX_MQUEUE`, `SECURITY_APPARMOR` |

LSM по умолчанию остаётся SELinux (`CONFIG_DEFAULT_SECURITY_SELINUX=y`).

### USB Gadget

`CONFIG_USB_CONFIGFS=y` и функции: `mass_storage`, `rndis`, `ecm`,
`ecm_subset`, `serial` (`gser`), `acm`, `hid`. Переключение — `usb_arsenal.sh`
через `/config/usb_gadget`.

### Прочее

- `CONFIG_WIREGUARD=y`, версия `1.0.20220627`
- `ZRAM` + `ZSWAP` (`zsmalloc`, `zbud`)
- 40 файлов firmware в `system/lib/firmware` и `vendor/firmware`
- `CONFIG_MODULE_SIG=y`, но `MODULE_SIG_FORCE` и `MODULE_SIG_ALL` отключены

---

## Ограничения

| Ограничение | Детали |
|---|---|
| Blind build | Физического устройства нет. Ядро не тестировалось на железе. |
| Прошивки | Только AOSP Android 11–17. MIUI/HyperOS не поддерживаются. |
| WCN3990 | Только 2.4 ГГц (`BandCapability=1` в стоковой прошивке). 5 ГГц недоступны. |
| `con_mode` | Только на загрузке. Живая смена режима роняет прошивку. |
| `wlan.ko` | Без загруженного модуля Wi-Fi не работает: драйвер не встроен в ядро. |
| Docker | `USER_NS` расширяет поверхность локальных атак. Не тестировалось на устройстве. |
| Инъекция | Не проверена на железе. |
| Обязательно | Резервная копия `boot` и `dtbo` до прошивки. |

---

## Установка

1. Сделать резервную копию `boot` и `dtbo` (TWRP/OrangeFox → Backup).
2. Прошить ZIP через recovery: `FlopKernel_NetHunter_willow_v11_KSU.zip` или
   `..._NoKSU.zip`.
3. Wipe Cache / Dalvik.
4. Перезагрузка.

Вариант NoKSU требует отдельной установки Magisk: ядро не содержит KernelSU,
без root-менеджера `service.sh` не выполнит `insmod` и `post-fs-data.sh` не
загрузит `wlan.ko`.

---

## Быстрая сборка

```sh
./build.sh ksu      # KernelSU variant
./build.sh noksu    # NoKSU variant
```

Скрипт выполняет полный цикл: defconfig + фрагменты, `dtbs`, `Image.gz-dtb`,
`modules`, `dtbo.img`, затем `gate_check.sh`.

По умолчанию: `CCACHE_DIR=/dev/shm/ccache`, `CC="ccache clang"`,
`-j$(nproc)` (не более 12), `LD=aarch64-linux-gnu-ld`, `O=out` на ext4.

| Переменная | Действие |
|---|---|
| `JOBS=N` | переопределить число потоков |
| `NO_CCACHE=1` | отключить ccache |
| `SKIP_GATES=1` | не запускать `gate_check.sh` |

## Сборка вручную

```sh
cd /root/project_willow/kernel

# конфиг (KSU)
make O=out ARCH=arm64 vendor/trinket_defconfig \
     vendor/xiaomi-trinket.config vendor/unified.config vendor/docker.config

# DTB — отдельным проходом
make O=out ARCH=arm64 dtbs

# ядро + модули
make O=out ARCH=arm64 -j12 Image.gz-dtb modules

# статические гейты
K=$PWD bash gate_check.sh
```

Замеры и обоснование флагов — [`docs/BUILD-BENCHMARKS.md`](docs/BUILD-BENCHMARKS.md).

Артефакты:

| Путь | Содержимое |
|---|---|
| `out/arch/arm64/boot/Image.gz-dtb` | ядро + 2 базовые DTB |
| `out/arch/arm64/boot/dtbo.img` | DTBO-оверлей |
| `out/drivers/staging/qcacld-3.0/wlan.ko` | Wi-Fi драйвер |
| `out/**/*.ko` | модули |

Тулчейн: clang 21.1.8, aarch64 gcc 16.1.0, GNU Make 4.4.1, линковка GNU `ld`
(LLD даёт `vmlinux` больше на ~900 КБ при идентичном конфиге).

---

## Структура репозитория

| Путь | Назначение |
|---|---|
| `arch/arm64/configs/vendor/` | `trinket_defconfig` (KSU), `trinket_defconfig_noksu`, фрагменты `xiaomi-trinket`, `unified`, `docker` |
| `drivers/staging/qcacld-3.0/` | Wi-Fi драйвер WCN3990: HDD, WMA, патч инъекций |
| `drivers/staging/qca-wifi-host-cmn/` | общий слой qcacld (QDF, WMI, objmgr, mgmt_txrx) |
| `drivers/kernelsu/` | KernelSU Next (ветка `legacy`) |
| `fs/susfs.c`, `include/linux/susfs*.h` | SUSFS |
| `net/mac80211/`, `net/wireless/` | патч инъекции кадров |
| `security-reports/` | аудиты безопасности, peer review |
| `docs/` | инструкции (monitor mode) |
| `gate_check.sh` | статические гейты 0–7 |
| `CHANGELOG.md` | история версий |

Вне репозитория (рядом): `AnyKernel3/` (упаковка), `artifacts/` (артефакты по
версиям), `dist/` (ZIP-архивы).

---

## Troubleshooting

| Симптом | Действие |
|---|---|
| Бутлуп | Восстановить резервную копию `boot` и `dtbo` через recovery. |
| Пропал Wi-Fi | `su -c 'recover_wifi.sh'`; при неудаче — перепрошить ZIP или бэкап boot. |
| Не включается monitor mode | Проверить `post-fs-data.sh` и лог `/data/local/tmp/flop_nethunter_pfs.log`; `enable_monitor.sh status`. |

---

## Credits

- [FlopKernel](https://github.com/Flopster101/flop_ginkgo_kernel) (Flopster101) — оригинальная база
- [ex18a/qcacld-monitor-injection](https://github.com/ex18a/qcacld-monitor-injection) — патч инъекции qcacld (MIT)
- [flesh91/ticwatch-pro5-nethunter](https://github.com/flesh91/ticwatch-pro5-nethunter) — отчёты по WCN3990
- [KernelSU Next](https://github.com/KernelSU-Next/KernelSU-Next) — root-решение
- [SUSFS](https://gitlab.com/simonpunk/susfs4ksu) (simonpunk) — сокрытие
- [aircrack-ng/rtl8812au](https://github.com/aircrack-ng/rtl8812au) — драйвер RTL8812AU (88XXau)
- [AnyKernel3](https://github.com/osm0sis/AnyKernel3) (osm0sis) — упаковка

---

## Лицензия

GPLv2. Проприетарные компоненты Qualcomm, Realtek, MediaTek, Atheros — под
своими лицензиями. Патч инъекции qcacld основан на
`ex18a/qcacld-monitor-injection` (MIT), уведомление сохранено в шапке файла.
