# Карта «Фрегат» (PvP, sci-fi low poly) для Godot 4

## В Cosmato

Это `fregat_f`, импортированный из `frigate_godot_map.rar`. Запуск из **Играть → Создать сервер**; сцена для редактора — `res://game/maps/fregat_f/fregat_f.tscn`. Сцены перенесены в каталог игры с обновлёнными ссылками, геометрия и коллизии сохранены. Адаптер упорядочивает точки появления и разворачивает игроков к середине крыла. На динамические тени солнца действует графический пресет игры.

## Состав
- `fregat_f.tscn`: готовая карта (геометрия, коллизии, свет, окружение, точки появления).
- `prefabs/sector.tscn`: одно крыло карты, на карте стоит 4 раза с поворотом на 90°.
- `prefabs/center.tscn`: центральная арена и купол.
- `prefabs/crate_a.tscn`, `crate_b.tscn`, `container.tscn`: укрытия с коллизией, можно расставлять заново.
- `models/*.gltf` + `models/textures/`: модели и текстуры (albedo, normal, ORM, 1024 px).
- `models/space.gltf`: планета и астероиды за окнами.
- `sky/space_panorama.png`: звёздное небо.

## Размеры
- Около 37 x 37 м, 2 уровня. 1 единица = 1 м.
- Нижний пол: y = 0. Верхняя палуба: y = 3.2. Высота прохода под палубой: 2.8 м.
- Ступени: 0.2 м высота, 0.35 м глубина. Коллизия лестниц сделана пандусом.
- Перила: 1.1 м.

## Точки появления
8 узлов `Marker3D` в `SpawnPoints`, смотрят в центр карты (ось -Z).
Группы: `spawn_point` (все), `spawn_upper`, `spawn_lower`.

```gdscript
var points := get_tree().get_nodes_in_group("spawn_point")
var p: Marker3D = points.pick_random()
player.global_transform = p.global_transform
```

## Коллизии
Все `StaticBody3D` на слое 1 (по умолчанию). Формы простые: боксы и выпуклые многогранники.

## Проверка

```sh
godot --headless --path . --editor --import
godot --headless --path . --fixed-fps 60 --script res://tools/maps/check_fregat_f.gd
```

Тест проверяет точки появления реальной капсулой игрока, периметр и потолок лучами, коллизии ящиков, движение вверх и вниз по четырём лестницам.
