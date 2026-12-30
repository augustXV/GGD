# Склад, квота и производство

[Карта проекта](PROJECT_MAP.md)

## Где менять

[economy_manager.gd](../../scripts/autoload/economy_manager.gd) хранит ресурсы и модули. Начальные значения и параметры квоты см. в [default_economy_config.tres](../../data/default_economy_config.tres). [production_station.gd](../../scripts/interactables/production_station.gd) ведёт очередь смены. [game_manager.gd](../../scripts/autoload/game_manager.gd) отвечает за `base_forecast`, `daily_fuel_cost` и `_consume_daily_upkeep`.

## Что влияет на баланс

Квота и расчёт смен ниже относятся к Управдому. Для Ликвидатора проверь [смену на посту](CYCLE.md#ликвидатор-и-рестарт) и [награду за рапорт](LIQUIDATOR.md#от-наряда-до-награды).

- `add_bundle` ограничивает запас вместимостью по каждому ключу. `try_spend` проверяет весь набор перед списанием. HUD получает `resources_changed`. Для строймодулей есть отдельные `has_module` и `spend_module`. См. также [поручения](EVENTS.md) и [груз](CARGO.md).
- `_queue_shift` проверяет снабжение и списывает `effective_input_cost` при заказе. `projected_output` даёт прогноз, `complete_shift` выдаёт результат при переходе дня. При расхождении проверь `_network_factor`, улучшение помещения и лимит склада.
- `submit_quota_item` меняет прогресс. `check_quota_day` пропускает первый день, неактивную квоту и дни вне границы цикла. Сначала фиксируется исход в BaseEventManager, затем применяются награда или санкции.
- Для расхода пищи проверь состав группы в `_start_new_day`. Участники вылазки, гостевые работники и жители сектора исключены из списка содержания базы. См. [порядок фаз](CYCLE.md).

## Проверки

Quick `economy`. Для сравнения активного управления и запущенной базы запусти одну сцену с двумя разными ID через `-Test` — `base_economy_active` и `base_economy_neglect`. В F5 сравни запасы до заказа, после оплаты и на следующий день с учётом содержания.
