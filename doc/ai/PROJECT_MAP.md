# GGD · карта проекта

Godot 4.8, Forward Plus. PowerShell из корня проекта. Для новой задачи выбери одну строку. При продолжении открой соответствующий раздел [текущего состояния](CURRENT_STATE.md). Для работы с самой документацией см. [порядок обновления](#обновление-docai).

| Что меняется | Где начать | Quick |
|---|---|---|
| План этажа, связи, двери, навигация | [Генерация](GENERATION.md) | generation |
| Оранжерея, расстановка, материалы | [GREENHOUSE](GREENHOUSE.md) | generation, для шейдеров также graphics |
| Лампы, питание, видимость | [Освещение](LIGHTING.md) | graphics |
| Камера, воспроизведение и скриншоты | [Визуальная проверка](VISUAL_TESTING.md) | по задаче |
| Здание и комнаты базы | [BuildingManager](../../scripts/building/building_manager.gd), [генератор базы](../../scripts/building/floor_layout_generator.gd) | base |
| Экономика, события базы | [EconomyManager](../../scripts/autoload/economy_manager.gd), [BaseEventManager](../../scripts/autoload/base_event_manager.gd) | economy |
| Жители и игрок | [ResidentController](../../scripts/npc/resident_controller.gd), [PlayerController](../../scripts/player/player_controller.gd) | npc или подсистема механики |
| Интерфейс и камера | [UI](../../scripts/ui/), [IsoCameraRig](../../scripts/camera/iso_camera_rig.gd) | ui |
| Бой, команды отряда, ранения и рейд | [Fight Core](FIGHT_CORE.md) | npc, ui, economy |
| Оружие и снабжение | [Armory](../../scripts/autoload/armory.gd), [выдача оружия](../ARMORY_DELIVERY.md) | по [манифесту](../../tools/dev_tests.json) |

## Быстрый вход

1. [project.godot](../../project.godot) задаёт автозагрузки и F5 → [main_test.tscn](../../scenes/main_test.tscn). [GameManager](../../scripts/autoload/game_manager.gd) ведёт общую игру. [ExpeditionManager](../../scripts/autoload/expedition_manager.gd) запускает вылазку, хранит `active_sector` и обрабатывает `evacuate()`.
2. По [AGENTS.md](../../AGENTS.md) обнови граф перед анализом и повторно после изменения кода, сцен или тестов. Подтверди найденную связь в обеих функциях. Учитывай [Agend.md](../../Agend.md).
3. Запусти Quick для затронутой подсистемы. Полные правила, исключения и отчёты собраны в [DEV_TESTS](../DEV_TESTS.md). Для правок только Markdown проверь ссылки и форматирование.

```powershell
.\tools\Graphify.cmd explain raid_lighting.gd | Select-Object -First 18
rg -n 'lighting\.install|func install|func switch' scripts/expedition/expedition_sector.gd scripts/expedition/raid_lighting.gd
.\tools\run_dev_tests.ps1 -Subsystem graphics
```

[Общий README](../README.md) содержит историю проекта. [PERFORMANCE](../PERFORMANCE.md) пригодится для сравнения замеров. Эти документы можно читать по разделам.

## Обновление doc/ai

| Какие сведения изменились | Где править |
|---|---|
| Назначение модуля, путь к памятке или выбор Quick | Одна строка в таблице выше |
| Поведение, зависимости, ограничения, способ воспроизведения | Соответствующий раздел профильной памятки. Замени устаревшие сведения, проверь имена по коду |
| Итог работы, что проверено и что осталось | Один раздел в [CURRENT_STATE](CURRENT_STATE.md) с заголовком темы и 2–4 строками. При повторной работе замени предыдущий итог темы |

Например, при настройке света оранжереи параметры хранятся в [LIGHTING](LIGHTING.md), способ съёмки в [VISUAL_TESTING](VISUAL_TESTING.md), а результат прогона и путь к кадрам в CURRENT_STATE. При изменении только яркости метод съёмки остаётся прежним.

Перед сдачей проверь изменённые пути и команды, затем `git diff --check -- AGENTS.md doc/ai` и `git status --short -- AGENTS.md doc/ai`. Новые неотслеживаемые файлы проверь отдельно — обычный diff их пропускает.
