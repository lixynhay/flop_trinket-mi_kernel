# Бенчмарки збірки

Стенд: Intel Core i5-12400F, 12 vCPU, 7 GiB RAM + 2 GiB swap, ext4,
clang 21.1.8, GNU ld 2.47, ccache 4.13.6.

Кожен замір — повна збірка з нуля (`rm -rf out`, defconfig + фрагменти,
`dtbs`, `Image.gz-dtb`, `modules`).

| # | Сценарій | jobs | ccache | LD | out | Усього | Δ до S1 |
|---|---|---|---|---|---|---|---|
| S1 | baseline | 8 | — | gnu | ext4 | 363 s | — |
| S2 | більше потоків | 12 | — | gnu | ext4 | **321 s** | −11.6 % |
| S3 | ccache холодний | 12 | cold | gnu | ext4 | 404 s | +11.3 % |
| S4 | ccache теплий | 12 | warm | gnu | ext4 | **89 s** | **−75.5 %** |
| S5 | tmpfs для `out/` | 12 | — | gnu | tmpfs | 359 s | −1.1 % |
| S6 | LLD | 12 | warm | lld | ext4 | 412 s | +13.5 % |

## Висновки

- **ccache дає прискорення у 4 рази**: 89 s проти 321 s, hit rate 99.95 %.
  Перша збірка з порожнім кешем повільніша за звичайну на 26 %.
- **Рекомендований флаг — `-j12`** (`nproc` на цьому хості). Вище 12 не
  перевірялося: 7 GiB RAM на 12 потоків близько до межі OOM.
- **tmpfs не потрібен**: −1.1 % при ризику OOM.
- **LLD відхилено**: `vmlinux` +890 040 B (+1.7 %), збірка +13.5 %.
- **mold незастосовний**: не розуміє короткий `-n` і `OUTPUT_ARCH()` у
  `vdso.lds.S`.

## Підсумкова конфігурація

```
CCACHE_DIR=/dev/shm/ccache
CC="ccache clang"
make -j12
LD=aarch64-linux-gnu-ld
O=out            (ext4)
```
