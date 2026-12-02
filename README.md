# Athene

Локальный музыкальный плеер для Android. Медиатека читается из Android MediaStore, а плейлисты, избранное, история, очередь и настройки хранятся на устройстве в SQLite. Аудиофайлы из MediaStore воспроизводятся через `content://`. При импорте через системный выбор файлов приложение сохраняет копию в закрытой папке.

Релизный Android APK не запрашивает доступ к интернету. Шрифт Inter включён в приложение. SQLite поставляется как нативная библиотека. Для первой сборки Flutter и Gradle загружают зависимости на компьютере разработчика.

## Запуск и сборка

Требуются Flutter 3.44 или новее с Dart 3.12 или новее, Android SDK 36 и JDK, совместимая с Android Gradle Plugin. Проект рассчитан на Android 7.0 (API 24) и новее.

```shell
flutter doctor
flutter pub get
flutter run -d <android-device-id>
```

При первом запуске выберите **Scan music library** и разрешите доступ к аудио. Можно также импортировать отдельные файлы. Доступность MP3, AAC/M4A, WAV, FLAC и OGG зависит от Android-декодеров и содержимого файла.

```shell
flutter build apk --release
```

APK появится в `build/app/outputs/flutter-apk/app-release.apk`. Для локальной установки Gradle использует отладочный ключ, если не настроена подпись для публикации. Для распространения задайте `storeFile`, `storePassword`, `keyAlias`, `keyPassword` в локальном `android/key.properties` и используйте свой keystore. Файл и ключи исключены из Git.

## Проверки

```shell
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test
flutter build apk --release
```

Android-интеграционный сценарий рассчитан на чистый тестовый эмулятор. Поместите два WAV-файла длительностью не менее 15 секунд в `/sdcard/Music/MidnightTest/` с названиями `Midnight Test A.wav` и `Midnight Test B.wav`. Проиндексируйте их через MediaStore, установите приложение и выдайте разрешение на музыку. На Android 13 и новее это можно сделать через ADB.

```shell
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb shell pm grant com.beks.midnight_audio android.permission.READ_MEDIA_AUDIO
flutter test integration_test/android_playback_test.dart -d <android-device-id>
```

Сценарий сканирует MediaStore, запускает WAV, проверяет переход из мини-плеера, перемотку, переключение, плейлист с повторяющимися треками и запись сессии. Для проверки производительности на телефоне используйте `flutter run --profile`, библиотеку реального размера и Flutter DevTools.

## Данные и воспроизведение

- Drift хранит метаданные и локальное состояние. Транзакционное сканирование сохраняет связи удалённых файлов с плейлистами и избранным. Если тот же идентификатор MediaStore снова доступен, запись восстанавливается при следующем сканировании.
- Один экземпляр just_audio обслуживает приложение. audio_service публикует медиа-сессию, audio_session управляет аудиофокусом. Последняя позиция и порядок очереди восстанавливаются на паузе.
- Обложки загружаются локально и кэшируются в нескольких размерах. Полоса Now Playing декоративная, а прогресс и перемотка используют позицию аудиодвижка.
- Плейлисты экспортируются в JSON. Импорт сопоставляет записи с доступными локальными файлами и показывает число пропущенных треков. Тексты `.lrc` прикрепляются к композиции через **Lyrics → Import LRC**.
- Платформенный слой отделён от библиотеки и плеера. iOS-проект включает путь импорта из Files в приватное хранилище и декларацию фонового аудио. Сборка и тестирование iOS требуют macOS и Xcode.

После изменения таблиц обновите сгенерированную схему командой `dart run build_runner build`. Лицензия шрифта находится в `assets/fonts/OFL.txt`.

Иконки интерфейса [Solar](https://icon-sets.iconify.design/solar/) от 480 Design используются по лицензии [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Цвет иконок подстраивается под тему приложения.
