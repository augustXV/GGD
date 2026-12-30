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

## 30.12.2026 — пилот атмосферы A/B

[DEV GREENHOUSE](../../scenes/dev_greenhouse.tscn): F6 → Create / reset → F7 или Atmosphere. Утверждённый B v2 по умолчанию в обычном GREENHOUSE (в том числе F5 через лифт) и F6. F7 переключает A↔B v2 в DEV; B v1 и B dry доступны из Atmosphere. Для запуска исходного A добавьте пользовательский аргумент --greenhouse-atmosphere-original после -- (F5 и F6). B использует одинаковый локальный camera fill; V2 убирает декоративные разводы и ограничивает влажность фактическими грядками/насосами/дренажом (дополнительная R8 water_footprint). Не меняет комнаты, RNG, nav, световые слоты, AI, базу и другие биомы. Для проверки — целевой dev_greenhouse_test и Quick greenhouse_test / raid_lighting_refresh_test; Проверка реального маршрута F5: expedition_floor_selection_test.tscn -- --greenhouse-default-probe (и с --greenhouse-atmosphere-original); проверяет вход/выход через лифт, 20 floor uniforms, camera fill, восстановление базового ambient/contrast и следующий RESIDENTIAL. GPU-проба описана в .nikita/greenhouse/atmosphere-pilot-v2-20261230/README.md.

**30.12.2026 — визуальные стадии заражения, пилот.** B утверждён по умолчанию в F5 GREENHOUSE и F6; F8 или Infection art сравнивает A↔B. B добавляет только видимые ростки/ветви на существующих объектах через greenhouse_infection_pilot.gd. Стадии из текущего irrigation_distance, без изменений collision/nav/RNG. V2/F7 независим. Для запуска исходного заражения A используйте пользовательский аргумент --greenhouse-infection-original после -- (не отключает V2). Целевой dev_greenhouse_test; GPU-проба -- --greenhouse-infection-probe. Кадры и метрики: .nikita/greenhouse/infection-pilot-20261230/README.md.

**30.12.2026 — воздух и звук (утверждено).** B по умолчанию в F5 GREENHOUSE и F6: локальные споры, пар оборудования, редкие капли и скрип; тревога/пауза/чистая комната отключают слой. F9 A↔B, аргумент --greenhouse-air-original после -- запускает исходный A в F5/F6 без создания локального пула. F7/F8 независимы. GPU-проба `-- --greenhouse-ambience-probe`. Результаты: .nikita/greenhouse/air-sound-pilot-20261230/README.md.
