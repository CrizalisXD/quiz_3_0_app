## Plan: Интеграция LocalOnly Login + Session

Сначала нужно убедиться, что в workspace виден реальный корень Flutter‑проекта (с `pubspec.yaml` и `lib/`). Затем — разнести присланный код по слоям (models/store/api/ui), подключить `shared_preferences`, зарегистрировать маршруты (`/login`, `/register`, `/create-character`, `/home`) в текущем роутере и настроить стартовый редирект: автологин → `create-character`/`home`, иначе остаёмся на `login`.

### Steps
1. Найти корень проекта с `pubspec.yaml` и текущую навигацию в `lib/main.dart`.
2. Сверить/добавить зависимость `shared_preferences` в `pubspec.yaml` и текущую инициализацию Flutter.
3. Вынести модели/хранилище/API в `lib/core/auth/` (например: `session_model.dart`, `local_auth_store.dart`, `local_only_auth_api.dart`).
4. Добавить экран `LoginScreen` в `lib/features/auth/login/login_screen.dart` и подключить к роутеру.
5. Зарегистрировать маршруты `AppRoutes.*` в существующей схеме (routes/onGenerateRoute/go_router) и проверить `pushNamedAndRemoveUntil`/эквивалент.
6. Убедиться, что `RegisterScreen`, `CreateCharacterScreen`, `HomeScreen` существуют; если нет — создать минимальные заглушки и согласовать переходы после авторизации.

### Further Considerations
1. Какой роутер используется сейчас: `Navigator 1.0` (routes/onGenerateRoute) или `go_router`/`auto_route`?
2. `profileSnapshotJson`: уже есть контракт/структура? Нужен пример JSON, чтобы `hasCharacter()` совпал с реальными данными.
3. Есть ли уже существующие ключи `SharedPreferences`/модель сессии, чтобы не было конфликтов?
