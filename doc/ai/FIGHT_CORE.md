# Боевая система · Fight Core

[Карта проекта](PROJECT_MAP.md) · [Текущее состояние](CURRENT_STATE.md) · [Проверки](../DEV_TESTS.md).
GGD, Godot 4.8. Игрок управляет одним активным бойцом, отряд до трёх; система общая для базы/рейда и F6-полигона.

## Управление и правила
- ЛКМ — атака; текущий автоматический переход к ближнему бою при пустом запасе, поломке или отсутствии оружия сохранён.
- R/P — перезарядка/снятие клина и полевой ремонт в рейде; F — фонарь, I — рюкзак, SPACE — взаимодействие/лифт.
- Tab/1–3 — смена лидера; Shift+1–3 — выбор ведомого; Z — следовать, X — удерживать, H — охранять, C — взаимодействовать, V — отход к выходу, G — поиск (если рядом подходящий слизевик, только химия).
- Все атаки проходят через `PlayerController.request_attack(source, aim)`. Источник PLAYER/SQUAD_AI; `attack_block_reason` проверяет доступность, владельца ввода, cooldown и BUSY. Пауза/диалог, раненый/оглушённый/занятый тяжёлым грузом боец не атакует.
- `_attack_cooldown` принадлежит актёру; переключение лидера/экипировки не сбрасывает интервал. AI использует тот же таймер с множителем 1.45. `_attack_committing` исключает повтор из синхронных сигналов.
- `Armory.prepare_result` → `CombatRules.fire_outcome/resolve_melee` → `AttackResult` + `attack_action_id` (один принятый акт). Типизированные причины отказа (SERVICE, HOT, BROKEN, JAMMED, EMPTY и др.); не повторять resolve из UI/AI.
- `Armory` — единственный владелец ID/экипировки, деталей, износа, жара, обслуживания, запасов по калибрам и потерянных предметов. Обычные патроны/медикаменты в EconomyManager; `WeaponConfig` у каждого актёра дублируется.
- `CombatRules` проверяет этаж, препятствия/LOS, ближайшую доступную цель ближнего боя. Союзник и обычный житель блокируют без урона; AI отказывается до расхода, ручная дальняя атака при препятствии расходует один раз.
- `ShotEffects.present`, ActorVisual/HeldWeaponVisual, AudioManager и `attack_feedback`/HUD — только представление результата. Контакт не гарантирует урон (особенно слизевик); нет глобального hitstop.
- `GameManager.combat_rng` независим от генератора и косметики, F6 задаёт seed. Контролируемые команды воспроизводимы, полная Godot physics — нет. Счётчики ray/nav и core resolve включаются только при профилировании.

## Жизненные состояния и AI
- `PlayerController.get_life_state()`: ACTIVE/DOWNED/RESCUED/DEAD. HP ограничен [0,max]; обычное лечение не поднимает DOWNED. Гибель Управдома — game over.
- DOWNED у ведомого: 90с, стабилизация за 1 мед даёт +60с (+75с Марине при флаге полевой хирургии). Переноска имеет взаимные ссылки; гибель переносчика их очищает. Таймер/смерть/потеря учитываются однократно.
- `SquadManager` определяет лидера/выбор/приказ. `SquadMateAI` держит FOLLOW/HOLD/GUARD/INTERACT/RETREAT и служебные DRIVE/CARRY_DUO; явные действия/отход не прерываются автономной атакой. FOLLOW/HOLD/GUARD могут защищаться.
- Поиск пути: реальная навигация, LOS, ограниченные повторные попытки, без продавливания стены; недоступное взаимодействие возвращает FOLLOW. Старое восстановление отрыва >40м сохранено.
- `PossessedEnemy`: видимая цель важнее старого шума, последнее известное место/поиск/патруль, предупреждение до атаки (~0.25с внутри прежнего интервала), повторная проверка LOS/дистанции; пауза до следующего действия.
- `SlimeneekEnemy`: контакт/Фон, предупреждение, пауза; обычный урон не убивает, химия/огонь по штатным правилам. `LampovikEnemy` реагирует на свет. `MonsterSenses` — общие проверки и временные блокировки.

## Рейд и последствия
- `ExpeditionManager.start_destination/start_expedition` создаёт сектор и отряд; `_transitioning_raid` резервирует вход/выход/abort до сигналов: один расход топлива, одна сдача груза/событие. Повторный idle abort — no-op.
- Обычные боеприпасы/меды доступны сразу; остальной груз в рюкзаке до успешной эвакуации. Pickup резервируется до сигналов, при отказе откатывается; открытый ящик хранит pending, поднятые находки запоминаются.
- SPACE у выхода: первый вызов предупреждает о раненых/принятых жителях вне зоны, повтор подтверждает оставление. Укрытие ПУ-01 защищает от SAMOSBOR, эвакуация в SAMOSBOR запрещена.
- Раненый у лифта/переносчик в пределах 6м → RESCUED; оставленный → DEAD/потеря экипировки. Armory.lose/recover/finish хранит потерянное оружие по номеру этажа; возвращённое оружие не назначается автоматически. Abort не сдаёт груз, живой Управдом возвращается на базу.
- `floor_memories`, открытые контейнеры, предметы, отчёт, владельцы и последствия живут в текущей сессии. Повторные поездки проверены; полное сохранение на диск и индивидуальная судьба каждого обычного врага между поездками не реализованы/не доказаны.

## Где менять
| Задача | Файлы |
|---|---|
| Ввод, время действия, HP, состояния | [PlayerController](../../scripts/player/player_controller.gd), [SquadManager](../../scripts/expedition/squad_manager.gd), [SquadMateAI](../../scripts/expedition/squad_mate_ai.gd) |
| Разрешение атаки и данные оснащения | [CombatRules](../../scripts/combat/combat_rules.gd), [Armory](../../scripts/autoload/armory.gd), [каталог](../../scripts/combat/armory_catalog.gd), [WeaponConfig](../../scripts/resources/weapon_config.gd) |
| Враги и восприятие | [PossessedEnemy](../../scripts/npc/possessed_enemy.gd), [SlimeneekEnemy](../../scripts/npc/slimeneek_enemy.gd), [LampovikEnemy](../../scripts/npc/lampovik_enemy.gd), [MonsterSenses](../../scripts/npc/monster_senses.gd) |
| Обратная связь | [ShotEffects](../../scripts/combat/shot_effects.gd), [ActorVisual](../../scripts/visual/actor_visual.gd), [HUD](../../scripts/ui/hud_controller.gd), [Squad HUD](../../scripts/ui/squad_hud_widget.gd), [EnemyNameplate](../../scripts/visual/enemy_nameplate.gd) |
| Цикл/рейд/лут | [GameManager](../../scripts/autoload/game_manager.gd), [ExpeditionManager](../../scripts/autoload/expedition_manager.gd), [выход](../../scripts/expedition/expedition_exit.gd), [drop](../../scripts/interactables/backpack_drop.gd), [свет](../../scripts/expedition/raid_lighting.gd) |

## Проверки и запуск
- **F6:** открыть [dev_fight.tscn](../../scenes/dev_fight.tscn) → F6 → Create/reset scenario. Seed, 1–3 бойца, 0–20 врагов, тип/стена/дверь/аномалия, HP/запасы/Фон/свет/фаза; F2 панель. Это отдельный временный сектор без настоящей эвакуации/постоянных наград.
- **F5:** [main_test.tscn](../../scenes/main_test.tscn) → обычный лифт → номер этажа → бой/отход → лут/раненый → выход → повторная поездка. Для запуска в редакторе и реального рейда не подменять F5 полигоном.
- Точки входа тестов: `fight_core_baseline_test` (полигон), `fight_core_action_test` (ввод), `fight_core_resolve_test` (LOS/расход), `fight_core_state_test` (ранения), `fight_core_behavior_test` (AI), `fight_core_feedback_test` (HUD), `fight_core_raid_test` (реальный F5), `fight_core_acceptance_test` (RNG/100 команд/10 F5 поездок), `fight_core_perf_test` (явный GPU профиль).
```powershell
.\tools\run_dev_tests.ps1 -Subsystem npc -NoGpu
.\tools\run_dev_tests.ps1 -Test fight_core_raid_test -NoGpu
.\tools\run_dev_tests.ps1 -Test fight_core_acceptance_test -NoGpu
```
- Для UI/груза — Quick ui/economy; точечные `armory_test`, `shot_monster_test`, `backpack_test`, `service_station_test`, `raid_lighting_test`, `hud_layout_test`. GPU запускать с изолированным APPDATA, по [DEV_TESTS](../DEV_TESTS.md); 48-прогонный perf — только явный запуск (~32мин). Full редко по явному запросу/релизу, не автоматически.
- Проверены 47/47 F5 рейд, 34/34 GPU acceptance, Quick NPC/UI/economy 9/6/5; 48/48 нагрузочных прогонов Forward+, исторический HUD failure исправлен. Нативные GPU startup crashes есть; VSync wall-p95 ≤16.7мс не закрыт, ручной плейтест не выполнен. Матрица измерялась при параллельной работе над моделью; не заявлять строгую межревизионную parity.

## Не менять без согласования
P0: auto melee fallback, автономия отряда, блокирование союзником/нейтральным (сейчас без friendly damage). P1: цена/время спасения, тяжесть и редкость боя. Не ребалансировать по синтетической нагрузке; сначала ручной плейтест. P2: полный save/load, память каждого врага, новые семейства/боссы. История и сценарий ручной проверки — локально `.nikita/fight_core/stage8.md`.
