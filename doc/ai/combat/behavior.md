# Отряд и враги

[Бой и запуск](README.md) · [Карта](../PROJECT_MAP.md)

## Команды и автономия

- Tab/1–3 — смена лидера; Shift+1–3 — выбор ведомого; Z — следовать, X — удерживать, H — охранять, C — взаимодействовать, V — отход к выходу, G — поиск (если рядом подходящий слизевик, только химия).
- [SquadManager](../../../scripts/expedition/squad_manager.gd) определяет лидера/выбор/приказ. [SquadMateAI](../../../scripts/expedition/squad_mate_ai.gd) держит FOLLOW/HOLD/GUARD/INTERACT/RETREAT и служебные DRIVE/CARRY_DUO; явные действия/отход не прерываются автономной атакой. FOLLOW/HOLD/GUARD могут защищаться.
- Поиск пути: реальная навигация, LOS, ограниченные повторные попытки, без продавливания стены; недоступное взаимодействие возвращает FOLLOW. Старое восстановление отрыва >40м сохранено.

Начни с `_find_nearest_enemy` и `_process_tactical_aim_and_combat` в SquadMateAI. Для атаки ведомого используй [общую проверку действий](damage.md). Изменения автономии согласуй заранее.

## Восприятие и атаки врагов

[PossessedEnemy](../../../scripts/npc/possessed_enemy.gd), [SlimeneekEnemy](../../../scripts/npc/slimeneek_enemy.gd), [LampovikEnemy](../../../scripts/npc/lampovik_enemy.gd), [MonsterSenses](../../../scripts/npc/monster_senses.gd)

- `PossessedEnemy`: видимая цель важнее старого шума, последнее известное место/поиск/патруль, предупреждение до атаки (~0.25с внутри прежнего интервала), повторная проверка LOS/дистанции; пауза до следующего действия.
- `SlimeneekEnemy`: контакт/Фон, предупреждение, пауза; обычный урон не убивает, химия/огонь по штатным правилам. `LampovikEnemy` реагирует на свет. `MonsterSenses` — общие проверки и временные блокировки.

## Проверки

Quick `npc` включает `fight_core_behavior_test`, `monster_behavior_test` и `squad_orders_test`. При изменении взаимодействий оружия с монстрами дополнительно запусти `.\tools\run_dev_tests.ps1 -Test shot_monster_test`. На полигоне F6 проверь поведение за стеной и выполнение приказа при появлении цели.
