# HUD, окна и камера

[Карта проекта](PROJECT_MAP.md)

## Где менять

| Симптом | Точка входа |
|---|---|
| Выбор роли и рестарт | [role_menu.gd](../../scripts/ui/role_menu.gd) и [цикл](CYCLE.md) |
| Пост, наряд, рапорт | [service_board.gd](../../scripts/ui/service_board.gd) и [Ликвидатор](LIQUIDATOR.md) |
| Ресурсы, подсказка, оружие, лидер | [hud.tscn](../../scenes/hud.tscn), [hud_controller.gd](../../scripts/ui/hud_controller.gd) и [squad_hud_widget.gd](../../scripts/ui/squad_hud_widget.gd) |
| Управдом, состав отряда, задания, день | [warden_overlay.gd](../../scripts/ui/warden_overlay.gd) и [события](EVENTS.md) |
| Выбор этажа | [expedition_overlay.gd](../../scripts/ui/expedition_overlay.gd) и [запуск сектора](EXPEDITION.md) |
| Разговоры, стройка и район | [Жители](RESIDENTS.md), [база](BASE.md), [район](DISTRICT.md) |
| Оружейная и предпросмотр | [armory_overlay.gd](../../scripts/ui/armory_overlay.gd) и [armory_preview.gd](../../scripts/ui/armory_preview.gd) |
| Зум и видимость этажей | [iso_camera_rig.gd](../../scripts/camera/iso_camera_rig.gd) и [building_manager.gd](../../scripts/building/building_manager.gd) |

## Состояние интерфейса

- При начале и завершении рейда проверь `_bind_squad_leader_signals` и `_bind_player`. После `leader_changed` подсказки и `attack_feedback` должны приходить от нового бойца. См. [прицел](combat/feedback.md).
- [backpack_overlay.gd](../../scripts/ui/backpack_overlay.gd) открывается по I в вылазке и ставит дерево на паузу. При зависании сравни `open`, `close` и `_exit_tree`, учитывай проигрыш и диалог. Для содержимого см. [груз](CARGO.md).
- `register_expedition_sector` регистрирует координаты этажа у камеры. `travel_to_floor` и `return_from_travel` отправляют `floor_changed`. В рейде `_on_camera_floor_changed` активирует сектор с совпадающим индексом. Для выбора объектов см. [взаимодействие](PLAYER.md). Для снимков см. [визуальную проверку](VISUAL_TESTING.md).

## Скрытие стен в рейде

[ExpeditionSector](../../scripts/expedition/expedition_sector.gd) передаёт границы из `_sight_bounds` в [BaseSurface.update_wall_fade](../../scripts/building/base_surface.gd). Если исчезает соседняя комната, проверь границы `sight_rooms`, положение лидера в проходе и параметр `room_clip` в [шейдере](../../assets/textures/base_wall.gdshader). После эвакуации проверь тот же ракурс на базе.

## Проверки

Quick `ui` включает `hud_layout_test` и `expedition_floor_selection_test`. Для оружейной отдельно `armory_ui_test`. Для этажей Quick `base`, для скрытия стен `graphics` и отдельно `base_wall_fade_test` или `expedition_wall_fade_test`. В F5 проверь возврат из рейда, масштаб и управление после закрытия окон.
