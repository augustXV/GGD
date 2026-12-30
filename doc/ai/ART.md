# Модели, материалы и статический декор

[Карта проекта](PROJECT_MAP.md)

## Где менять

- [actor_visual.gd](../../scripts/visual/actor_visual.gd) выбирает персонажа через `person`, присоединяет модель через `mount` и применяет материал в `_apply_skin`. Для Управдома см. [позу и проверку модели](VISUAL_TESTING.md#управдом), для оружия — [held_weapon_visual.gd](../../scripts/visual/held_weapon_visual.gd) и [описание ассетов](../ARMORY_VISUAL_ASSETS.md).
- [prop_visual.gd](../../scripts/visual/prop_visual.gd) выбирает путь по ключу в `model_path`. Для масштаба, центра и ориентации проверь `mount_path` и `facing`. Для [оранжереи](GREENHOUSE.md) есть отдельный корень моделей.
- [period_pbr.gd](../../scripts/building/period_pbr.gd) связывает текстуры с материалами пола и стен. См. [wall_material_library.gd](../../scripts/building/wall_material_library.gd) и [каталог материалов](../POLYHAVEN_MATERIALS.md). Для затемнения сравни [свет](LIGHTING.md) при одинаковой камере.

## Если объект пропал

Сначала проверь импорт и модель до объединения. Затем сравни `_eligible`, `_plain_path` и `_opaque` в [static_decor_batch.gd](../../scripts/expedition/static_decor_batch.gd). Для объединения проверяются группы декора и непрозрачный StandardMaterial3D. При пропаже отдельных граней см. [coplanar_face_cleanup.gd](../../scripts/building/coplanar_face_cleanup.gd), при смене ракурса — [скрытие стен](UI.md).

## Проверки

Quick `graphics` включает `period_art_test`, `static_decor_batch_test` и `raid_material_cache_test`. Дополнительно `actor_visual_test` и `named_skin_test` для людей, `prop_import_check` и `prop_integration_test` для предметов, `coplanar_cleanup_test` для граней. Для приёмки сравни [кадры](VISUAL_TESTING.md) с одинаковым seed и ракурсом.
