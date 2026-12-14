<div align="center">

<img src="Docs/icon.png" width="128" alt="Ramus">

# Ramus 3.0 для macOS

**Моделирование бизнес-процессов в нотациях IDEF0 и DFD — нативное приложение для Mac на Apple silicon**

**Русский** · [English](README.en.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [中文](README.zh.md)

[Скачать Ramus 3.0](https://github.com/Alkury/ramus/releases/latest) · Версия для macOS — tg [@alkury](https://t.me/alkury)

</div>

---

Ramus 3.0 — полностью переписанный на Swift и SwiftUI [Ramus](https://github.com/Vitaliy-Yakovchuk/ramus)
Виталия Яковчука для macOS 27. Программа открывает и сохраняет те же файлы `.rsf`, что и Ramus для
Windows/Java, поэтому курсовые, лабораторные и рабочие модели продолжают работать.

## Возможности

- **Диаграммы IDEF0, DFD и DFDS** с оригинальной логикой Ramus: трассировка стрелок, туннели, тильды,
  декомпозиция, добавление и удаление уровня, стрелки между диаграммами, рамка IDEF0 (автор, проект,
  «используется в», статус, контекст).
- **«Как в оригинале»** — одним нажатием показывает диаграммы точно так же, как Ramus для Windows.
  Удобно, когда работу проверяет преподаватель.
- **Классификаторы:** дерево элементов, атрибуты всех типов, формулы, проекции (матрицы связей),
  версии данных, 1002 встроенные иконки, импорт и экспорт классификаторов между моделями, Excel.
- **Отчёты и графики**, хранящиеся в модели, с экспортом в PDF, Word и HTML.
- **Печать** — каждая диаграмма на отдельном листе; экспорт в PDF и SVG.
- **Командная работа:** подключение к серверу Ramus или общий доступ к модели прямо с вашего Mac;
  пользователи, группы и права на классификаторы.
- **ИИ-агенты (MCP):** `ramus-mcp` позволяет Claude и другим MCP-клиентам строить модели через
  инструменты — работы, стрелки, декомпозицию, классификаторы — без скриншотов.
  Подробнее: [Docs/MCP.md](Docs/MCP.md).
- Интерфейс на русском, украинском и английском; светлая и тёмная тема; масштаб жестом на трекпаде.

## Установка

1. Скачайте `Ramus-3.0.1-arm64.dmg` со страницы [релизов](https://github.com/Alkury/ramus/releases).
2. Откройте его и перетащите **Ramus** в «Программы».
3. Приложение не нотаризовано Apple: при первом запуске нажмите на него правой кнопкой и выберите
   **«Открыть»**.

Подключение ИИ-агента (Claude Code):

```bash
claude mcp add ramus -- /Applications/Ramus.app/Contents/MacOS/ramus-mcp
```

## Сборка из исходников

Нужны Xcode 27 (Swift 6.4), macOS 27 и Mac на Apple silicon.

```bash
swift build                    # все модули
swift build --build-tests      # тесты; запуск — xcrun xctest
Packaging/build-app.sh         # dist/Ramus.app (релиз, иконка, переводы, ramus-mcp)
Packaging/build-dmg.sh         # dist/Ramus-<версия>-arm64.dmg
```

| Модуль | Назначение |
|---|---|
| `RamusCore` | движок, журнал отмены, форматы `.rsf` и YAML |
| `RamusAttributes`, `RamusEval` | типы атрибутов, классификаторы, формулы |
| `RamusIDEF0` | модель IDEF0/DFD и редактор диаграмм |
| `RamusReports`, `RamusCharts`, `RamusExcel` | отчёты, графики, Excel |
| `RamusNet` | сервер и клиент для совместной работы |
| `RamusWorkspace` | модели таблиц, атрибутов и настроек |
| `RamusAgent`, `ramus-mcp` | MCP-сервер для ИИ-агентов |
| `RamusDesign`, `RamusUI`, `RamusApp` | интерфейс macOS 27 |

## Авторы и лицензия

Версия для macOS — tg [@alkury](https://t.me/alkury). Оригинальный Ramus — Виталий Яковчук.

Свободное ПО под лицензией GNU GPL v3 — см. [LICENSE](LICENSE). Ramus 3.0 — производная работа
от Ramus; исходный код на Java доступен в истории этого репозитория и в
[оригинальном репозитории](https://github.com/Vitaliy-Yakovchuk/ramus).
