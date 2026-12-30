# База, комнаты и расширение крыла

[Карта проекта](PROJECT_MAP.md)

## Где менять

- При выборе «Управдом» в основной сцене остаётся `Floor_Base` из [floor_rogue.tscn](../../scenes/building/floor_rogue.tscn). [building_floor.gd](../../scripts/building/building_floor.gd) ведёт системы и навигацию. [rogue_base_builder.gd](../../scripts/building/rogue_base_builder.gd) строит помещения, [floor_layout_generator.gd](../../scripts/building/floor_layout_generator.gd) заполняет слоты через `_generate_rogue_contents` и `setup_new_wing`.
- Виды комнат и цены см. в [base_room_catalog.gd](../../scripts/building/base_room_catalog.gd) и [base_room_catalog_data.tres](../../data/base_room_catalog_data.tres). [apartment_overlay.gd](../../scripts/ui/apartment_overlay.gd) передаёт выбор в [apartment_slot.gd](../../scripts/interactables/apartment_slot.gd). Обстановка — [room_dressing.gd](../../scripts/building/room_dressing.gd) и [home_furnishing.gd](../../scripts/building/home_furnishing.gd).

## Строительство и доступ

- `build` проверяет возможность постройки. Унаследованная комната пропускает обычную оплату. Для улучшения `request_upgrade` требует дневную фазу вне рейда, модуль и ресурсы. Эффект применяет `_complete_upgrade` по сигналу `day_started`, уже после [расчёта смены](CYCLE.md). Проверь [выработку станции](ECONOMY.md).
- [base_expansion_gate.gd](../../scripts/interactables/base_expansion_gate.gd) проверяет `can_expand_wing` для стороны и этапа. После `expand_rogue_wing` проверь слоты и `rebuild_wing_navigation`. Если житель не проходит в готовое крыло, проверь `work_accessible`, изоляцию и ремонт в [home_wing_service.gd](../../scripts/interactables/home_wing_service.gd).
- Для аварий проверь `damage_system` и `repair_system` этажа, [system_panel.gd](../../scripts/interactables/system_panel.gd) и [районное снабжение](DISTRICT.md). Если этаж исчез после лифта, см. [камеру](UI.md).

## Проверки

Для гермодвери после возврата запусти `base_door_return_test` из Quick `base`. Для стоимости также запусти Quick `economy`. Дополнительно `base_geometry_test` для границ, `base_movement_test` для проходов, `home_wing_test` для крыла, `household_test` для жилья. В F5 проверь однократное применение улучшения на следующий день.
