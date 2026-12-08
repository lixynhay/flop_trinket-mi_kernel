# FlopKernel NetHunter

Ядро Linux для Xiaomi Redmi Note 8 / Note 8T (платформа Qualcomm trinket).

| Параметр | Значение |
|---|---|
| Версия | `v14-nethunter-beta` |
| Версия ядра | `4.14.357-openela` |
| Устройства | `ginkgo` (Redmi Note 8), `willow` (Redmi Note 8T) |
| SoC | Qualcomm SM6125 (trinket) |
| Архитектура | `arm64` / `aarch64` |
| Формат поставки | AnyKernel3 ZIP (boot + dtbo) |
| Целевые прошивки | AOSP Android 11–17 |

## Навигация

- [Сборка](build.md) — `build.sh`, ручной рецепт, артефакты
- [Возможности](features.md) — драйверы, патчи, KSU/SUSFS, Docker, USB
- [Совместимость с прошивками](rom-compatibility.md) — AOSP 11–17, MIUI/HyperOS
- [Тестирование](testing.md) — monitor mode на WCN3990
- [Безопасность](security.md) — аудиты и исправленные дефекты
- [Бенчмарки](benchmarks.md) — замеры скорости сборки

## Релизы

https://github.com/lixynhay/flop_trinket-mi_kernel/releases

## Статус

Blind build: физического устройства нет, ядро не тестировалось на железе.
Перед прошивкой обязательна резервная копия разделов `boot` и `dtbo`.
