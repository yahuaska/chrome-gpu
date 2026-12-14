# chrome-gpu

GPU-ускорение в Google Chrome на MacBookPro11,3 (2014, Intel Iris Pro + NVIDIA GT 750M) с macOS 26 через OpenCore Legacy Patcher.

Без этого Chrome рисует всё на процессоре. В `chrome://gpu` везде «Software only», процесс GPU ест 70–90% CPU, видео тормозит. С этим проектом всё «Hardware accelerated», а нагрузка падает примерно вчетверо.

Chrome не изменяется. В процесс GPU подгружается маленькая библиотека, которая подменяет два ответа системы.

## Быстрый старт

```bash
scripts/install.sh
```

Затем закройте Chrome (Cmd+Q) и запускайте его через **~/Applications/Chrome GPU.app**. Проверка:

```bash
scripts/check.sh
```

`scripts/check.sh --full` запускает отдельный Chrome с временным профилем и выводит раздел Graphics Feature Status из `chrome://gpu`.

Удаление:

```bash
scripts/uninstall.sh
```

## Что лежит в проекте

| Путь | Что это |
|---|---|
| `src/legacy_metal_shim.m` | Сама библиотека (Objective-C, ~100 строк) |
| `launcher/ChromeGPU.applescript` | Приложение «Chrome GPU»: перезапускает Chrome с библиотекой |
| `scripts/build.sh` | Собирает `build/liblegacymetal.dylib` и `build/Chrome GPU.app` |
| `scripts/install.sh` | Собирает и ставит в `~/Library/Application Support/LegacyMetalShim/` и `~/Applications/` |
| `scripts/uninstall.sh` | Удаляет установленное |
| `scripts/check.sh` | Проверяет запущенный Chrome или, с `--full`, отдельный с временным профилем |
| `tools/cdp_eval.py` | Мини-клиент DevTools Protocol (только stdlib): выполнить JS, сделать скриншот |
| `tools/metal_families.swift` | Какие семейства Metal сообщают видеокарты |
| `tools/video_codecs.swift` | Какие кодеки декодируются аппаратно |
| `tools/find_string_xref.py` | Находит код x86_64, который ссылается на строку в Mach-O. Нужен, если Chrome поменяет проверки |

## Почему Chrome не включал GPU

Chrome на Mac рисует только через ANGLE с бэкендом Metal. Запасной путь через OpenGL из сборок для Mac убран: в журнале видно `allowed implementations: [(gl=egl-angle,angle=metal)]`. ANGLE отказывался запускать Metal на этом Mac из-за двух проверок:

1. **Модель Mac.** Процесс GPU читает из IOKit свойство `model` (`MacBookPro11,3`). Для старых моделей ANGLE отключает Metal, **даже не создавая MTLDevice**. В журнале это выглядит как `GLDisplayEGL::Initialize failed` → `Exiting GPU process due to errors during initialization`, после чего Chrome переходит на программную отрисовку (`--use-gl=disabled`, `--disable-gpu-compositing`).
2. **Семейство Metal.** Дальше ANGLE спрашивает `-[MTLDevice supportsFamily:MTLGPUFamilyMac2]`. Драйверы OCLP для обеих видеокарт отвечают только Mac1 (`tools/metal_families.swift`).

Флаг `#ignore-gpu-blocklist` не помогает: это не чёрный список Chrome, а проверка внутри ANGLE.

## Как работает библиотека

`liblegacymetal.dylib` загружается через `DYLD_INSERT_LIBRARIES`. На Mac с OCLP это работает и с подписанным Chrome с hardened runtime, потому что OCLP отключает AMFI: Chrome сам пишет об этом в журнал (`AppleMobileFileIntegrity is disabled`). Библиотека попадает во все процессы Chrome, но **действует только в том, у которого есть `--type=gpu-process`**:

- через `DYLD_INTERPOSE` подменяет `IORegistryEntryCreateCFProperty`: на запрос `model` возвращает `MacBookPro13,3` (можно задать переменной `LMS_MODEL`);
- перехватывает `MTLCreateSystemDefaultDevice` и `MTLCopyAllDevices`, чтобы узнать реальные классы устройств (`MTLIGAccelDevice`, `NVMTLDevice`), и заменяет у них `supportsFamily:`, чтобы на `MTLGPUFamilyMac2` отвечать YES. Остальные семейства отвечают по-настоящему.

После этого ANGLE создаёт устройство Metal, компилирует свои шейдеры (`newLibraryWithData` на драйверах OCLP проходит успешно) и работает.

Отладочный журнал: задайте `LMS_LOG=/путь/к/файлу`. Скрипт `check.sh --full` делает это сам.

### Грабли, на которые наступили при разработке

- **ARC и +1 объекты.** Обёртки над `MTLCreateSystemDefaultDevice` и `MTLCopyAllDevices` (и над любыми `new*`/`copy*`) обязаны быть помечены `NS_RETURNS_RETAINED`. Иначе ARC вернёт объект autoreleased, Chrome освободит его лишний раз, и процесс GPU упадёт. Chrome включает «зомби» для ObjC-объектов, поэтому падение выглядит как `mov dword ptr [0], 0` внутри Chrome, вызванный из `___forwarding___`.
- **Номера семейств.** `MTLGPUFamilyApple*` — это 1001…, `Mac*` — 2001…, `Common*` — 3001…. Подменять можно только Mac2 (2002).
- **Отладчик.** Подключиться lldb к процессу GPU без режима разработчика нельзя, а флаг `--wait-for-debugger-children` в этой сборке не сработал. Всё выяснялось через журнал самой библиотеки, обработчик SIGSEGV и статический разбор (`tools/find_string_xref.py` + `objdump`).

## Результаты (Chrome 158.0.8127.109, macOS 26.7.3, OCLP 3.0.0)

| | Без библиотеки | С библиотекой |
|---|---|---|
| Canvas / Compositing / Rasterization | Software only | Hardware accelerated |
| Video Decode / Encode | Software only | Hardware accelerated |
| WebGL / WebGPU | Disabled | Hardware accelerated |
| CPU процесса GPU при видео | 74–88% | 13–15% |
| CPU вкладки с видео | 15–24% | 9–11% |
| YouTube 1080p60 AV1 | рывки | 0 пропущенных кадров за 15 с |

## Ограничения

- **Видеокарты не поддерживают Mac2 на самом деле.** Обычная отрисовка и видео работают. В тяжёлом WebGL/WebGPU возможны глюки или падение процесса GPU. Тогда Chrome сам перезапускает его или переходит на программную отрисовку.
- **Ускорение есть, только если Chrome запущен через «Chrome GPU».** При запуске из Dock, Spotlight или по ссылке из другого приложения, когда Chrome закрыт, библиотека не загрузится.
- **Аппаратно декодируется только H.264** (`tools/video_codecs.swift`). AV1/VP9 с YouTube декодирует процессор, хотя теперь это дешевле. Расширение enhanced-h264ify заставит YouTube отдавать H.264.
- **Обновления Chrome** могут поменять проверки в ANGLE. Признак: `check.sh` показывает, что библиотека загружена, но процесс GPU снова с `--use-gl=disabled`. Что делать:
  1. `check.sh --full`: по журналу библиотеки видно, дошёл ли ANGLE до `model` и `supportsFamily`.
  2. Запустите Chrome с `--enable-logging=stderr` и посмотрите ошибки `gl_display` / `viz_main_impl`.
  3. Найдите в `Google Chrome Framework` строку ошибки ANGLE (`strings -a`), затем код вокруг неё (`tools/find_string_xref.py`, `objdump`). Так, например, нашлась проверка `Metal platform is unsupported.` в `ValidateGetPlatformDisplay`.
- Обновления macOS и OCLP (особенно `MetalOld.dylib` и драйверов Metal) тоже могут всё изменить.

## Безопасность

- Библиотека ничего не пишет на диск (кроме журнала, если задан `LMS_LOG`) и не ходит в сеть. Подменяет только два ответа, и только в процессе GPU.
- Песочница GPU Chrome остаётся включённой: флаг `--disable-gpu-sandbox` не нужен.
- `DYLD_INSERT_LIBRARIES` работает здесь только потому, что OCLP ослабил защиту системы (AMFI, SIP). Это свойство этого Mac, а не проекта.
