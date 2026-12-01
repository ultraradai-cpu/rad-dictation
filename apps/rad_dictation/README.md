# rad_dictation

The Windows app. See `docs/app.md` at the repository root for what it does and what has been tested.

```bash
flutter pub get
flutter analyze
flutter test                      # screen tests with scripted engines
flutter build windows --release   # on Windows
```

Whole-app test with the real models and a recording (desktop build needed; nothing is committed):

```bash
flutter test integration_test/real_models_test.dart -d linux --dart-define=MODELS=<models folder> --dart-define=WAV=<file.wav>
```
