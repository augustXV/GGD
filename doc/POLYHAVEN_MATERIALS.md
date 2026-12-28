# Материалы окружения — Poly Haven (28.12.2026)

Источники: [Poly Haven Textures](https://polyhaven.com/ru/textures), [лицензия CC0](https://polyhaven.com/license), [официальный API](https://polyhaven.com/our-api). Файлы получены с официального CDN по метаданным API; размер и MD5 каждого скачанного JPG проверены. Не используются платные ассеты.

## Карты и назначение

Все наборы — 1024×1024 (1K), исходные JPG: `assets/textures/polyhaven/<id>_{albedo,normal,roughness}.jpg`. Normal — OpenGL, без инверсии Y. Albedo — sRGB; normal/roughness — линейные данные. 42 карты, 14 наборов. Импорт: VRAM BC/S3TC, mipmaps, анизотропное сглаживание. Мебельный шпон использует albedo и матовый лак; normal/roughness этого набора сохранены как исходники, не подключены к GLB без гарантированных тангентов.

| Набор (CC0) | Размер повтора | Назначение |
|---|---:|---|
| [Herringbone parquet](https://polyhaven.com/a/herringbone_parquet) | 3,4 м | `parquet`: жилые комнаты, потёртый паркет ёлочкой |
| [Old linoleum flooring 01](https://polyhaven.com/a/old_linoleum_flooring_01) | 1,99 м | `living`: старый геометрический линолеум |
| [Wood floor worn](https://polyhaven.com/a/wood_floor_worn) | 2 м | `boards`: изношенные доски как визуальный вариант жилого пола |
| [Terrazzo tiles](https://polyhaven.com/a/terrazzo_tiles) | 2 м | `hall`: серый мозаичный пол, приглушённый цвет |
| [Floor tiles 08](https://polyhaven.com/a/floor_tiles_08) | 1,5 м | `kitchen`, керамические стены `wall_base_mushroom_tile` |
| [Interior tiles](https://polyhaven.com/a/interior_tiles) | 1,9 м | `bath`, светло-зелёная керамика `wall_base_medbay_mint` |
| [Square floor](https://polyhaven.com/a/square_floor) | 2 м | `cold`: холодный каменный кафель, голубоватый оттенок |
| [Concrete floor worn 001](https://polyhaven.com/a/concrete_floor_worn_001) | 3 м | `workshop`, бетонные панели; сухой потёртый бетон |
| [Concrete floor painted](https://polyhaven.com/a/concrete_floor_painted) | 2 м | `storage`: крашеный изношенный бетон |
| [Concrete floor damaged 01](https://polyhaven.com/a/concrete_floor_damaged_01) | 5 м | `ruins`, разрушенные и сухие стены Бетонворота; отдельный влажный слой для `wall_exp_mold` |
| [Painted plaster wall](https://polyhaven.com/a/painted_plaster_wall) | 2 м | Микрорельеф и шероховатость обоев, побелки, двухцветной масляной краски |
| [Blue metal plate](https://polyhaven.com/a/blue_metal_plate) | 2,5 м | Окрашенный индустриальный металл, двери, технические секции |
| [Rusty painted metal](https://polyhaven.com/a/rusty_painted_metal) | 2,2 м | Ржавый рифлёный металл, вентиляция и технические варианты |
| [Rosewood veneer 02](https://polyhaven.com/a/rosewood_veneer_02) | 1 м исходник | Шпон авторской мебели, старый матовый лак. Только цвет на GLB |

## Интеграция

- `scripts/building/period_pbr.gd` — общая таблица соответствий ID/масштаб/roughness/normal; кэш текстур; fallback на прежний авторский материал.
- `wall_material_library.gd`, `base_surface.gd` — общие материалы на базе, вылазках и уникальных помещениях. Исходные ID сохранены; отдельные `wall_exp_ruined_dry` (сухой бетон, без плесени), `wall_exp_mold` (влажность/органика) разделяют лор Бетонворота и заражённых помещений. Слой влажности не меняет геометрию.
- `base_floor.gdshader`, `base_wall.gdshader`, `period_pbr.gdshaderinc` — метрические UV, карта микрорельефа с тангентным базисом для процедурных UV, физическая шероховатость; контраст износа по координатам мира. На обоях и масляной краске основной цвет — оригинальные советские рисунки, фотоскан добавляет рельеф. Стеклоблоки используют прежний отдельный шейдерный путь. AO не подключён отдельным сэмплом: существующее освещение и тени плюс карты нормалей/шероховатости достаточно для этого масштаба.
- `rogue_base_builder.gd`, `residential_layout.gd`: только визуальный выбор паркета/досок/линолеума посредством стабильного хеша уже существующего сида/адреса, без нового RNG-вызова и изменения audio_surface.
- `expedition_room_layout.gd`: лорный выбор сухой/заражённой поверхности, сохранены тип помещения, материал-финиш для коллизий и RNG. `prop_visual.gd`: шпон авторской мебели; существующие модели, эмаль, покраска и текстуры сторонних ассетов сохранены.
- Ничего не меняется в планировках, количествах объектов, коллизиях, системе света, механике, балансе. Скрытие стен и теневая геометрия фонаря не менялись.
- Не использовать normal map на авторских GLB без тангентов: реальный Forward+ дважды завершился 0xc0000374 при попытке подключения карт к таким материалам, после исключения этого пути рендер восстановился. Карты стен/полов проверяются отдельным шейдером, не зависящим от UV GLB.

## Проверки

Тестовый сид базы 12345, экспедиция 54320 от базы 54321, GTX 1070, Forward+, 1200×800. Сравнительные исходные снимки: `.godot/poly_before_base_*_12345.png`, итоговые: `.godot/poly_after_base_*_12345.png`. Реальный свет/зум: `tests/polyhaven_visual_probe.tscn`. Исходный FPS: `.godot/polyhaven_before_fps.log`; итоговый FPS: `.godot/polyhaven_final_fps.log`.

### Итог FPS (шесть 3-секундных проб на каждом запуске, без VSync)

| Прогон | Среднее FPS по 6 пробам | Диапазон FPS проб | Среднее p95 кадра |
|---|---:|---:|---:|
| До, исходный | 105,35 | 93,43–110,60 | 12,29 мс |
| После, до оптимизации микрорельефа | 99,07 | 94,39–105,09 | 13,81 мс |
| Итог, прогон 1 | 98,31 | 88,14–107,59 | 12,83 мс |
| Итог, прогон 2 | 144,37 | 113,16–172,23 | 9,07 мс |

В обоих итоговых прогонах: 13 822 MeshInstance3D, 305 room_equipment, 250 raid_worksites, 1476 room_dressing, 109 field_supplies, 15 shift_logs, 52 passage_furniture — те же числа, что до изменений. Без удаления объектов или упрощения геометрии. Используются общие карты, mipmaps, сжатие VRAM и плавное ослабление normal на дальних mip-уровнях; вместо производных тангентный базис вычисляется по известным осям. Замеры на работающем пользовательском ПК сильно варьируются: первый итоговый запуск на 6,7% ниже исходного, повтор выше исходного. Устойчивое падение либо гарантированный прирост FPS по этим измерениям не установлены. Полные логи: `.godot/polyhaven_final_fps_opt.log`, `.godot/polyhaven_final_fps_repeat.log`.

### Регрессии

- 435 PASS headless: period_art 79, smoke 173, base_wall_fade 30, wall_attachment 16, expedition_layout 79, bath 46, room_dressing 12; 2 прогона по 200 сидов без ошибок. Геометрия в обоих прогонах: digest 3741239743; декор 3571515158; 200 уникальных планировок. Реальный тест всех биомов и маршрутов прошёл.
- 123 PASS в реальном Forward+: period_art 79, flashlight_wall 9, expedition_wall_fade 11, raid_lighting 14, prop_integration 10. Повтор после оптимизации: flashlight 9, expedition_wall 11, 7 визуальных кадров (зумы 10/14/36; люстра, люминесцентная лампа, аварийная лампа, темнота, фонарь), без ошибок. Проверка света: прирост яркости перед стеной 0,328; за стеной 0,0.
- Сравнение базы в тех же ракурсах и при том же сиде: `.godot/GGD_PolyHaven_before_after.png`. Световые кадры и стеклоблоки: `.godot/GGD_PolyHaven_lighting.png`.

### Изменённые файлы

- `scripts/building/period_pbr.gd`, `wall_material_library.gd`, `base_surface.gd`, `rogue_base_builder.gd`;
- `scripts/expedition/expedition_room_layout.gd`, `residential_layout.gd`; `scripts/visual/prop_visual.gd`;
- `assets/textures/base_floor.gdshader`, `base_wall.gdshader`, `period_pbr.gdshaderinc`, `polyhaven/` (42 JPG и их import sidecar, 20,8 MB исходников);
- `tests/period_art_test.gd`, `tests/polyhaven_visual_probe.gd`, `tests/polyhaven_visual_probe.tscn`;
- `doc/POLYHAVEN_MATERIALS.md`, `doc/README.md`.

Не менялись `Agend.md`, `AGENTS.md`, `doc/LORE.md`, существующие GLB или проектные настройки света. Не проводился долгий ручной плейтест всех этажей; целевые тесты и визуальные пробы выполнены.


## Визуальные исправления после обратной связи (28.12.2026)

- Полы больше не используют XZ-UV на вертикальном срезе: боковины закрыты отдельной читаемой фактурой бетона. Серая бессюжетная текстура терраццо на базе заменена смешением PBR и авторской карты с мозаичными швами, у технического бетона возвращены швы и износ. Ближний mip bias −0,5 плавно отключается на дальнем плане; выцветшие обои получили небольшой геометрический принт с антиалиасингом. 
- В жилых ячейках видимое основание под полупролётами заполнено до отметки −1,90 м; ступени и пандусы тоже текстурированы. Исходная верхняя отметка и физические BoxShape остаются неизменными. У конструктивного пола отключён distance cull, включая Купальню. Проверено 556/556 поверхностей, 136/136 совпадений верхов перекрытий и коллизий. Геометрия генерации на 200 сидах сохраняет digest 3741239743, декор 3571515158.
- Убрана искусственная маска в raid_lighting, скрывавшая светильники около камеры/отряда. Модели и активные источники сохраняются при 10/14/36. У существующего ближайшего теневого источника заменён искажающий dual paraboloid на cube, настроен bias; за визуально скрытой непрозрачной стеной прирост яркости 0,0 против +0,465 перед стеной. Точный исходный ракурс светового следа не удалось повторить. Не добавлены новые теневые источники.
- Ускорено построение: индекс копланарных граней, создание SurfaceTool только при действительно перекрытой грани, кеш границ повторяющихся GLB. До/после: Forward+ 1200×800 seed 54320 первый кадр 3736→3026 мс, навигация готова 4052→3349 мс (−17,3%); sync 3489→2799 мс. 1748 отсечённых граней и 6620 навигационных полигонов совпадают; +8 визуальных оснований под перекрытиями, количество мебели и геометрия маршрутов сохранены. Headless чистая генерация 1747→1120 мс, coplanar 744→158 мс. Реальный замер в `tests/raid_load_probe.tscn`; логи `.godot/raid_load_gpu_before.log`, `.godot/raid_load_final_integrated.log`.
- Финально 320 headless PASS (floor visual 17, smoke 173, period 79, base wall 30, lighting 21) и 200 уникальных сидов; дополнительные 18 проверок coplanar/props PASS; 45 Forward+ PASS (лампы 21, cube-тень 4, фонарь 9, стены вылазки 11), плюс визуальные кадры двух реальных сцен. Сравнение `.godot/GGD_Floor_Lamp_Fix.png`. Изменены `base_floor.gdshader`, `base_wall.gdshader`, `period_pbr.gd`, `base_surface.gd`, `wall_material_library.gd`, `residential_layout.gd`, `bath_art.gd`, `raid_lighting.gd`, `coplanar_face_cleanup.gd`, `prop_visual.gd` и соответствующие тесты. Полноценный длительный плейтест всех этажей не проводился.
