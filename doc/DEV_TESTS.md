# GGD — проверки разработки

## Правило запуска

**Quick — режим по умолчанию.** После обычной правки запускай Quick по затронутой подсистеме. **Full только перед релизом, после крупного межсистемного рефакторинга или по прямому запросу владельца на полную проверку.** Не запускай Full автоматически в конце каждой задачи.

Из PowerShell в корне `D:\test_codex\GGD`:

```powershell
.\tools\run_dev_tests.ps1 -Subsystem generation
.\tools\run_dev_tests.ps1 -Subsystem economy
.\tools\run_dev_tests.ps1 -Subsystem base
.\tools\run_dev_tests.ps1 -Subsystem npc
.\tools\run_dev_tests.ps1 -Subsystem ui
.\tools\run_dev_tests.ps1 -Subsystem graphics
.\tools\run_dev_tests.ps1                            # Quick, все группы
.\tools\run_dev_tests.ps1 -Mode Full                 # полная проверка
.\tools\run_dev_tests.ps1 -Mode Full -Subsystem graphics
.\tools\run_dev_tests.ps1 -Mode Full -NoGpu           # без GPU, не визуальная приёмка
.\tools\run_dev_tests.ps1 -Subsystem ui -Test expedition_floor_selection_test
.\tools\run_dev_tests.ps1 -Mode Full -List            # только список
```

`-Test` — точный ID из `tools/dev_tests.json`; в Quick можно явно выбрать тест Full, но GPU требует Full. `-Godot 'D:\path\godot_console.exe'` и `-Python 'D:\path\python.exe'` переопределяют найденные программы. Если Godot отсутствует в PATH, runner проверяет `D:\godot\Godot_v4.8-stable_win64_console.exe`; для проверки JSON/TRES используется установленный Python (на текущей машине `D:\python\python.exe`). Устанавливать зависимости для обычных проверок не нужно.

## Результаты и изоляция

После запуска в `.godot/dev-tests/<run-id>/` создаются уникальные `summary.txt`, `summary.json`, `progress.json` и отдельные журналы, профиль и артефакты каждого теста. Это временные результаты, их можно удалять после изучения. Не удаляй рабочий граф, игровые ассеты и три базовых JSON-эталона в `doc/`: `content-data-before.json`, `modular-before-headless.json`, `modular-before-gpu.json`.

Профиль теста изолирован через APPDATA; изображения и WAV, использующие `tests/test_artifacts.gd`, уходят в отдельный каталог. Исторические кадры и прогресс игрока не перезаписываются runner. При таймауте останавливается только процесс конкретного теста и его дочерние процессы.

| Статус | Значение |
|---|---|
| PASS | Тест успешен. |
| PASS_WITH_WARNINGS | Успешен, но предупреждения/известные ошибки освобождения ресурсов сохранены в журнале. |
| KNOWN_FAILURE | Воспроизведена конкретная ранее известная ошибка; это не успех. |
| FAIL | Ошибка/падение или неуспешная проверка, включая GDScript/FAIL даже при exit 0 Godot. |
| TIMEOUT | Тест не завершился в лимит. |

Код runner: **0** — все выполненные проверки успешны; **1** — хотя бы один FAIL, KNOWN_FAILURE или TIMEOUT; **2** — неверная конфигурация/фильтр, отсутствующий инструмент или нет подходящих тестов. В PowerShell код доступен через `$LASTEXITCODE`. Пропущенные GPU проверки явно указаны в отчёте. `tools/dev_tests.json` определяет группы, параметры, таймауты и режимы каждого теста. Новые автоматические тесты регистрируй в этом манифесте; интерактивные галереи и профили не добавляй как регрессии без проверяемого результата и ограниченного времени.

## Где менять проект

| Задача | Путь |
|---|---|
| Биомы, комнаты и параметры этажа | `data/biome_catalog_data.tres`, `data/default_expedition_config.tres`, `scripts/resources/biome_catalog_data.gd` |
| Планирование этажа | `scripts/expedition/expedition_planner.gd` |
| 3D сборка, модули, сокеты, наполнение | `scripts/expedition/expedition_generator.gd`, `modular_room.gd`, `room_socket.gd` в той же папке, `scenes/expedition/rooms/` |
| Экономика и база | `data/default_economy_config.tres`, `data/base_room_catalog_data.tres`, `data/base_event_catalog_data.tres`, `scripts/autoload/economy_manager.gd`, `base_event_manager.gd` |
| NPC и диалоги | `data/residents/`, `data/dialogues.json`, `scripts/npc/` |
| Интерфейс | `scripts/ui/`, `scenes/ui/` |
| Валидация данных | `scripts/resources/content_validation.gd`, `tools/check_content_keys.py` |
| Состав тестов | `tests/`, `tools/dev_tests.json` |

Обычный **F5**: `scenes/main_test.tscn`. Отдельные сцены **F6**: `scenes/dev_sandbox.tscn` — песочница с выбором seed, этажа, биома, состава, ресурсов и события; `scenes/room_preview.tscn` — проверка отдельного модуля, seed и обстановки. Основной запуск не переключается. Из консоли:

```powershell
& 'D:\godot\Godot_v4.8-stable_win64_console.exe' --path . res://scenes/dev_sandbox.tscn
& 'D:\godot\Godot_v4.8-stable_win64_console.exe' --path . res://scenes/room_preview.tscn
```

Граф связей: `.\tools\Graphify.cmd explain expedition_planner.gd`. Обновление установленным Python: `& 'D:\python\python.exe' -X utf8 tools/graphify_godot.py`.

## Последняя техническая приёмка (исторические результаты)

Quick all: 11/12 за 43,05 с (один известный дефект HUD); шесть отдельных фильтров Quick успешны. Исходный Full: 89/100 успешных за 18 мин 13 с; 2 известные ошибки (HUD: live ammo; активная экономика: дефицит), 7 нативных GPU-сбоев `0xc0000374`, 2 GPU timeout. Финальная версия манифеста содержит 101 запуск (61 headless, 40 GPU), дополнительный master mix GPU отдельно завершился нативным сбоем. Повтор modular generation на GPU прошёл, повтор room preview — headless успешно, GPU timeout. Причина нативных сбоев не установлена; GPU не считается зелёным. Все три прямые точки входа headless завершились с exit 0. Полный suite после изменения профиля изоляции и штатного аудиодрайвера не повторялся. Ручная визуальная приёмка не проводилась.

Старые временные журналы и снимки были удалены по просьбе владельца. Эта инструкция восстановлена в сокращённом практическом виде; новые тесты после очистки не запускались.

## GREENHOUSE — отдельный запуск для проверки нового биома

В редакторе откройте `scenes/dev_greenhouse.tscn`, нажмите F6: уже выбраны GREENHOUSE, Deep, seed 78533, день и один управляемый персонаж. Нажмите **Create / reset expedition**. Кнопка DEV / Sandbox возвращает к настройкам: можно повторить seed, поменять seed (например, 54001 или 54006), профиль либо биом. WASD — движение, SPACE у выходного лифта — возврат. Метка DEV после создания показывает, какой планировщик действительно использовался (rust или gdscript fallback). Генератор и баланс не менялись; основной F5 и прежний dev_sandbox сохранены. Для Rust на Windows уже собран native/bin/greenhouse.dll; при необходимости пересобрать имеющуюся реализацию через tools/build_greenhouse.ps1.

Точечная проверка, с изолированным профилем: `./tools/run_dev_tests.ps1 -Test dev_greenhouse_test`. Она проверяет реальный ввод движения, повтор seed, новую раскладку, обработчик выхода и обычный биом. Quick запускает её headless; отдельный GPU smoke запускает ту же test scene (tests/dev_greenhouse_test.tscn) с изолированным профилем и GGD_TEST_ARTIFACTS для одного кадра. `-Test greenhouse_test` проверяет три seed, доступность лута, сокетов, кокона, 48 GLB. Для обычной итерации оставляйте Quick; Full не требуется.

## Fight Core (30.12.2026)

Отдельный полигон: scenes/dev_fight.tscn → F6; создать/reset в DEV панели, F2 — меню. Точечно: ` .\tools\run_dev_tests.ps1 -Test fight_core_baseline_test ` (Quick, изолированный профиль). GPU — запуск конкретной tests/fight_core_baseline_test.tscn напрямую с отдельным APPDATA и --resolution, без Full. Отчёт и baseline: .nikita/fight_core/stage1.md.

Fight Core этап 2 (30.12.2026): ` .\tools\run_dev_tests.ps1 -Test fight_core_action_test -NoGpu ` — тест общего action-state/ввода, Quick npc/ui. Отчёт .nikita/fight_core/stage2.md; GPU-тест конкретной сцены напрямую с отдельным APPDATA, не Full.

Fight Core этап 3 (30.12.2026): ` .\tools\run_dev_tests.ps1 -Test fight_core_resolve_test -NoGpu ` — единый игровой resolve, LOS, гермодверь, этаж, политика союзников и расходы. Отчёт .nikita/fight_core/stage3.md.

Fight Core этап 4 (30.12.2026): ` .\tools\run_dev_tests.ps1 -Test fight_core_state_test -NoGpu ` проверяет здоровье, DOWNED/RESCUED/DEAD, переноску, временные состояния и teardown. `service_station_test` — дополнительно реальная эвакуация и потеря. Отчёт .nikita/fight_core/stage4.md.

Fight Core этап 5 (30.12.2026): ` .\tools\run_dev_tests.ps1 -Test fight_core_behavior_test -NoGpu ` проверяет слух/LOS, предупреждение и восстановление врагов, приоритет приказов и реальный проход трёх бойцов. Отчёт .nikita/fight_core/stage5.md.

Fight Core этап 6 (30.12.2026): ` .\tools\run_dev_tests.ps1 -Test fight_core_feedback_test -NoGpu ` — результат действия, причины отказа, видимый таймер помощи, предупреждение/пауза. Quick NPC/UI; исторический HUD live-ammo failure исправлен: 48/48 реальный Forward+ HUD, теперь проверяется текущий калибр и фактический запас. Отчёт .nikita/fight_core/stage6.md. Full не запускался.

Fight Core этап 7 (30.12.2026): ` .\tools\run_dev_tests.ps1 -Test fight_core_raid_test -NoGpu ` — реальный F5 лифт/4 рейда, SIREN/SAMOSBOR, раненые, лут, возвращение и повторный вход, защита от двойного запуска/подбора/эвакуации. 47/47 headless и Forward+, Quick NPC/economy/base. Отчёт .nikita/fight_core/stage7.md. Не Full.

Fight Core этап 8 (30.12.2026): .\tools\run_dev_tests.ps1 -Test fight_core_acceptance_test -NoGpu — 100 команд и 10 реальных F5 поездок, input latency; fight_core_perf_test — явный GPU профиль (48 прогонов 1080/1440, ~32 мин, не Quick). Отчёт .nikita/fight_core/stage8.md. Функциональные тесты пройдены, strict wall-p95 и ручная приёмка открыты. Full не запускался.
