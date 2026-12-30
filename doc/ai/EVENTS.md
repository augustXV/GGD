# События базы, поручения и обучение

[Карта проекта](PROJECT_MAP.md)

## Где менять

[base_event_manager.gd](../../scripts/autoload/base_event_manager.gd) подписан на `expedition_started`, `expedition_ended` и `day_started`. Виды событий см. в [base_event_catalog.gd](../../scripts/building/base_event_catalog.gd) и [base_event_catalog_data.tres](../../data/base_event_catalog_data.tres). [base_event_marker.gd](../../scripts/interactables/base_event_marker.gd) ведёт к осмотру улики, [base_event_overlay.gd](../../scripts/ui/base_event_overlay.gd) показывает выбор.

## Путь события

Памятка относится к Управдому. При `GameManager.liquidator` обработчики начала рейда, возврата и начала дня в `BaseEventManager` пропускают события жилого блока. Задания поста описаны в [нарядах](LIQUIDATOR.md).

1. Для отсутствующего события проверь `available_kinds`, `_has_required_residents`, `open_event` и `_roll_event`. Для улик в секторе проверь `_spawn_clues` и `inspect_clue`.
2. У предметов поручений отдельный учёт. `collect_item` и `mark_container_taken` связаны со сбором, `_on_raid_ended` переносит привезённые предметы из `carried_items` в `request_stock`. При прерывании проверь `discard_raid_cargo` и [общий груз](CARGO.md).
3. Для выбора сравни `can_resolve`, `preview_reward` и `resolve_event`. Изменения применяет `_apply_effects`. Проверь удаление события и маркеров после решения.
4. Ограничения на [жителя](RESIDENTS.md) см. в `restricted_reason` и `is_training_busy`. Обучение проходит через `start_training`, `_advance_training` и `cancel_training`.

## Проверки

Quick `economy`, `base` и `ui` включают `base_events_test`. При изменении каталога проверь `content_data_test`. В F5 сравни возврат с предметом и прерванную поездку, проверь доступность решения и однократную выдачу награды.
