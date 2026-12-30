# Визуальная проверка

[Карта проекта](PROJECT_MAP.md) · [Свет](LIGHTING.md) · [Правила тестов](../DEV_TESTS.md)

| Задача | Как запустить | Что видно |
|---|---|---|
| Управдом | F5 → [меню ролей](../../scenes/role_menu.tscn) → Управдом | Жилой блок, штатный лифт, модель `upravdom` |
| Ликвидатор | F5 → [Ликвидатор](LIQUIDATOR.md) → закрыть доску по Esc | Участковый пост, Командир в костюме `hazmat` |
| Игровая камера оранжереи | F6 → [dev_greenhouse.tscn](../../scenes/dev_greenhouse.tscn) | Сектор, персонаж, HUD, питание и лифт |
| Другой профиль или биом | F6 → [dev_sandbox.tscn](../../scenes/dev_sandbox.tscn) | Настраиваемая вылазка |
| Отдельная комната | F6 → [room_preview.tscn](../../scenes/room_preview.tscn) | Одиночный модуль, свой свет, поворот и масштаб |

В [пресете оранжереи](../../scripts/dev_greenhouse.gd) выбраны GREENHOUSE, Deep и сид 78533. Нажми **Create / reset expedition**. Проверь строку планировщика. WASD перемещает персонажа, SPACE у выходного лифта возвращает на базу. Для другой раскладки попробуй 54001 и 54006.

## Управдом

[PlayerController](../../scripts/player/player_controller.gd) создаёт визуал в `VisualPivot`. [ActorVisual.person](../../scripts/visual/actor_visual.gd) выбирает [upravdom.glb](../../assets/characters/upravdom.glb) для игрока без данных и Управдома без именного профиля. Именные профили имеют приоритет. Для Командира с `is_warden` см. [выбор модели](ART.md#персонаж-и-оружие). Жора использует `warden.glb`, Громов — `swat.glb`.

- Рост 1,80 м, модель смотрит по +Z до разворота в `ActorVisual`. Сохраняй исходные материалы и [атлас](../../assets/characters/upravdom_Upravdom_Albedo.png).
- [WardenPose](../../scripts/visual/warden_pose.gd) корректирует позу после клипа только у Управдома. Для каждого семейства из [каталога](../../scripts/combat/armory_catalog.gd) задай в `GRIPS` смещение от центра плеч, точку левой руки на модели и углы в градусах. Кисти следуют за `DisplayGrip` и `DisplaySupport` с учётом отдачи [HeldWeaponVisual](../../scripts/visual/held_weapon_visual.gd). При замене рига сохрани обе цепочки рук, `Palm`, `Fingers`, `Tips` и ноги с `Foot` для сторон .R и .L.
- Для `Run` скорость клипа зависит от фактического горизонтального перемещения. `STRIDE` задаёт путь за полный цикл, `STANCE` — долю цикла на опоре. Позиция и поворот опорной стопы фиксируются в мировых координатах. Тест измеряет смещение обеих стоп при 5 и 8,25 м/с.
- Клипы `Idle`, `Walk`, `Run`, `Attack`, `Death`, `Crouch`, `CrouchWalk`. При наличии обоих клипов приседа контроллер переключает их по скорости и сохраняет масштаб тела.
- После импорта запусти `.\tools\run_dev_tests.ps1 -Subsystem npc -Test actor_visual_test`. Для кадров базы и вылазки открой [actor_visual_test.tscn](../../tests/actor_visual_test.tscn) и нажми F6. При ручном запуске кадры сохраняются в `.godot/characters_base_preview.png` и `.godot/characters_raid_preview.png`.
- Для проверки обеих ладоней и смены оружия запусти `.\tools\run_dev_tests.ps1 -Subsystem graphics -Test held_armory_visual_test`. Для кадров отряда используй F6 в [held_armory_visual_test.tscn](../../tests/held_armory_visual_test.tscn). Сравнивай контакты в сигнале `skeleton_updated`, пока видна итоговая поза.

Сравни семь силуэтов при одном направлении персонажа и размере камеры 14. Для стыков и хвата сними крупный план. `HeldWeaponVisual` включает `compact` при размере камеры от 12 или расстоянии свыше 35 м.

## Воспроизводимый кадр

- Для сравнения сохрани профиль, сид, режим дня, планировщик, ячейку комнаты, локальную позицию, угол, зум, разрешение и состояние щитка. Повтори при тех же настройках. Обзорные кадры подписывай отдельно.
- [dev_greenhouse_test.gd](../../tests/dev_greenhouse_test.gd) на GPU перемещает персонажа в главный зал к локальной точке (21, 0.12, 19), ждёт стабилизации камеры и сохраняет один `greenhouse_playable.png`. Проверки проходов выполняет [greenhouse_test](../../tests/greenhouse_test.gd).
- Для другой комнаты используй игровую сцену. При автоматизации ищи комнату по `get_center_cell()`, `room_style` и `inner_zones`, переводя позицию через `room.to_global()`. Перед чтением кадра дождись `RenderingServer.frame_post_draw`. Образец управления персонажем находится в тесте выше.

## Проверки и артефакты

```powershell
.\tools\run_dev_tests.ps1 -Subsystem generation
.\tools\run_dev_tests.ps1 -Test dev_greenhouse_test
```

Первая команда включает `greenhouse_test`. Вторая явно выбирает тест игровой сцены, у которого в [манифесте](../../tools/dev_tests.json) задано `quick: false`. Обе команды работают без GPU. Если нужен именно снимок, можно запустить одну сцену напрямую в отдельном профиле Windows.

```powershell
$godot = 'D:\godot\Godot_v4.8-stable_win64_console.exe'
$out = Join-Path $PWD ('.godot/greenhouse-captures/' + [guid]::NewGuid().ToString('N'))
$profileDir = New-Item -ItemType Directory -Force -Path (Join-Path $out 'profile')
$oldAppData, $oldArtifacts = $env:APPDATA, $env:GGD_TEST_ARTIFACTS
try {
    $env:APPDATA = $profileDir.FullName
    $env:GGD_TEST_ARTIFACTS = $out
    & $godot --path . --resolution 1280x720 --log-file "$out/godot.log" res://tests/dev_greenhouse_test.tscn
    if ($LASTEXITCODE -ne 0) { throw "Godot exit $LASTEXITCODE" }
    Get-Item -LiteralPath "$out/greenhouse_playable.png" -ErrorAction Stop
} finally {
    $env:APPDATA, $env:GGD_TEST_ARTIFACTS = $oldAppData, $oldArtifacts
}
```

У штатного runner отчёт лежит в `.godot/dev-tests/<run>/summary.json`, логи и `artifacts/` — в папке конкретного теста. [TestArtifacts](../../tests/test_artifacts.gd) использует существующий каталог `GGD_TEST_ARTIFACTS`. Для первичного отбора смотри миниатюры, оригиналы сохраняй отдельно от кэша.
