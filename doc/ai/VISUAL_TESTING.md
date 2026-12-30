# Визуальная проверка

[Карта проекта](PROJECT_MAP.md) · [Свет](LIGHTING.md) · [Правила тестов](../DEV_TESTS.md)

| Задача | Как запустить | Что видно |
|---|---|---|
| Обычная игра | F5 → [main_test.tscn](../../scenes/main_test.tscn) | База и штатный путь в вылазку |
| Игровая камера оранжереи | F6 → [dev_greenhouse.tscn](../../scenes/dev_greenhouse.tscn) | Сектор, персонаж, HUD, питание и лифт |
| Другой профиль или биом | F6 → [dev_sandbox.tscn](../../scenes/dev_sandbox.tscn) | Настраиваемая вылазка |
| Отдельная комната | F6 → [room_preview.tscn](../../scenes/room_preview.tscn) | Одиночный модуль, свой свет, поворот и масштаб |

В [пресете оранжереи](../../scripts/dev_greenhouse.gd) выбраны GREENHOUSE, Deep и сид 78533. Нажми **Create / reset expedition**. Проверь строку планировщика. WASD перемещает персонажа, SPACE у выходного лифта возвращает на базу. Для другой раскладки попробуй 54001 и 54006.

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
