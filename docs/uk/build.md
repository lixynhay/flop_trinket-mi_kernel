# Збірка

## Швидка збірка

```sh
./build.sh ksu      # варіант KernelSU
./build.sh noksu    # варіант NoKSU
```

Скрипт виконує повний цикл: defconfig + фрагменти, `dtbs`, `Image.gz-dtb`,
`modules`, `dtbo.img`, пакування ZIP, потім `gate_check.sh`.

За замовчуванням: `CCACHE_DIR=/dev/shm/ccache`, `CC="ccache clang"`,
`-j$(nproc)` (не більше 12), `LD=aarch64-linux-gnu-ld`, `O=out` на ext4.

| Змінна | Дія |
|---|---|
| `JOBS=N` | перевизначити кількість потоків |
| `NO_CCACHE=1` | вимкнути ccache |
| `SKIP_GATES=1` | не запускати `gate_check.sh` |

## Ручна збірка

```sh
make O=out ARCH=arm64 vendor/trinket_defconfig \
     vendor/xiaomi-trinket.config vendor/unified.config vendor/docker.config

make O=out ARCH=arm64 dtbs
make O=out ARCH=arm64 -j12 Image.gz-dtb modules
K=$PWD bash gate_check.sh
```

`dtbs` обов'язковий окремим проходом: `Image.gz-dtb` вбудовує DTB,
вироблені на цьому кроці.

## Артефакти

| Шлях | Вміст |
|---|---|
| `out/arch/arm64/boot/Image.gz-dtb` | ядро + 2 базові DTB |
| `out/arch/arm64/boot/dtbo.img` | DTBO-оверлей |
| `out/drivers/staging/qcacld-3.0/wlan.ko` | драйвер Wi-Fi |
| `out/**/*.ko` | модулі |

## Тулчейн

clang 21.1.8, aarch64 gcc 16.1.0, GNU Make 4.4.1, лінкування GNU `ld`.
LLD дає `vmlinux` більший на ~869 KiB за ідентичної конфігурації.

## Гейти

`gate_check.sh` перевіряє артефакти, DTB/DTBO, vermagic усіх модулів,
USB-configfs-символи (Gate 4), qcacld monitor (Gate 5), режим хука
KernelSU (Gate 6), Docker і чергу ін'єкцій (Gate 7), EROFS і SquashFS (Gate 8).
