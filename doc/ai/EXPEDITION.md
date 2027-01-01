# Выбор этажа, память и наполнение сектора

[Карта проекта](PROJECT_MAP.md)

## Где менять

- [elevator_entry.gd](../../scripts/interactables/elevator_entry.gd) и [expedition_overlay.gd](../../scripts/ui/expedition_overlay.gd) ведут к `_launch`. Для номера этажа вызывается `start_destination` с составом отряда, для тайного входа — `start_expedition("secret")`. Только успешный запуск выбирает лидера и закрывает окно.
- [expedition_manager.gd](../../scripts/autoload/expedition_manager.gd) ведёт `get_floor_destinations`, `add_discovered_floor` и `_ensure_floor_memory`. Для отличий при повторном входе сверь `get_floor_state` и `changed_today`. Для номерного этажа `start_expedition` берёт seed из номера, ненулевой `seed_override` имеет приоритет. Биом по номеру и стиль комнаты выбирает [expedition_floor_profile.gd](../../scripts/expedition/expedition_floor_profile.gd). См. [каталоги](CONTENT.md).
- [expedition_sector.gd](../../scripts/expedition/expedition_sector.gd) в `build` связывает [планировку](GENERATION.md), вход, [общины](DISTRICT.md), особые объекты, фракции, патрули и [освещение](LIGHTING.md). Для позиции при входе проверь `get_entry_position` и `_teleport_squad_after_physics_ready`.

## Что искать при дефекте

- Не сработал наряд — проверь [целевой этаж и запуск полевого задания](LIQUIDATOR.md#от-наряда-до-награды). При старте любого рейда нужна фаза DAY.
- Пропала локальная опасность — [room_fault.gd](../../scripts/expedition/room_fault.gd) вызывается из `_setup_entry_and_rooms`. Кабель, паровой кран или растяжка выбираются по сиду и комнате. Проверь `inner_zones`, исключения `community_id` и `empty_hall`, а также `room_fixes` в памяти этажа.
- Пустые комнаты — `_populate_room_features`, `_populate_room_loot` и [груз](CARGO.md). Для фракций и скрытых жильцов см. `_populate_factions_and_recruits` и [faction_manager.gd](../../scripts/expedition/faction_manager.gd).
- Нет врагов — проверь `_place_patrols`, `_spawn_special_monster`, [floor_fauna.gd](../../scripts/expedition/floor_fauna.gd) и ограничение числа противников в [default_expedition_config.tres](../../data/default_expedition_config.tres). Поведение после появления описано в [боевой памятке](combat/behavior.md).
- Для архива, бани и обслуживания см. [особые объекты](FACILITIES.md). Расход топлива, повторный вход и последствия выхода описаны в [рейде](combat/raid.md).

## Проверки

Quick `generation` и `ui` включают `expedition_floor_selection_test`. Дополнительно `expedition_world_test` для мира, `floor_fauna_test` и `monster_floor_test` для заселения, Quick `npc` для поведения. В F5 выбери «Управдом», дважды посети один этаж и сравни память этажа и доступные находки.

Для проверки патрулей и оснащения на жилом этаже используй `raid_content_test`. Нагрузку от навигации и обновления объектов проверяет `perf_runtime_test`.

## Следы событий и расселение патрулей

В обычных секциях InnerRooms выбирает состояние по типу работы, seed и углу блока. [InteriorHistory](../../scripts/expedition/interior_history.gd) задаёт износ материала на экземпляре и оставляет у входа следы без коллизий. Квартиры используют собственное событие. У оранжереи сохраняется особый материал. Состояние не выдаёт добычу и не подменяет события нарядов.

[PatrolDistribution](../../scripts/expedition/patrol_distribution.gd) получает оставшийся бюджет после особых существ, фауны и резерва нарядов. Районы получают группы по очереди. Внутри района приоритет у блоков с несколькими точками. WorksiteLayout ищет точки и в подсобках после расстановки оборудования. Первая особь патрулирует, остальные могут реагировать на следы события. В generation_stats проверяй patrol_districts, patrol_groups, indoor_patrols и patrols.

## Дополнительная мебель квартир

[ApartmentFurnishing](../../scripts/expedition/apartment_furnishing.gd) дополняет основные предметы из каталога наборами [FurnitureVariants](../../scripts/expedition/furniture_variants.gd). Наборы не дублируют типы основной мебели; переносимые предметы получают стабильные ключи памяти. Восстановление позиции откладывается до завершения сборки этажа.


## Рабочие подсобки

[WorksiteVariants](../../scripts/expedition/worksite_variants.gd) содержит 45 профилей для 13 назначений. [WorksitePlan](../../scripts/expedition/worksite_plan.gd) выбирает их отдельным RNG по seed и углу, учитывает вес, стиль и биом. Проходная схема доступна только в северных углах. Варианты задают открытую, сквозную, парную или планировку с боковым коридором, прямоугольную либо Г-образную форму, ряды, встречные банки или периметр и назначение смежной подсобки.

[InnerRooms](../../scripts/expedition/inner_rooms.gd) строит стены и проёмы, [WorksiteLayout](../../scripts/expedition/worksite_layout.gd) размещает оборудование с резервом проходов. Бюджет площади не повышается относительно базовой плотности; исчерпанная зона не получает дополнительные ряды. Предметы и записи используют прежние ключи памяти. Квартиры и особые сюжетные помещения остаются на своих генераторах.

Проверка: `.\tools\run_dev_tests.ps1 -Test worksite_variants_test -Godot <путь-к-Godot>`. Тест проверяет веса, контексты, все профили, четыре схемы, три расстановки, коллизии, проход трёх персонажей, лучи взаимодействия и повторный заход. Для сравнения плотности на одинаковых seed передай Godot `-- --sample`. Сцена [worksite_preview](../../tests/worksite_preview.tscn) сохраняет обзор и детали в `.godot/dev-tests/worksite-stage6/` или в каталог артефактов тест-раннера.

## Уточнение следов и патрулей

[InteriorHistory](../../scripts/expedition/interior_history.gd) выбирает до трёх воспроизводимых вариантов следов для сочетания события и назначения комнаты. Декор берётся из существующих моделей, не создаёт предметов добычи, коллизий или источников света. Для теплицы путь мокрого пола оставлен без этих следов.

[PatrolDistribution](../../scripts/expedition/patrol_distribution.gd) распределяет группы по районам и доступным подкомнатам; [ExpeditionSector](../../scripts/expedition/expedition_sector.gd) исключает вход, особые объекты и жилые блоки из обычных и дополнительных волн. Соседние группы получают помощь по шуму, а не через стены. Это не меняет урон.

Проверки: `interior_history_test` сравнивает старые и новые следы на одинаковых входных данных; `patrol_distribution_test` сравнивает схемы на фиксированных seed; `raid_walk_test` проходит вылазки обычным вводом и проверяет повторяемость при возвращении. `greenhouse_visual_probe` снимает теплицу в Forward+.
