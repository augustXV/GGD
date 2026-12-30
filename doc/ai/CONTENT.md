# Каталоги, настройки и проверка данных

[Карта проекта](PROJECT_MAP.md)

## Где менять

| Данные | Ресурс и потребитель |
|---|---|
| Биомы и вылазки | [biome_catalog_data.tres](../../data/biome_catalog_data.tres) и [default_expedition_config.tres](../../data/default_expedition_config.tres) → [expedition_floor_profile.gd](../../scripts/expedition/expedition_floor_profile.gd) и [expedition_planner.gd](../../scripts/expedition/expedition_planner.gd) |
| Комнаты базы | [base_room_catalog_data.tres](../../data/base_room_catalog_data.tres) → [base_room_catalog.gd](../../scripts/building/base_room_catalog.gd) |
| Поручения | [base_event_catalog_data.tres](../../data/base_event_catalog_data.tres) → [base_event_catalog.gd](../../scripts/building/base_event_catalog.gd) |
| Персонажи и ветки выбора | [residents](../../data/residents) и [dialogues.json](../../data/dialogues.json) → [жители](RESIDENTS.md) |
| Стоимость жизни и время | [default_economy_config.tres](../../data/default_economy_config.tres) и [default_cycle_config.tres](../../data/default_cycle_config.tres) → [экономика](ECONOMY.md) и [цикл](CYCLE.md) |

## При изменении ключа

1. Сверь значения в [data](../../data) со схемой ресурса в [resources](../../scripts/resources) и местом загрузки. У конкретной сцены проверь назначенный ресурс и переопределения.
2. Найди старый ID в данных, скриптах, сценах и тестах. Для диалогов проверь `next_dialogue` и стартовые реплики жителей, для событий — ссылки на жителей, для экспедиций — биомы.
3. В [content_validation.gd](../../scripts/resources/content_validation.gd) проверь `unique_ids`, `bundle` и профильные функции `dialogues`, `resident`, `event_catalog`, `base_rooms`, `biomes`, `expedition` и `economy`. Для нового поля сверяй и валидацию, и фактическое применение.

## Проверки

Quick `generation` или `economy` по владельцу данных. Обе группы включают `content_keys`, `content_data_test` и `content_data_effects_test`. Для диагностики профилей этажа, событий и комнат отдельно запусти `content_data_probe`. Отдельно проверь изменённую механику в её сцене.
