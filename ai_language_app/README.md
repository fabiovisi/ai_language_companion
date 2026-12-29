# ai_language_app

O app Flutter do **Prosa**. Para o contexto do projeto, as decisões e os comandos, veja o
[`AGENTS.md`](../AGENTS.md) e o [`README.md`](../README.md) na raiz do repositório.

## Atalhos

```powershell
flutter pub get
flutter analyze lib test tool
flutter test
flutter run -d web-server --web-port 8080 --dart-define=GROQ_API_KEY=$env:GROQ_API_KEY
```

- `tool/chat_preview_test.dart`: gera imagens das telas em `build/preview/`.
- `tool/gen_icon_test.dart`: gera as imagens do ícone (depois, `dart run flutter_launcher_icons`).
