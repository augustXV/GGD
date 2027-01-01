# Генерация вылазки

[Карта проекта](PROJECT_MAP.md) · [Оранжерея](GREENHOUSE.md) · [Проверки](VISUAL_TESTING.md)

## Как собирается этаж

1. [ExpeditionManager.start_expedition](../../scripts/autoload/expedition_manager.gd) получает профиль, биом и сид, создаёт сектор и вызывает `sector.build(...)`. Пулы сцен задаёт [default_expedition_config.tres](../../data/default_expedition_config.tres).
2. [ExpeditionSector.build](../../scripts/expedition/expedition_sector.gd) создаёт NavigationRegion3D и [ExpeditionGenerator](../../scripts/expedition/expedition_generator.gd). Его `generate_floor` вызывает [ExpeditionPlanner.generate](../../scripts/expedition/expedition_planner.gd).
3. План содержит `rooms`, `sockets`, `links`, `stats`, `rng_state` и `metrics`. В `assemble_plan` появляются экземпляры комнат, двусторонние связи сокетов и дверные проёмы. `finalize_sockets` завершает сборку.
4. Сектор отмечает общины. В `_configure_rooms` выбираются роли и стили, затем [furnish](../../scripts/expedition/expedition_room_layout.gd) создаёт `FunctionalInterior`. После меблировки `shift_links` проверяет обе стороны проёма перед смещением.
5. После `shift_links` [block_passages.gd](../../scripts/expedition/block_passages.gd) раздвигает только границы, которые не разрезают многоклеточные модули. Лифт остаётся на месте. Сектор сохраняет прямоугольники переходов в `passages`, затем вычисляет `room_bounds` и `sight_rooms` по итоговым позициям. См. [скрытие стен](UI.md#скрытие-стен-в-рейде).
6. Сектор настраивает скрытие стен, удаление совпадающих граней, точки интереса, патрули и [освещение](LIGHTING.md). Выпечка навигации асинхронна. В тесте дождись `nav_bake_usec` и близкой точки карты у входа, как в [greenhouse_test](../../tests/greenhouse_test.gd).

## Что открывать при дефекте

| Симптом | Код и данные |
|---|---|
| Другая форма при том же сиде | `generate`, `_grow`, `_greenhouse`, фактический `generator.build_metrics.planner`, пул сцен и состояние RNG |
| Неверное назначение комнаты | [Профиль](../../scripts/expedition/expedition_floor_profile.gd), `_configure_rooms`, метаданные `room_style`, `route_role`, `community_id` |
| Мебель в проходе | [InnerRooms.build](../../scripts/expedition/inner_rooms.gd) задаёт `inner_zones`, `inner_doors`, `inner_corridors`. [WorksiteLayout.populate](../../scripts/expedition/worksite_layout.gd) резервирует области через `_obstacles`, `_reserve`, `_fits` |
| Непроходимая дверь | [RoomSocket](../../scripts/expedition/room_socket.gd), `shift_links`, `_clear`, статические коллизии и готовность карты |
| Стены пропадают за пределами комнаты | Проверь `sight_rooms` в [жилом модуле](../../scripts/expedition/residential_layout.gd) и [разметке комнат](../../scripts/expedition/expedition_room_layout.gd), затем `_sight_bounds` в секторе |

## Ограничения

- Шаг сетки 42 м. В модуле 2×2 учитывай смещение локального центра до (21, 21) по XZ. Для каждого ряда и столбца резервируется ось шириной 5,2 м. Внутренние проёмы имеют ширину 3,5 м.
- Сохраняй порядок вызовов RNG для плана и мебели. Для новой визуальной вариации используй локальный хеш или отдельный генератор с устойчивым адресом.
- Геометрия навигации берётся из статических коллизий. Проверяй маршруты до выходов, предметов и постов, включая повёрнутые модули. Для длинных маршрутов см. `ExpeditionSector.ROUTE_SEARCH_LIMIT`.

```powershell
.\tools\run_dev_tests.ps1 -Subsystem generation
.\tools\run_dev_tests.ps1 -Test expedition_layout_test
```

Вторая команда полезна при изменении общих перегородок, проходов и расстановки. [Тест планировок](../../tests/expedition_layout_test.gd) проверяет несколько профилей, плотность мебели, коридоры, галереи и детерминизм.

Quick `generation` включает `modular_planner_test`. Для сравнения планов запусти `modular_generation_probe`, для повторяемости жилья — `residential_seed_test`, для расстановки — `room_dressing_test`, для времени загрузки — `raid_load_probe`.


## Рабочие секции

Назначения, схемы и ограничения [каталога подсобок](EXPEDITION.md#рабочие-подсобки) выбираются до расстановки. При изменении профилей запускай `worksite_variants_test`, затем Quick generation.
