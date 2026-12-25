# WalletWally · техпаспорт проекта

## Вступление для нового чата

> Продолжаем WalletWally в `D:\proj\Flutter\keywallet_multios`, ветка `Security-Audet-#2---stend`. Сверь ветку и рабочее дерево. Общаемся по-русски. База — Flutter/Dart, Windows x64 и Android. Состав бесплатной версии и порядок публикации зафиксированы в [FREE_RELEASE.md](FREE_RELEASE.md). Текущий этап — выпуск в Google Play и Microsoft Store. Внешние убежища остаются отдельным будущим этапом. Коммиты делаю сам.

## Контрольная точка

**WalletWally Free 1.1.3+5.** Кандидат на публикацию после исправлений SEC-6, SEC-8, SEC-9 и SEC-13. Прошли 94 теста, анализатор без замечаний. Установщик Windows пока имеет тестовую подпись. Открытые проверки и задачи перечислены в [SECURITY_ROADMAP.md](SECURITY_ROADMAP.md).

| Операция | Что происходит |
|---|---|
| Локальное убежище | Android хранит `vault.kwvault` в закрытой папке приложения, обычная Windows в профиле пользователя, Portable в `userdata` рядом с EXE. |
| Восстановить `.kwvault` | Полная копия заменяет локальное убежище с предусмотренными проверками и подтверждениями. |
| Импортировать `.kwmodule` | Выбранные записи и папки добавляются в `Import` с сохранением структуры. У модуля отдельный пароль, размер кратен 16 КиБ. |
| Открыть внешнее убежище | Следующая функция. Изменения должны сохраняться в выбранный файл. Локальное убежище остаётся на месте. |

**Защита.** KWV2 использует Argon2id и AES-256-GCM. Мастер-пароль от 15 символов. Сохранена миграция KWV1. Обычная Windows хранит метки ревизий в Credential Manager. В Portable они переносятся вместе с убежищем, поэтому откат всей папки не обнаруживается. В Android отключено системное резервное копирование, окно защищено `FLAG_SECURE`. Оба загрузчика из установщика Windows проверяют подписи EXE и DLL, хэши содержимого и удерживают файлы от изменения.

**Проверено вручную.** Windows Portable запускался с флешки. На Android проверены смена пароля и восстановление с FAT32. Steppefort Bluetooth Keyboard передаёт `Ab3@-_.!?` с moto g06 (Android 15) и Xiaomi Redmi Note 14 Pro (HyperOS 3.0.303.0, Android 16). Для первой пары откройте Bluetooth в WalletWally до поиска в Windows. Режим Alt + NumPad требует Num Lock. Значок смартфона в Windows совместим с работающим HID.

## Роадмап · внешние убежища

1. **Разделить операции.** Добавить «Открыть внешнее» на стартовом экране и в рабочем окне. Явно показывать активный файл и позволить вернуться к локальному убежищу.
2. **Разделить хранение.** Предлагаемый подход — один активный сеанс, отдельный источник данных для локального файла, пути Windows и документа Android через системный выбор файла (SAF). Сохранить проверку ID, ревизии и содержимого для каждого убежища.
3. **Проверить сохранение.** Открыть внешнее B при существующем локальном A, изменить B, закрыть и повторно открыть оба. Проверить неизменность A, доступ только для чтения, извлечение носителя, потерю разрешения, внешнее изменение B и прерванную запись. Не сообщать об успехе при ошибке записи.

**С чего начать в коде.** [Сеанс и блокировка](lib/ui/app.dart) → [репозиторий](lib/core/vault/vault_repository.dart) → [файлы](lib/core/vault/vault_files.dart) и [ревизии](lib/core/vault/revision_store.dart). [Выбор файла](lib/services/file_service.dart) сейчас возвращает байты. Ветка `open(imported: ...)` обслуживает восстановление. Тесты — [репозиторий](test/vault_repository_test.dart) и [откат](test/vault_rollback_test.dart). Переводы — [шесть языков](assets/i18n/languages.json), по умолчанию украинский.

## Сборка из корня проекта

```powershell
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
pwsh -NoProfile -File tool/build_android_release.ps1 -PlayBundle
pwsh -NoProfile -File tool/build_signed_portable.ps1 -TestSignature -Installer
pwsh -NoProfile -File tool/test_signed_portable.ps1
pwsh -NoProfile -File tool/test_windows_installer.ps1
```

- Android — `build/app/outputs/flutter-apk/app-release.apk`. Сохранённая сборка — `WalletWally-1.1.2.apk` там же. Ключ WalletWally и пароль под защитой DPAPI хранятся вне Git. Для обновлений нужен тот же ключ.
- Windows — `build/windows/signed-test/WalletWally.exe`. Подпись тестовая. Для публичного выпуска нужен доверенный сертификат издателя.
