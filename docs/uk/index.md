# FlopKernel NetHunter

Ядро Linux для Xiaomi Redmi Note 8 / Note 8T (платформа Qualcomm trinket).

| Параметр | Значення |
|---|---|
| Версія | `v14-nethunter-beta` |
| Версія ядра | `4.14.357-openela` |
| Пристрої | `ginkgo` (Redmi Note 8), `willow` (Redmi Note 8T) |
| SoC | Qualcomm SM6125 (trinket) |
| Архітектура | `arm64` / `aarch64` |
| Формат поставки | AnyKernel3 ZIP (boot + dtbo) |
| Цільові прошивки | AOSP Android 11–17 |

## Навігація

- [Збірка](build.md) — `build.sh`, ручний рецепт, артефакти
- [Можливості](features.md) — драйвери, патчі, KSU/SUSFS, Docker, USB
- [Сумісність із прошивками](rom-compatibility.md) — AOSP 11–17, MIUI/HyperOS
- [Тестування](testing.md) — monitor mode на WCN3990
- [Безпека](security.md) — аудити та виправлені дефекти
- [Бенчмарки](benchmarks.md) — заміри швидкості збірки

## Релізи

https://github.com/lixynhay/flop_trinket-mi_kernel/releases

## Статус

Blind build: фізичного пристрою немає, ядро не тестувалося на залізі.
Перед прошивкою обов'язкова резервна копія розділів `boot` і `dtbo`.
