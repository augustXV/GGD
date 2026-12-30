# Заброшенная оранжерея · GREENHOUSE

[Общая сборка](GENERATION.md) · [Освещение](LIGHTING.md) · [Проверка в игре](VISUAL_TESTING.md)

## Граница Rust и Godot

[GreenhousePlanner](../../native/greenhouse/src/lib.rs) строит план модулей и связей. В [ExpeditionPlanner._greenhouse](../../scripts/expedition/expedition_planner.gd) GDScript передаёт спецификации сцен, варианты поворотов и RNG, затем регистрирует комнаты и связи. При отсутствии класса используется `_grow`. При пустом результате восстанавливается состояние RNG перед переходом к `_grow`. Описание маршрутов, сцены, интерьер, свет и навигация остаются в Godot.

На Windows проверяй `build_metrics.planner` или строку DEV после запуска. Для пересборки Rust используй [tools/build_greenhouse.ps1](../../tools/build_greenhouse.ps1). Скрипт собирает crate с Cargo.lock и помещает DLL и описание GDExtension в `native/bin`. Для работы над мебелью пересборка не требуется.

## Где менять оформление

| Задача | Реализация |
|---|---|
| Стили и функции помещений | [greenhouse_layout.gd](../../scripts/expedition/greenhouse_layout.gd) → `activities`. Склад использует sort, руины — beds/clinic/seed, технические комнаты — filter/valves/repair, плесень — seed/filter/clinic |
| Грядки, оборудование, столы | `_equipment` для рядов, `_desk` для рабочего стола, `_side_bay` для широкой секции, `_wall_unit` для узкой. Выбор мест наследуется от [worksite_layout.gd](../../scripts/expedition/worksite_layout.gd) |
| Центр большого зала | `landmark`, `_research_bays`, [колония и корни](../../scripts/expedition/greenhouse_colony.gd), [пол зала](../../scripts/expedition/greenhouse_floor.gdshader) |
| Крылья и угловые помещения | `finish_rooms` после расстановки, [greenhouse_finish.gd](../../scripts/expedition/greenhouse_finish.gd) → `dress`, `stall`. Базовые киоски задаёт [hall_stalls.gd](../../scripts/expedition/hall_stalls.gd) |
| Стены и влажная плитка | `_band`, [base_surface.gd](../../scripts/building/base_surface.gd), [base_wall.gdshader](../../assets/textures/base_wall.gdshader), [greenhouse_wing.gdshader](../../scripts/expedition/greenhouse_wing.gdshader) |

## Что сохранить

- `trace_irrigation` обходит реальные связи от зала. Расстояние влияет на заражение. Следы у сокетов добавляются после общей покраски. Сохраняй свободные подходы к кокону, журналам и припасам.
- [48 моделей](../../assets/biom/greenhouse/model/props/) сопоставлены с `SIZES` в метрах. `_place` создаёт физическую мебель, `_small` добавляет деталь. Проверяй размеры, поворот и опору через [PropVisual](../../scripts/visual/prop_visual.gd). Настенные детали используют [WallAttachment](../../scripts/building/wall_attachment.gd) для скрытия вместе со стеной.
- Карта `footprint` создаётся отдельно для каждого модуля 42×42 м. Каналы RGB отвечают за грибное свечение, тёплые отражения и затемнение под мебелью. Плиты используют общие координаты комнаты через `wing_rect`.
- Опасность определяет `_add_anomaly` в [секторе](../../scripts/expedition/expedition_sector.gd). У [AnomalyZone](../../scripts/expedition/anomaly_zone.gd) датчик 7×2×7 м. `spore_patch` передаёт в материал пола до двух центров очагов. При смене размера синхронизируй датчик, границу шейдера и тест.

[greenhouse_test.gd](../../tests/greenhouse_test.gd) проверяет маршруты, пересечения GLB, границы очагов, материалы и питание. Визуальные референсы локально лежат в `.nikita/greenhouse/rooms` и `.nikita/greenhouse/CATALOG.md`.

## Атмосфера, заражение и звук

В [DEV GREENHOUSE](../../scenes/dev_greenhouse.tscn) нажми F6 → Create / reset. Утверждённые варианты включены и здесь, и в обычном рейде. Для сравнения переключай один слой за раз. Аргументы передавай после `--` при запуске Godot.

| Слой | Управление в DEV | Исходный вариант | GPU-проверка в [dev_greenhouse_test.gd](../../tests/dev_greenhouse_test.gd) |
|---|---|---|---|
| Атмосфера B v2 | F7 или Atmosphere | `--greenhouse-atmosphere-original` | `--greenhouse-atmosphere-probe` или `--greenhouse-moisture-probe` |
| Стадии заражения B | F8 или Infection art | `--greenhouse-infection-original` | `--greenhouse-infection-probe` |
| Воздух и звук B | F9 | `--greenhouse-air-original` | `--greenhouse-ambience-probe` |

- B v2 ограничивает влажность грядками, насосами и дренажом через R8 `water_footprint`. Варианты B v1 и B dry доступны в Atmosphere.
- [Ростки и ветви](../../scripts/expedition/greenhouse_infection_pilot.gd) зависят от `irrigation_distance`. Они не меняют коллизии, навигацию и последовательность RNG.
- [Локальные споры, пар, капли и скрип](../../scripts/expedition/greenhouse_ambience_pilot.gd) отключаются при тревоге, паузе и в чистой комнате. Исходный вариант не создаёт локальный пул.

## Проверка запуска через лифт

Обычный [expedition_floor_selection_test](../../tests/expedition_floor_selection_test.gd) в Quick создаёт основную сцену напрямую. Отдельная GPU-проба загружает [стартовую сцену](../../project.godot), нажимает кнопку Управдома в [меню ролей](../../scenes/role_menu.tscn) и через лифт проходит GREENHOUSE → RESIDENTIAL → GREENHOUSE с возвратом на базу после каждой поездки.

В [примере с отдельным профилем](VISUAL_TESTING.md#проверки-и-артефакты) замени путь к сцене в команде Godot на `res://tests/expedition_floor_selection_test.tscn -- --greenhouse-default-probe`. Для исходной атмосферы добавь в конец `--greenhouse-atmosphere-original`. Строку `Get-Item` для PNG пропусти. В обоих случаях проверь в логе `GREENHOUSE_DEFAULT_RESULT failures=0` и код выхода 0.

Старые кадры и метрики хранятся локально под `.nikita/greenhouse/` в каталогах `atmosphere-pilot-v2-20261230`, `infection-pilot-20261230` и `air-sound-pilot-20261230`.
