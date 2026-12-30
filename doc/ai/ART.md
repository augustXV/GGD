# Модели, материалы и статический декор

[Карта проекта](PROJECT_MAP.md)

## Где менять

- [actor_visual.gd](../../scripts/visual/actor_visual.gd) выбирает персонажа через `person`, присоединяет модель через `mount` и применяет материал в `_apply_skin`. Для Управдома см. [позу и проверку модели](VISUAL_TESTING.md#управдом), для оружия — [held_weapon_visual.gd](../../scripts/visual/held_weapon_visual.gd) и [описание ассетов](../ARMORY_VISUAL_ASSETS.md).
- [prop_visual.gd](../../scripts/visual/prop_visual.gd) выбирает путь по ключу в `model_path`. Для масштаба, центра и ориентации проверь `mount_path` и `facing`. Для [оранжереи](GREENHOUSE.md) есть отдельный корень моделей.
- [period_pbr.gd](../../scripts/building/period_pbr.gd) связывает текстуры с материалами пола и стен. См. [wall_material_library.gd](../../scripts/building/wall_material_library.gd) и [каталог материалов](../POLYHAVEN_MATERIALS.md). Для затемнения сравни [свет](LIGHTING.md) при одинаковой камере.

## Персонаж и оружие

- В [меню ролей](../../scripts/ui/role_menu.gd) Командир получает `is_warden`. При выборе модели учитывается и `GameManager.liquidator`. Управдом использует `upravdom` с авторской текстурой и [двуручной позой](../../scripts/visual/warden_pose.gd). Командир и призывники поста используют `hazmat` с окраской материала. Для проверки костюма одного `is_textured` недостаточно.
- [armory_weapon_model.gd](../../scripts/visual/armory_weapon_model.gd) строит 11 узлов из каталога. Три общих меша задают скруглённые панели, выпуклые детали и ободки. В `compact` сохраняются крупные силуэты семи семейств и до 15 мешей на штатную сборку. Для текстур см. `SURFACES`, для стыков — `_profile`. При изменении длины проверь `TIPS`, маркер `DisplayFront` и центр [предпросмотра](../../scripts/ui/armory_preview.gd).
- Для модульной сборки запусти `armory_visual_test`, для обеих ладоней — `held_armory_visual_test`. Отдельный `weapon_asset_check` проверяет импорт GLB из манифеста оружия и самопал.

## Если объект пропал

Сначала проверь импорт и модель до объединения. Затем сравни `_eligible`, `_plain_path` и `_opaque` в [static_decor_batch.gd](../../scripts/expedition/static_decor_batch.gd). Для объединения проверяются группы декора и непрозрачный StandardMaterial3D. При пропаже отдельных граней см. [coplanar_face_cleanup.gd](../../scripts/building/coplanar_face_cleanup.gd), при смене ракурса — [скрытие стен](UI.md).

## Проверки

Quick `graphics` включает `object_visibility_test`, `period_art_test`, `static_decor_batch_test` и `raid_material_cache_test`. Дополнительно `actor_visual_test` и `named_skin_test` для людей, `prop_import_check` и `prop_integration_test` для предметов, `coplanar_cleanup_test` для граней. Для приёмки сравни [кадры](VISUAL_TESTING.md) с одинаковым seed и ракурсом.

Настенный декор проверяет `wall_attachment_test`, оформление жилого сектора — `residential_art_pilot_test`, материалы на GPU — `polyhaven_visual_probe`. Для сравнения этажей используй `floor_visual_regression` и [правила съёмки](VISUAL_TESTING.md).
