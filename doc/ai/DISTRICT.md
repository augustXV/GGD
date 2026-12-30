# Общины, районные сети и договоры

[Карта проекта](PROJECT_MAP.md)

## Где менять

- [expedition_manager.gd](../../scripts/autoload/expedition_manager.gd) связывает память этажа с `get_floor_communities`, доверием и наймом. [community_world.gd](../../scripts/expedition/community_world.gd) создаёт общины по номеру этажа. В секторе `_install_community_blocks` из [expedition_sector.gd](../../scripts/expedition/expedition_sector.gd) размещает [community_block.gd](../../scripts/expedition/community_block.gd).
- Пропуск и обмен см. в [community_post.gd](../../scripts/expedition/community_post.gd), предложения и работу гостей — в [community_labor.gd](../../scripts/expedition/community_labor.gd). Состояние инженерных узлов ведёт [district_network.gd](../../scripts/expedition/district_network.gd), родство, переселения и договоры — [district_social.gd](../../scripts/expedition/district_social.gd). Управление доступно через [district_overlay.gd](../../scripts/ui/district_overlay.gd) и [district_site_post.gd](../../scripts/expedition/district_site_post.gd).

## Зависимости по дням

- В `GameManager._start_new_day` сначала обновляется сеть, затем общины, затем социальные связи. Для расхождений после поездки проверь идентификатор общины, номер этажа и [момент перехода дня](CYCLE.md).
- Если сломанный узел продолжает снабжать дом, сравни `site_live`, `source_fault`, `raw_supply` и `supply`. Последний учитывает резервы воды и питания. Для базы проверь `home_system_available` и [локальную аварию](BASE.md).
- Различай ремонт узла через `repair_site`, обращение за помощью через `ask_repair` и договор `sign_maintenance`. Для смены состава дома проследи `resettle` и `_move`.

## Наряды и переселение

[service_orders.gd](../../scripts/expedition/service_orders.gd) строит предложения по состоянию общин и районной сети. Если исчез наряд на ремонт, проверь `fault`, `isolated` и результат `discover`. Спасённый гость может переехать через `settle` на [посту](../../scripts/building/liquidator_post.gd) только в активную невраждебную общину. Проверяй состав после повторного входа на этаж и [сдачи рапорта](LIQUIDATOR.md).

## Проверки

Quick `economy` и `base`, для гостей также `npc`, для панели `ui`. Отдельно запусти `community_world_test`, `district_network_test` или `district_social_test` по теме. Сравни снабжение до аварии, во время резерва и после его окончания.
