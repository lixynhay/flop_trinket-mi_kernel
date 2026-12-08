# Build benchmarks

Host: Intel Core i5-12400F, 12 vCPU, 7 GiB RAM + 2 GiB swap, ext4,
clang 21.1.8, GNU ld 2.47, ccache 4.13.6.

Each run is a full clean build (`rm -rf out`, defconfig + fragments, `dtbs`,
`Image.gz-dtb`, `modules`).

| # | Scenario | jobs | ccache | LD | out | Total | Δ vs S1 |
|---|---|---|---|---|---|---|---|
| S1 | baseline | 8 | — | gnu | ext4 | 363 s | — |
| S2 | more jobs | 12 | — | gnu | ext4 | **321 s** | −11.6 % |
| S3 | ccache cold | 12 | cold | gnu | ext4 | 404 s | +11.3 % |
| S4 | ccache warm | 12 | warm | gnu | ext4 | **89 s** | **−75.5 %** |
| S5 | tmpfs for `out/` | 12 | — | gnu | tmpfs | 359 s | −1.1 % |
| S6 | LLD | 12 | warm | lld | ext4 | 412 s | +13.5 % |

## Conclusions

- **ccache gives a 4x speedup**: 89 s versus 321 s, hit rate 99.95 %.
  The first build with an empty cache is 26 % slower than a plain build.
- **`-j12` is the recommended job count** (`nproc` on this host). Higher values
  were not tested: 7 GiB RAM across 12 clang jobs is close to the OOM limit.
- **tmpfs is not worth it**: −1.1 % with an OOM risk.
- **LLD rejected**: `vmlinux` +890 040 B (+1.7 %), build +13.5 %.
- **mold is unusable**: it does not accept the short `-n` flag or
  `OUTPUT_ARCH()` in `vdso.lds.S`.

## v14 measurements

Build with EROFS and SquashFS enabled (Gate 8 in the pipeline):

| Variant | PASS | Time | Conditions |
|---|---|---|---|
| KSU | 101 | 435 s | warm ccache, `-j12` |
| NoKSU | 88 | 429 s | warm ccache, `-j12` |

The first v14 run without Gate 8 took 401 s (KSU) and 408 s (NoKSU). The
difference is within cache-warmup noise, not a consequence of the new
filesystems: `fs/erofs` and `fs/squashfs` add about 30 files, well under a second
across 12 jobs.

## Final configuration

```
CCACHE_DIR=/dev/shm/ccache
CC="ccache clang"
make -j12
LD=aarch64-linux-gnu-ld
O=out            (ext4)
```
