# Игрок, движение и взаимодействие

[Карта проекта](PROJECT_MAP.md)

## Где менять

[player_controller.gd](../../scripts/player/player_controller.gd) обрабатывает действия, движение и выбор объекта. См. [default_player_config.tres](../../data/default_player_config.tres), InputMap в [project.godot](../../project.godot) и добавление действий в `_ensure_sprint_action` и `_ensure_crouch_action`. Смена лидера идёт через [squad_manager.gd](../../scripts/expedition/squad_manager.gd).

При гибели игрока начни с `take_damage`, `_die` и `mark_dead`. Проверь [состояния бойца](combat/damage.md#состояния-бойца) и сообщение о завершении для выбранной роли. При проблеме с хватом сверь [модель и позу](ART.md#персонаж-и-оружие).

## Диагностика

- Нет управления — сравни `_can_act` и `can_player_input`. Помимо общих запретов проверь `is_input_locked`, лидерство и состояние раненого. При смене бойца проверь [перепривязку HUD](UI.md).
- Сбой движения — проверь `_handle_movement`, `set_crouching`, `_check_sprint_door_bash`, нагрузку и шаги в `_handle_footsteps`. Для заражения см. `add_contamination`, `cleanse_contamination` и `_handle_contamination`.
- Неверная подсказка — `_refresh_interaction` собирает тела и области зоны, требует `interact` и `get_prompt_text`, учитывает расстояние и направление. Скрытый или уже переносимый тяжёлый груз исключается. После изменения текста проверь `_notify_prompt_updated` в [interactable_base.gd](../../scripts/interactables/interactable_base.gd) и `_set_current_interactable` у игрока.
- Стрельба и ранения описаны в [боевой системе](combat/damage.md), модель — в [визуальной проверке](VISUAL_TESTING.md#управдом).

## Проверки

Quick `npc`, при изменениях подсказки также `ui`. Для перемещения отдельно `base_movement_test`. В F5 встань между двумя объектами, развернись и проверь соответствие подсказки действию. После диалога и смены лидера убедись, что ввод получает один боец.
