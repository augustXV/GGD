# Груз, рюкзак и физические предметы

[Карта проекта](PROJECT_MAP.md)

## Где менять

- [expedition_manager.gd](../../scripts/autoload/expedition_manager.gd) ведёт `cargo_capacity`, `carried_supplies` и состав `backpack_entries`. Описание предметов см. в [backpack_catalog.gd](../../scripts/expedition/backpack_catalog.gd). [backpack_overlay.gd](../../scripts/ui/backpack_overlay.gd) вызывает `drop_backpack_item`, для повторного подбора проверь [backpack_drop.gd](../../scripts/interactables/backpack_drop.gd).
- Для добычи из ящика начни с [loot_container.gd](../../scripts/interactables/loot_container.gd) и [loot_generator.gd](../../scripts/expedition/loot_generator.gd). У физических объектов проверь [physics_manager.gd](../../scripts/autoload/physics_manager.gd), `spawn_loot` и `_freeze_loot`, у переносимого тяжёлого груза — [heavy_cargo.gd](../../scripts/interactables/heavy_cargo.gd).

## Границы учёта

1. `can_take_cargo` сверяет добавку с `carried_weight`. Помимо припасов учитываются модули, поручения, возвращаемое оружие и дополнительная нагрузка. При отказе проверь, что предмет остался доступен.
2. Вне вылазки `collect_supplies` передаёт набор на склад. В рейде после проверки вместимости `ammo` и `meds` сразу идут в EconomyManager, остальные припасы остаются в рюкзаке. Для полевых затрат `spend_field_resources` проверяет весь набор в `carried_supplies`.
3. При устаревшем списке проверь `cargo_changed`. Для потери груза сравни успешную [эвакуацию и abort](combat/raid.md), для предметов заявок — [отдельный запас](EVENTS.md).

## Проверки

Quick `economy`, `ui` для рюкзака. Дополнительно `backpack_test` и `cargo_lift_visual_test` для внешнего вида подъёмника. В F5 подбери, выброси и повторно подбери предмет. После возврата проверь однократное зачисление.
