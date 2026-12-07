# RoomLink: работа с репозиторием

Сначала прочитай [AGENT.md](AGENT.md) и нужный пункт [ROADMAP.md](ROADMAP.md). Правила пуша, рабочих веток и отметок в родмапе в AGENT.md.

- Один проект Godot 4.7.2. Начинай новые задачи от актуального `main`; не дублируй физику, сеть или игровой код для телефона.
- `python tools/dev.py pc` и `python tools/dev.py phone` запускают разные интерфейсы из одного дерева. Мобильное управление и раскладка в `game/mobile/`, общее меню и HUD в `game/ui/`.
- До пуша: `python tools/dev.py check`; для сетевых или общих изменений также `python tools/dev.py check --network`. В Actions дождись обеих сборок. Предпросмотр на ПК и loopback не заменяют реальный телефон, Android-клавиатуру и игру по Wi-Fi.
- Меняй `GAMEPLAY_PROTOCOL` в `game/network/lan_discovery.gd` только если новый протокол, RPC или данные акторов несовместимы со старым билдом. Номер Android-сборки обновляется отдельно в `export_presets.cfg`.
