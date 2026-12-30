# Атака и ранения

[Бой и запуск](README.md) · [Карта](../PROJECT_MAP.md)

## Где менять

| Задача | Файлы |
|---|---|
| Ввод, время действия, HP, состояния | [PlayerController](../../../scripts/player/player_controller.gd), [SquadManager](../../../scripts/expedition/squad_manager.gd), [SquadMateAI](../../../scripts/expedition/squad_mate_ai.gd) |
| Разрешение атаки и данные оснащения | [CombatRules](../../../scripts/combat/combat_rules.gd), [Armory](../../../scripts/autoload/armory.gd), [каталог](../../../scripts/combat/armory_catalog.gd), [WeaponConfig](../../../scripts/resources/weapon_config.gd) |

## Один запрос на атаку

- ЛКМ — атака; текущий автоматический переход к ближнему бою при пустом запасе, поломке или отсутствии оружия сохранён.
- Все атаки проходят через `PlayerController.request_attack(source, aim, cursor)`. Источник PLAYER/SQUAD_AI; `attack_block_reason` проверяет доступность, владельца ввода, cooldown и BUSY. Пауза/диалог, раненый/оглушённый/занятый тяжёлым грузом боец не атакует.
- `_attack_cooldown` принадлежит актёру; переключение лидера/экипировки не сбрасывает интервал. AI использует тот же таймер с множителем 1.45. `_attack_committing` исключает повтор из синхронных сигналов.
- `Armory.prepare_result` → `CombatRules.fire_outcome/resolve_melee` → `AttackResult` + `attack_action_id` (один принятый акт). Типизированные причины отказа (SERVICE, HOT, BROKEN, JAMMED, EMPTY и др.); не повторять resolve из UI/AI.
- `CombatRules` проверяет этаж, препятствия/LOS, ближайшую доступную цель ближнего боя. Союзник и обычный житель блокируют без урона; AI отказывается до расхода, ручная дальняя атака при препятствии расходует один раз.

Согласуй изменения автоматического перехода к ближнему бою и блокировки союзниками. Распределение урона веера описано в [оружии](weapons.md), индикация контакта — в [эффектах](feedback.md).

## Состояния бойца

- `PlayerController.get_life_state()`: ACTIVE/DOWNED/RESCUED/DEAD. HP ограничен [0,max]; обычное лечение не поднимает DOWNED. Управдом и Командир имеют признак `is_warden`. При смертельном уроне оба сразу завершают игру, даже если ими временно управляет ИИ.
- DOWNED у ведомого: 90с, стабилизация за 1 мед даёт +60с (+75с Марине при флаге полевой хирургии). Переноска имеет взаимные ссылки; гибель переносчика их очищает. Таймер/смерть/потеря учитываются однократно.

В `_die` вызов `mark_dead()` защищает от повторной смерти и смерти после спасения. Он обнуляет HP и скорость, блокирует ввод, снимает временные боевые состояния и освобождает груз и переносимого бойца. Текст завершения зависит от роли. Проверь оба пути в [контроллере](../../../scripts/player/player_controller.gd) и [отряде](../../../scripts/expedition/squad_manager.gd).

В SquadMateAI проверь `enter_downed`, `try_stabilize` и пару `pickup_downed_mate` / `drop_carried_mate`. Цену и время спасения меняй по согласованию. Судьбу раненого у выхода определяет [эвакуация](raid.md).

## Проверки

Quick `npc`. Для ввода и отображения состояний также `ui`. Точечно через `.\tools\run_dev_tests.ps1 -Test fight_core_action_test` проверяй ввод и блокировки. Для LOS и расхода выбери `fight_core_resolve_test`, для ранений и переноски — `fight_core_state_test`.
