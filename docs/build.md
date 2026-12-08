# Сборка

## Быстрая сборка

```sh
./build.sh ksu      # вариант KernelSU
./build.sh noksu    # вариант NoKSU
```

Скрипт выполняет полный цикл: defconfig + фрагменты, `dtbs`, `Image.gz-dtb`,
`modules`, `dtbo.img`, упаковку ZIP, затем `gate_check.sh`.

По умолчанию: `CCACHE_DIR=/dev/shm/ccache`, `CC="ccache clang"`,
`-j$(nproc)` (не более 12), `LD=aarch64-linux-gnu-ld`, `O=out` на ext4.

| Переменная | Действие |
|---|---|
| `JOBS=N` | переопределить число потоков |
| `NO_CCACHE=1` | отключить ccache |
| `SKIP_GATES=1` | не запускать `gate_check.sh` |

## Сборка вручную

```sh
make O=out ARCH=arm64 vendor/trinket_defconfig \
     vendor/xiaomi-trinket.config vendor/unified.config vendor/docker.config

make O=out ARCH=arm64 dtbs
make O=out ARCH=arm64 -j12 Image.gz-dtb modules
K=$PWD bash gate_check.sh
```

`dtbs` обязателен отдельным проходом: `Image.gz-dtb` встраивает DTB,
произведённые на этом шаге.

## Артефакты

| Путь | Содержимое |
|---|---|
| `out/arch/arm64/boot/Image.gz-dtb` | ядро + 2 базовые DTB |
| `out/arch/arm64/boot/dtbo.img` | DTBO-оверлей |
| `out/drivers/staging/qcacld-3.0/wlan.ko` | Wi-Fi драйвер |
| `out/**/*.ko` | модули |

## Тулчейн

clang 21.1.8, aarch64 gcc 16.1.0, GNU Make 4.4.1, линковка GNU `ld`.
LLD даёт `vmlinux` больше на ~869 KiB при идентичном конфиге.

## Гейты

`gate_check.sh` проверяет артефакты, DTB/DTBO, vermagic всех модулей,
USB-configfs-символы (Gate 4), qcacld monitor (Gate 5), KernelSU hook
mode (Gate 6), Docker и очередь инъекций (Gate 7), EROFS и SquashFS (Gate 8).
