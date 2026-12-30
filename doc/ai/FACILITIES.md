# Сервисная станция, архив и бетонная баня

[Карта проекта](PROJECT_MAP.md)

## Условия появления

Сначала проверь `build` в [expedition_sector.gd](../../scripts/expedition/expedition_sector.gd) и [память этажа](EXPEDITION.md). Три объекта зависят от разных условий.

| Объект | Условие и код |
|---|---|
| Сервис | `service.install` получает комнату входа и флаг `has_service`. За посты, укрытие и управление отвечает [service_station.gd](../../scripts/expedition/service_station.gd) |
| Архив | При `has_archive` вне `BETONVOROT_BIOME` устанавливается [poveryev.gd](../../scripts/expedition/poveryev.gd). Дела лежат в [poveryev_cases.json](../../data/poveryev_cases.json) |
| Баня | В `BETONVOROT_BIOME` сектор создаёт Демида из [demid.tres](../../data/residents/demid.tres) и устанавливает [beton_bath.gd](../../scripts/expedition/beton_bath.gd) |

## Где менять

- Для запрета операции проверь `prompt` и `operate` станции и `blocked_reason` в [service_circuit.gd](../../scripts/expedition/service_circuit.gd). Для давления, спор и ремонта см. `tick`, `pressure`, `spores` и `repair`. Для защиты во время Самосбора проверь `inside` и `protected`.
- Для архива проверь `operate`, `_dictate`, `_stamp` и `_finish`. Объекты сцены см. в [archive_art.gd](../../scripts/expedition/archive_art.gd) и [archive_post.gd](../../scripts/expedition/archive_post.gd).
- У бани бойца и оформление ведут [bath_fighter.gd](../../scripts/expedition/bath_fighter.gd) и [bath_art.gd](../../scripts/expedition/bath_art.gd). При появлении архива вместо бани проверь выбор биома до изменений оформления.

## Проверки

Для сервиса Quick `economy` и `base` плюс `service_station_test`. Для архива и бани Quick `npc` и `graphics` плюс `archive_test` или `bath_test`. При смене условий появления проверь также `generation` и повторный вход на тот же этаж.

Для моделей Марочного и бойца купальни отдельно запусти `mark_models_test` из группы `graphics`.
