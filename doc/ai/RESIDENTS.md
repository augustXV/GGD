# Жители, работа и диалоги

[Карта проекта](PROJECT_MAP.md)

## Где менять

- [resident_data.gd](../../scripts/resources/resident_data.gd) и [residents](../../data/residents) задают данные жителей. Состояние ведёт [resident_controller.gd](../../scripts/npc/resident_controller.gd). Назначение специальности и отдых идут с доски [warden_overlay.gd](../../scripts/ui/warden_overlay.gd).
- `_process_daily_routine`, `_process_work` и `_process_aux_work` отвечают за поведение на базе. Для жилья см. `set_home` и `_rest_at_housing`, для паники и превращения — `_check_crises`. Итог дня по группе рассчитывает [resident_interactions.gd](../../scripts/npc/resident_interactions.gd).
- [resident_interactable.gd](../../scripts/npc/resident_interactable.gd) и `open_conversation` запускают разговор. Реплики лежат в [dialogues.json](../../data/dialogues.json), обработка выбора в [dialogue_manager.gd](../../scripts/autoload/dialogue_manager.gd), отображение в [dialogue_overlay.gd](../../scripts/ui/dialogue_overlay.gd).

## Что проверить при отказе

- `can_join_expedition` учитывает усталость, отдых, панику, превращение, смену оружейной, обучение, участие в рейде и ограничения [событий](EVENTS.md). Запрос отдыха освобождает станцию и отменяет тренировку.
- `settle_planned_work` проверяет `last_work_day`, доступность жителя, специальность и станцию на том же этаже. Для проблем с маршрутом проверь `can_reach_work` и [доступ в крыло](BASE.md). Для результата смены см. [производство](ECONOMY.md).
- `is_choice_available` проверяет флаг и минимальный рассудок. В `select_choice` отдельно проверяется оплата и применяются последствия. `next_dialogue` меняет текущую реплику жителя. Для зависшего управления проверь `close_dialogue` и `is_dialogue_active`.

## Сопровождение в наряде

Для жителя с меткой `service_follower` проверь [подсказку и взаимодействие](../../scripts/npc/resident_interactable.gd), затем [полевое задание](../../scripts/expedition/service_field.gd). При поиске пропавшего специалиста проверь его ID после [возврата](combat/raid.md#вылазка-с-поста). Сценарий `search` в [проверке нарядов](LIQUIDATOR.md#проверки) проверяет отсутствие дубликатов.

## Проверки

Quick `npc` для поведения, `ui` для реплик, `economy` для данных. Дополнительно `dialogue_quest_test` и `household_test`. В F5 проверь недоступный выбор, повторный разговор и возврат управления после закрытия.
