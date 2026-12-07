# Бенчмарки сборки

Стенд: Intel Core i5-12400F, 12 vCPU, 7 GiB RAM + 2 GiB swap, ext4,
clang 21.1.8, GNU ld 2.47, ccache 4.13.6.

Каждый замер — полная сборка с нуля (`rm -rf out`, defconfig + фрагменты,
`dtbs`, `Image.gz-dtb`, `modules`).

| # | Сценарий | jobs | ccache | LD | out | Всего | Δ к S1 |
|---|---|---|---|---|---|---|---|
| S1 | baseline | 8 | — | gnu | ext4 | 363 s | — |
| S2 | больше потоков | 12 | — | gnu | ext4 | **321 s** | −11.6 % |
| S3 | ccache холодный | 12 | cold | gnu | ext4 | 404 s | +11.3 % |
| S4 | ccache тёплый | 12 | warm | gnu | ext4 | **89 s** | **−75.5 %** |
| S5 | tmpfs для `out/` | 12 | — | gnu | tmpfs | 359 s | −1.1 % |
| S6 | LLD | 12 | warm | lld | ext4 | 412 s | +13.5 % |

## Выводы

- **ccache даёт ускорение в 4 раза**: 89 s против 321 s, hit rate 99.95 %.
  Первая сборка с пустым кэшем медленнее обычной на 26 %.
- **Рекомендуемый флаг — `-j12`** (`nproc` на этом хосте). Выше 12 не
  проверялось: 7 GiB RAM на 12 потоков близко к границе OOM.
- **tmpfs не нужен**: −1.1 % при риске OOM.
- **LLD отклонён**: `vmlinux` +890 040 B (+1.7 %), сборка +13.5 %.
- **mold неприменим**: не понимает короткий `-n` и `OUTPUT_ARCH()` в
  `vdso.lds.S`.

## Итоговая конфигурация

```
CCACHE_DIR=/dev/shm/ccache
CC="ccache clang"
make -j12
LD=aarch64-linux-gnu-ld
O=out            (ext4)
```
