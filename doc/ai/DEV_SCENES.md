# Песочница и предпросмотр

[Карта проекта](PROJECT_MAP.md)

## Выбор сцены

F6 запускает открытую сцену. Выбери минимальную сцену, в которой есть нужная механика.

| Задача | Сцена и код | Дополнение к Quick |
|---|---|---|
| Пересобрать тестовое окружение | [dev_sandbox.tscn](../../scenes/dev_sandbox.tscn) → [dev_sandbox.gd](../../scripts/dev_sandbox.gd), `_fresh_world` и `rebuild` | `dev_sandbox_test` |
| Проверить комнату и ракурс | [room_preview.tscn](../../scenes/room_preview.tscn) → [room_preview.gd](../../scripts/expedition/room_preview.gd), `rebuild` и `_frame_room` | `modular_room_preview_test` |
| Проверить биом | [dev_greenhouse.tscn](../../scenes/dev_greenhouse.tscn) → [dev_greenhouse.gd](../../scripts/dev_greenhouse.gd), `_initialize` и `rebuild` | `dev_greenhouse_test` |
| Воспроизвести столкновение | [Боевой полигон](combat/README.md#запуск) | `fight_core_baseline_test` входит в Quick |

## Проверки

Для первых трёх сцен Quick `generation` и `ui`, при изменениях изображения также `graphics`. Для боя Quick `npc`. При исправлении пересборки повтори её дважды и проверь отсутствие объектов предыдущего запуска.

Сохрани параметры воспроизведения и [сравнимые кадры](VISUAL_TESTING.md). Для переходов между базой и сектором, наград и повторных поездок пройди [маршрут F5](combat/README.md#запуск) через выбор роли. F6 в [main_test.tscn](../../scenes/main_test.tscn) обходит [меню](../../scenes/role_menu.tscn) и не проверяет создание поста.
