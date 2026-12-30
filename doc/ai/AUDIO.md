# Звук, окружение и сигналы интерфейса

[Карта проекта](PROJECT_MAP.md)

## Где менять

- [audio_catalog.gd](../../scripts/audio/audio_catalog.gd) хранит `CUES` и строит пути через `asset_path` в [audio](../../assets/audio). [audio_manager.gd](../../scripts/autoload/audio_manager.gd) загружает варианты WAV в `_load_bank`. При ошибке `Missing game sound` сверь ID, число вариантов, имя файла и импорт. Циклическое воспроизведение задаётся в описании звука.
- `play_sfx` отвечает за обычное воспроизведение. Для пространственного `play_at` проверь вариант, активного слушателя, дальность, `_available_world` и `_occluded`.
- Для шагов см. `footstep` и `movement_foley`, для фоновых переходов — `_active_actor`, `_set_ambience` и `_on_phase_changed`. Кнопки подключаются через `node_added` и `_wire_ui`, диалоги — через сигналы открытия и закрытия.

## Связи

Звук события и реакция игрового мира проверяются отдельно. Если противники не реагируют, проследи `emit_noise` в [game_manager.gd](../../scripts/autoload/game_manager.gd) и [восприятие врагов](combat/behavior.md). Если звук неверен только после смены лидера, проверь выбор активного актёра в рейде.

## Проверки

Quick `graphics` дополни `audio_design_test`. `audio_design_master` требует отдельного запуска с GPU по [правилам тестов](../DEV_TESTS.md). В F5 послушай открытие окна, шаги, переход к сирене и звук за стеной. Автоматический прогон без звука не подтверждает слышимый баланс.
