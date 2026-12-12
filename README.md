# Desktop Pet

Настольный питомец-тамагочи для macOS. Питомца зовут **Сенека** — это кот-мудрец породы мейн-кун.
Он живёт поверх рабочего стола, созерцает, наблюдает за тобой, иногда срывается в охоту на курсор,
и за ним нужно ухаживать — кормить, гладить, играть.

Личный проект, разрабатывается без спешки. Сейчас — **M1 «Сенека на экране»**.

## Документы

| Файл | Что внутри |
|---|---|
| [docs/VISION.md](docs/VISION.md) | Что мы делаем и что не делаем, границы MVP |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Стек, слои, ключевые решения и их причины |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Этапы с декомпозицией на задачи — **текущий план работы** |
| [docs/IDEAS.md](docs/IDEAS.md) | Бэклог идей после MVP |

## Запуск

Нужен macOS 15+ и Swift 6 (хватает Command Line Tools, полный Xcode не обязателен).

```bash
make run     # собрать и запустить
make app     # собрать dist/DesktopPet.app с локальной подписью ad-hoc
make test    # тесты ядра и оболочки
make format  # отформатировать код
```

После `make app` приложение можно открыть из Finder или командой `open dist/DesktopPet.app`.
В Dock иконки нет. По центру у нижнего края рабочей области сидит пиксельный кот.
Пока это пробный спрайт 64×48 с увеличением вдвое. Он остаётся поверх обычных окон и
в полноэкранных Spaces. Клики мимо силуэта, например над хвостом, проходят в окно под ним.
Выход — через 🐾 в меню-баре.

### Взять на руки

Зажми левую кнопку на Сенеке и перенеси его мышью. Он свесит лапы, а активное приложение
сохранит фокус. Отпусти кнопку — Сенека упадёт, приземлится на лапы и сядет на новом месте.
Можно поймать его в полёте или прервать прогулку. За края рабочей области он не выходит.

Перетаскивание работает при обычном запуске и с `-OverlayWalkTo`. В режиме предпросмотра
`-OverlayClip` и при замерах с положительным `-OverlayFPS` оно отключено.

### Окрас и глаза

По умолчанию Сенека рыжий с янтарными глазами. Окрас (`-OverlayCoat ginger` или `silver`)
и глаза (`-OverlayEyes amber` или `green`) выбираются независимо на время запуска.
Флаги можно сочетать с анимациями. Закрывай приложение через 🐾 между запусками.

```bash
open dist/DesktopPet.app --args -OverlayEyes green
open dist/DesktopPet.app --args -OverlayCoat silver
open dist/DesktopPet.app --args -OverlayCoat silver -OverlayEyes green -OverlayClip lieDown
```

### Прогулка к точке

Флаг `-OverlayWalkTo X` задаёт одну прогулку от центра рабочей области. X — координата
под лапами в точках от левого края основного экрана. Сенека поворачивается к цели,
встаёт, идёт со скоростью 48 точек в секунду и садится. Дальше он
снова моргает и шевелит хвостом. Если цель за краем, весь кадр останется в рабочей
области с учётом Dock.

```bash
open dist/DesktopPet.app --args -OverlayWalkTo 0      # до левого края
open dist/DesktopPet.app --args -OverlayWalkTo 900    # до точки
open dist/DesktopPet.app --args -OverlayWalkTo 10000  # до правого края
```

Для прогулки направление выбирается по цели. Предпросмотр `-OverlayClip` и замеры
с положительным `-OverlayFPS` имеют приоритет над прогулкой.

### Проверка анимаций

При обычном запуске Сенека сидит, иногда медленно моргает и подёргивает кончиком хвоста.
Первое моргание — через 3–4,5 секунды. Между движениями бывают паузы до 16 секунд.

Флаг `-OverlayClip` показывает только выбранный клип из
[манифеста](Sources/DesktopPet/Sprites/animations.json). Разовый клип оставляет кота
в конечной позе. Для неподвижного кота укажи `-OverlayClip sit`.

```bash
open dist/DesktopPet.app --args -OverlayClip blink       # моргнуть
open dist/DesktopPet.app --args -OverlayClip tailTwitch  # дёрнуть кончиком хвоста
open dist/DesktopPet.app --args -OverlayClip walk        # шагать на месте
open dist/DesktopPet.app --args -OverlayClip held        # свесить лапы
open dist/DesktopPet.app --args -OverlayClip fall        # поза в полёте
open dist/DesktopPet.app --args -OverlayClip land        # приземлиться
open dist/DesktopPet.app --args -OverlayClip lieDown     # лечь буханкой
open dist/DesktopPet.app --args -OverlayClip sitUp       # подняться
open dist/DesktopPet.app --args -OverlayClip loaf -OverlayFlip YES  # отразить буханку
```

Без `-OverlayFPS` или при значении ≤ 0 SpriteKit встаёт на паузу, когда картинка неподвижна.
Положительное число задаёт целевую частоту кадров и отключает автоматические
микродвижения для замеров. При значении 60 включается тестовое
движение вдоль экрана.

```bash
open dist/DesktopPet.app --args -OverlayFPS 15  # неподвижный кот
open dist/DesktopPet.app --args -OverlayFPS 60  # тестовое движение
```

## Структура

```
Sources/PetCore/      логика питомца: потребности, поведение, время. Без UI, под тестами
Sources/DesktopPet/   оболочка macOS: окна, рендер, ввод, меню-бар
Tests/PetCoreTests/   тесты ядра
Tests/DesktopPetTests/ тесты ввода, манифеста, спрайтов и палитры
docs/                 видение, архитектура, роадмап, идеи
```
