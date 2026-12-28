При работе с проектом обновляй граф перед анализом и после изменений исходников, сцен и тестов. Используй его для поиска связей и проверяй найденные зависимости в коде.

В PowerShell из корня проекта

    & "$env:LOCALAPPDATA/GraphifyGGD/Scripts/python.exe" tools/graphify_godot.py
    .\tools\Graphify.cmd explain residential_layout.gd

Если отдельная GraphifyGGD venv отсутствует, используй уже установленный `D:/python/python.exe tools/graphify_godot.py` (или `tools/Graphify.cmd`, который поддерживает этот путь). Не устанавливай зависимости для обычной проверки.

Для генерации и дизайна уровней применяй скиллы level-design и procedural-gen. Учитывай рекомендации Agend.md.

## Проверки разработки

После обычной правки запускай `tools/run_dev_tests.ps1` в режиме Quick (по умолчанию), с `-Subsystem` затронутой подсистемы. Полный `-Mode Full` запускай редко: перед релизом, после крупного межсистемного рефакторинга или по явному запросу владельца на полную проверку. Не запускай Full автоматически ни после каждого изменения, ни при завершении обычной задачи. Подробные команды и правила: [doc/DEV_TESTS.md](doc/DEV_TESTS.md).
Команды из корня проекта:
    .\tools\run_dev_tests.ps1 -Subsystem generation
    .\tools\run_dev_tests.ps1 -Mode Full
Подсистемы: generation, economy, base, npc, ui, graphics. F5 — scenes/main_test.tscn; F6 — открытая сцена scenes/dev_sandbox.tscn (песочница) или scenes/room_preview.tscn (предпросмотр комнаты).
