# Звуки и лицензии

Звуки RoomLink используют открытые записи и процедурные эффекты. Собственные эффекты генерируются скриптом [`tools/synth_sounds.py`](tools/synth_sounds.py). Записи подготавливаются скриптом [`tools/prepare_combat_audio.py`](tools/prepare_combat_audio.py) в моно PCM 44,1 кГц.

Лицензия звуков и скрипта генерации: **CC0 1.0** (общественное достояние, <https://creativecommons.org/publicdomain/zero/1.0/>).

| Игровые файлы | Запись и автор | Лицензия |
| --- | --- | --- |
| `gunshot_0..2`, `gunshot_far`, `automatic_0..3`, `automatic_far` | A_42P, A_34P, C_28P, D_24P. Бен Ящак, Брайан Нельсон, Кевин Херас и Мэттью Нэнни. [The Free Firearm Sound Library](https://opengameart.org/node/21826) | CC0 |
| `explosion`, `blast_echo` | Dynamite with sensor.wav, Listener. [Dynamite sound effect](https://opengameart.org/content/dynamite-sound-effect) | CC0 |
| `mag_eject`, `mag_insert`, `slide_rack` | reload.wav, zer0_sol. [Handgun Reload Sound Effect](https://opengameart.org/content/handgun-reload-sound-effect) | CC0 |

| Файлы | Назначение |
| --- | --- |
| `gunshot_0..2` | выстрел пистолета: щелчок, удар, механика затвора, короткий хвост |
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
| `pain_*`, `breath_heavy` | вскрик от ранения, тяжёлое дыхание при кровопотере (петля) |
| `ui_click` | нажатие кнопки меню |

Для пересборки сначала выполни `python3 tools/synth_sounds.py assets/sounds`, затем `python3 tools/prepare_combat_audio.py "Prepared SFX Library" "Dynamite with sensor.wav" reload.wav assets/sounds`. После этого импортируй ресурсы в Godot.
