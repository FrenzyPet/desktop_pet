# Иконка Сенеки

В сборке macOS используется **вариант 3 на тёмном фоне**. На 32×32 у него хорошо
видны кисточки на ушах и прищур. Для размера [16×16](Seneca-16.png) рисунок упрощён.

На каждом листе варианты идут слева направо от 1 до 4. Под увеличенными портретами
показаны их версии 32×32.

![Сенека на тёмном фоне](compare.png)

![Сенека на светлом фоне](compare-light.png)

| Вариант | Тёмный фон | Светлый фон | Эскиз |
| --- | --- | --- | --- |
| 1 | [1024×1024](Variants/Seneca-1-1024.png) · [32×32](Variants/Seneca-1-32.png) | [1024×1024](Variants/Seneca-1-light-1024.png) · [32×32](Variants/Seneca-1-light-32.png) | [Исходный рисунок](Drafts/Seneca-1.png) |
| 2 | [1024×1024](Variants/Seneca-2-1024.png) · [32×32](Variants/Seneca-2-32.png) | [1024×1024](Variants/Seneca-2-light-1024.png) · [32×32](Variants/Seneca-2-light-32.png) | [Исходный рисунок](Drafts/Seneca-2.png) |
| 3 | [1024×1024](Seneca.png) · [32×32](Variants/Seneca-3-32.png) | [1024×1024](Seneca-Light.png) · [32×32](Variants/Seneca-3-light-32.png) | [Исходный рисунок](Drafts/Seneca-3.png) |
| 4 | [1024×1024](Variants/Seneca-4-1024.png) · [32×32](Variants/Seneca-4-32.png) | [1024×1024](Variants/Seneca-4-light-1024.png) · [32×32](Variants/Seneca-4-light-32.png) | [Исходный рисунок](Drafts/Seneca-4.png) |

Эскизы созданы в imagegen по спрайту коричневого табби. Для иконок рисунки
доработаны на сетке 32×32 и увеличены без сглаживания. У каждой пары PNG
одинаковые цвета шерсти и глаз, меняется только фон.

Команда `make app` копирует готовый [AppIcon.icns](../../Packaging/AppIcon.icns)
в ресурсы приложения перед подписью. При смене рисунка нужно обновить и этот файл.
