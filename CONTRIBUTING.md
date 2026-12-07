# Contributing to FloppyKernel — NetHunter Edition

Спасибо за интерес к проекту. Это форк ядра Linux 4.14 для Xiaomi Redmi Note 8 /
8T (`ginkgo` / `willow`). Ниже — как предложить изменение так, чтобы его было
легко проверить и принять.

## Прежде чем начать

- Прочитайте [`README.md`](README.md) — там описаны сборка, гейты и структура.
- **У автора нет физического устройства.** Любой отчёт о реальном тесте
  (успешном или нет) ценнее десятка теоретических правок.
- Не открывайте Pull Request с изменениями, которые вы не собирали. Сборка
  должна проходить локально.

## Как сообщить об ошибке

Откройте [Issue](https://github.com/lixynhay/flop_trinket-mi_kernel/issues) и
приложите:

1. Модель устройства (`ginkgo` / `willow`) и версию прошивки (ROM + Android).
2. Версию ядра: `uname -a`.
3. `dmesg` целиком: `su -c 'dmesg > /sdcard/dmesg.txt'`.
4. Лог автозагрузки модулей: `/cache/flop_nethunter_mod.log` или
   `/data/local/tmp/flop_nethunter_mod.log`.
5. Вывод `su -c 'grep -E "88XXau|8188eu" /proc/modules'`.
6. Что вы делали и что ожидали увидеть.

Для проблем с конкретным USB-адаптером добавьте `lsusb` и
`dmesg | grep -i usb`.

## Как предложить изменение

### 1. Форк и ветка

```sh
git clone https://github.com/<ваш-ник>/flop_trinket-mi_kernel.git
cd flop_trinket-mi_kernel
git remote add upstream https://github.com/lixynhay/flop_trinket-mi_kernel.git
git checkout -b fix/rtl8188eu-autoload
```

Имя ветки — по смыслу: `fix/…`, `feat/…`, `config/…`, `docs/…`.

Работайте от актуального `floppy-unity`:

```sh
git fetch upstream
git rebase upstream/floppy-unity
```

### 2. Стандарты кода

- **Стиль ядра.** Отступы — табы, строки до 100 символов, фигурные скобки по
  стилю Linux (`checkpatch.pl`). Проверка:

  ```sh
  ./scripts/checkpatch.pl --no-tree -f path/to/file.c
  ```

- **Минимум изменений.** Не переформатируйте соседний код и не делайте
  «попутных» правок — это усложняет ревью.
- **Новые драйверы — только `=y`**, если они не конфликтуют по символам.
  `88XXau` и `RTL8188EU` остаются `=m` (общие символы `rtw_*`) и грузятся
  через `service.sh`. Это осознанное решение, не меняйте его без обсуждения.
- **Не трогайте** `project_willow` (production) и `project_emulator`
  (эмулятор) одновременно — это разные деревья.
- **Не удаляйте** неиспользуемые `rtlwifi/*.bin` и monitor-hook в `service.sh`
  до первого успешного теста на устройстве.

### 3. Сообщения коммитов

Формат — как в истории репозитория:

```text
подсистема: краткое описание в императиве

Тело: зачем это нужно, какие симптомы лечит, какие ограничения.
Ссылки на issue: Fixes: #123
```

Примеры из проекта:

```text
config: trinket: enable WireGuard and ZSWAP for NetHunter
net: wireless: realtek: add rtl8812au and rtl8188eus drivers
arm64: dts: qcom: trinket: drop refs to non-existent cdc_dmic gpios
```

Один коммит — одна логическая правка. Конфиг, код и документацию держите
в отдельных коммитах.

### 4. Сборка и проверка

Перед PR обязательно:

```sh
cd kernel
rm -rf out

make O=out ARCH=arm64 vendor/trinket_defconfig \
     vendor/xiaomi-trinket.config vendor/unified.config
make O=out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CC=clang -j8 dtbs
make O=out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CC=clang -j8
make O=out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CC=clang -j8 Image.gz-dtb

python3 scripts/dtc/libfdt/mkdtboimg.py create out/arch/arm64/boot/dtbo.img \
  --custom0=0x00000000 --custom1=0x00000000 --page_size=4096 \
  out/arch/arm64/boot/dts/xiaomi/ginkgo-trinket-overlay.dtbo

bash gate_check.sh
```

Требования к PR:

| Критерий | Норма |
|---|---|
| Ошибки сборки | **0** |
| Предупреждения | не больше 7 известных (smack ×1, lz4 ×3, rtl8188eus ×3) |
| `gate_check.sh` | `ALL GATES PASSED` |
| vermagic модулей | совпадает с `UTS_RELEASE` (17/17) |

Если ваша правка добавляет новые предупреждения — исправьте их или объясните
в PR, почему это невозможно.

### 5. Pull Request

- Заголовок PR — как сообщение коммита.
- В описании: **что** изменено, **зачем**, **как проверено** (команды и
  вывод), на каком устройстве/прошивке тестировалось.
- Если менялся `trinket_defconfig` — приложите diff и подтвердите, что нужные
  символы попали в `out/.config` как `=y`.
- Если менялись DTS/DTBO — приложите вывод `gate_check.sh` (Gate 1 и Gate 2).

## Чего не стоит присылать

- Патчи, меняющие только форматирование.
- «Улучшения» прошивок (firmware) без ссылки на источник и SHA256.
- Изменения, ломающие разделение production / emulator.
- Код без сборки и без проверки гейтами.

## Лицензия вклада

Отправляя PR, вы соглашаетесь, что ваш вклад распространяется под **GPL-2.0**
(см. `COPYING`), и подтверждаете право его передать. Не присылайте код из
проприетарных источников.
