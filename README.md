# Prosa (AI Language Companion)

Tutor de idiomas por voz com IA, feito em Flutter. O aluno conversa em voz alta com uma
IA que corrige, explica em português e lembra do que ele contou. Pensado para usar sem as
mãos, no trajeto e no carro.

- **Quem vai continuar o projeto (pessoa ou IA):** comece por [`AGENTS.md`](AGENTS.md).
  Ele traz as regras de trabalho, as decisões já tomadas, o mapa do código, os comandos e
  as armadilhas conhecidas.
- **Histórico das etapas e dos porquês:** [`documentacao/plano-melhorias.md`](documentacao/plano-melhorias.md).
- **Especificação original (MVP):** os dois arquivos `.docx` em `documentacao/`.
- **O app:** pasta [`ai_language_app/`](ai_language_app/).

## Rodar

```powershell
cd ai_language_app
$env:GROQ_API_KEY = Read-Host "Cole a chave do Groq"
flutter run -d web-server --web-port 8080 --dart-define=GROQ_API_KEY=$env:GROQ_API_KEY
```

Abra `http://localhost:8080` no Chrome. A chave do Groq (gratuita) vem de
<https://console.groq.com>. **Nunca** coloque a chave em arquivo ou no git.

## Verificar

```powershell
flutter analyze lib test tool
flutter test
```
