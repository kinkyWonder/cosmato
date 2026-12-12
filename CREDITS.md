# Звуки и лицензии

Звуки Cosmato используют открытые записи и процедурные эффекты. Собственные эффекты генерируются скриптом [`tools/synth_sounds.py`](tools/synth_sounds.py). Записи подготавливаются скриптом [`tools/prepare_combat_audio.py`](tools/prepare_combat_audio.py) в моно PCM 44,1 кГц.

Лицензия звуков и скрипта генерации: **CC0 1.0** (общественное достояние, <https://creativecommons.org/publicdomain/zero/1.0/>).

| Игровые файлы | Запись и автор | Лицензия |
| --- | --- | --- |
| `explosion`, `blast_echo` | Dynamite with sensor.wav, Listener. [Dynamite sound effect](https://opengameart.org/content/dynamite-sound-effect) | CC0 |
| `mag_eject`, `mag_insert`, `slide_rack` | reload.wav, zer0_sol. [Handgun Reload Sound Effect](https://opengameart.org/content/handgun-reload-sound-effect) | CC0 |

| Файлы | Назначение |
| --- | --- |
| `gunshot_0..2`, `automatic_0..3`, `rifle_0..2` и их дальние варианты | оригинальные игровые звуки трёх видов оружия |
| `dry_fire` | щелчок без патрона |
| `explosion`, `blast_echo` | взрыв шашки с низким гулом, отражение от стен |
| `tinnitus` | звон в ушах при контузии (петля) |
| `step_walk_*`, `step_run_*`, `step_crouch_*` | шаги: ходьба, бег, присед и ползание на коленях |
| `jump`, `land` | прыжок и приземление |
| `mag_release`, `mag_eject`, `mag_insert`, `slide_rack`, `mag_drop` | перезарядка и падение магазина |
| `casing_0..2` | звон гильзы о пол |
| `pickup`, `item_drop`, `throw` | подбор, падение и сброс предмета, бросок шашки |
| `fuse`, `charge_bounce` | горящий фитиль (петля), удар шашки о пол |
| `hit_body_*`, `hit_wall_*` | попадание в тело и в стену |
| `pain_*` | вскрик от ранения |
| `ui_click` | нажатие кнопки меню |

Для пересборки сначала выполни `python3 tools/synth_sounds.py assets/sounds`, затем `python3 tools/prepare_combat_audio.py "Prepared SFX Library" "Dynamite with sensor.wav" reload.wav assets/sounds`. Последним запусти `python3 tools/synth_cosmato_revision.py assets/sounds`: он создаёт текущие шаги, выстрелы и взрыв. После этого импортируй ресурсы в Godot.

## Шаги и направление звука

Новые моно-эффекты `sole_deck_*`, `sole_gravel_*`, `sole_wood_*` и `sole_slide` синтезированы специально для Cosmato, CC0 1.0. Сэмплы сторонних игр не использовались. Для пересборки: `python3 tools/synth_surfaces.py` (NumPy и SciPy). Три варианта для каждого материала, основная подошва для плитки, разная скорость звука шага при беге и в приседе. Площадка определяется по форме коллизии непосредственно под ногой.

Технические источники: [AudioStreamPlayer3D](https://docs.godotengine.org/en/stable/classes/class_audiostreamplayer3d.html) (панорама источника, предел дальности и фильтр), [AudioEffectCapture](https://docs.godotengine.org/en/stable/classes/class_audioeffectcapture.html) (сравнение энергии реальных каналов микшера). Это стереопанорама с фильтрацией за преградой и за спиной, не имитация индивидуальной HRTF.

## Solar Drift: оригинальные ресурсы

Модели Helix и Wisp, кристаллы, цветы, текстуры палубы и камня в `assets/drift/` созданы для Cosmato. Исходник: `tools/maps/forge_drift.py`. Повторный экспорт в чистом сеансе Blender 4.3: `blender --background --factory-startup --python tools/maps/forge_drift.py` (перезаписывает эти шесть ресурсов). Авторские синтетические эффекты `helix`, `wisp`, их дальние варианты и `pulse_ready` воспроизводятся командой `python tools/drift_sounds.py`. Новые карты строятся в движке из `game/maps/drift/`.


## Новая геометрия

Общая библиотека `assets/orbit/orbit.glb` создана процедурно для Cosmato в Blender. Для воспроизведения запусти `blender --background --factory-startup --python tools/build_orbit.py` из корня проекта и заново импортируй проект в Godot. Существующие модели сохранены как основа анимаций, скелета и точек крепления. Новые меши и шейдеры не требуют внешних дополнений при запуске.

Анимация почтовых вагончиков на Parcel и скатов на Lagoon задаётся внутри движка. Оригинальные модели вагончика, почтового ящика, ската и коралла в assets/orbit/outposts.glb собраны в Blender 4.3 через Blender MCP. Воспроизведение без MCP: `blender --background --factory-startup --python tools/build_outposts.py`.
