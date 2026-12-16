# Proposal

## Why

Сейчас пользователь скачивает архив Workday Rhythm из GitHub Releases и вручную переносит приложение в «Программы». Пользователи Homebrew смогут устанавливать и обновлять готовую сборку командами своего менеджера пакетов.

## What Changes

- Распространять приложение через cask `workday-rhythm` в публичном tap `webcane/homebrew-workday-rhythm` без подачи в официальный каталог Homebrew.
- Автоматически обновлять cask после публикации каждой новой сборки `main` в GitHub Releases. Пользователи получают новую сборку через `brew upgrade`.
- Документировать установку, первый запуск и обновление.

## Capabilities

### New Capabilities

- `homebrew-distribution` — установка и обновление готовой сборки Workday Rhythm через собственный tap.

### Modified Capabilities

## Impact

Изменение затрагивает отдельный репозиторий tap, workflow публикации GitHub Actions, README и инструкцию разработки. Для записи в tap нужен отдельный доступ.
