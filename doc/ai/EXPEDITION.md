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
