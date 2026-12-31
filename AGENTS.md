# Prosa (AI Language Companion) — guia para quem continua o projeto

Leia este arquivo inteiro antes de mexer em qualquer coisa. Ele junta o que não está
no código: como o dono gosta de trabalhar, o que já foi decidido (e por quê), o estado
atual e as armadilhas conhecidas. O histórico de etapas está em
`documentacao/plano-melhorias.md`. O arquivo `documentacao/resumo-sessao-2026-11-18.md`
é antigo; este aqui o substitui.

## O que é

Tutor de idiomas por voz com IA, em Flutter (pasta `ai_language_app/`). O aluno conversa
em voz alta com uma IA que corrige, explica em português e lembra do que ele contou.
Pensado para usar sem as mãos (trajeto, carro). Nome provisório: **Prosa** (conferir
registro antes de publicar). É um projeto pessoal e gratuito; por enquanto só o dono usa.

Alvos: Chrome (desenvolvimento) e tablet Android (Vaio TL10, Android 13, id `4AK08N29U`).
iPhone, Android Auto e CarPlay ficaram para depois.

## Como o dono quer trabalhar (regras do projeto)

- **Fale português** com ele. Código e nomes técnicos seguem o que já existe no projeto.
- **Passos pequenos e graduais.** Antes de cada passo: explique o que vai fazer e por quê.
  Depois: mostre o resultado. Só avance com a confirmação dele. Ele quer acompanhar.
- **Pergunte antes de decisões grandes**, mas se ele disser "decida você", decida e
  explique a escolha.
- **Commit e push só quando ele pedir** ("realizar commit e push"). Antes de cada commit,
  procure chaves nos arquivos que entram (`gsk_...` do Groq, `AIza...` do Google).
- **Custo zero.** Nada pago. Groq no nível gratuito.
- **Chaves nunca** em arquivo, no git ou no chat. Ela entra só por
  `--dart-define=GROQ_API_KEY=...`. (Uma chave já foi colada no chat uma vez: foi
  recomendado girar/apagar a antiga no console do Groq.)
- **Só voz na aula**, sem botões para responder. Os botões Pausar/Continuar/Encerrar
  existem como apoio.
- Ele não quer copiar outros apps (Praktika etc.). Evite buscar inspiração em apps
  concorrentes; o visual foi decidido por ele e por esta equipe de IA.
- Mostre prévias de tela (imagens) antes de pedir que ele teste: ver "Prévias" abaixo.

## Decisões tomadas (não refazer sem motivo)

**IA de conversa:** Groq, modelos `openai/gpt-oss-120b` com reserva `openai/gpt-oss-20b`.
Descartados: Gemini gratuito (lento, erro 503, usa os dados para treino), AWS Bedrock/Polly/
Transcribe (bloqueados por política da empresa e pagos), OpenRouter (50 pedidos/dia),
Cerebras (só período de teste), Mistral (incerto), Cloudflare Workers AI (exigiria que cada
usuário criasse conta; ver "Rumo do app" abaixo). Limites gratuitos do Groq (documentação
oficial, conferida em dez/2026; conferir no console): `gpt-oss-120b` e `gpt-oss-20b` com
**10 pedidos/min e 100 pedidos/dia cada**, 8.000 tokens/min, 200.000 tokens/dia;
Whisper (`whisper-large-v3-turbo` e `whisper-large-v3`) com 10/min, 100/dia, 30 min de
áudio/hora e 2 h/dia. **O limite de pedidos por dia é o que trava o uso** (cerca de 200
respostas da IA por dia somando os dois modelos). No HTTP 429, o app lê o tempo de espera
(`groq_limit.dart`), para de insistir e avisa em voz alta, só quando o erro é mesmo do Groq.

**Rumo do app (decidido com o dono):** um app que exige criar contas e chaves em
plataformas externas "nasce morto". O caminho é rodar tudo no aparelho, sem conta, sem
chave e sem custo. O reconhecimento de fala já roda no tablet (abaixo); falta testar um
modelo de conversa no aparelho. Se não servir, a alternativa é um servidor próprio com
plano gratuito limitado e assinatura (custo do dono).

**Reconhecimento de fala no aparelho (padrão):** **Parakeet TDT 0.6B v3 int8**
(sherpa-onnx, multilíngue: os cinco idiomas do app), em `local_stt_*.dart`. Testado pelo
dono no tablet: mantém os erros do aluno, menos de 2 s por frase, sem fechar o app.
Comparados também Whisper tiny/base e Parakeet v2 (só inglês, ficam só na tela de teste
Configurações → Desenvolvimento → "Teste do reconhecimento local"; foram apagados do tablet).
O v3 detecta o idioma sozinho (não dá para fixar). **O mesmo v3 serve à conversa e ao
exercício "Repetir frases"** (`sttModelFor` e `repetitionModelFor` em `local_stt_models.dart`).
**Não trocar por modelo só de inglês:** isso foi tentado por engano (o "Você pode passar o sal"
no lugar de "Can you pass the salt" era o aluno dizendo a tradução, não o modelo errando). O
Parakeet v2 quase dobrava o tamanho do app (~630 MB a mais, o dono achou o app "pesado") e não
entendia comandos em português; o Whisper base (153 MB) errava palavras soltas ("Apple" virou
"Purple"). Download pelo app (671 MB, arquivo por arquivo do Hugging Face
`csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8`, para não extrair pacote na
memória), em Configurações → Reconhecimento de fala. **Licença CC-BY 4.0 (NVIDIA): citar a
origem ao publicar.** `createSttService()` (`stt_factory.dart`) escolhe: no aparelho
(`AppSettings.localStt`, ligado por padrão) ou nuvem; sem modelo, usa a nuvem; se o
modelo falhar numa fala, o áudio gravado vai ao Groq. A gravação é a mesma do Whisper
(`WhisperSttService.recordPcm`). Cópia manual de modelos pelo `adb push` direto na pasta
do app é bloqueada no Android 13: enviar para `/sdcard/Download/...` e copiar com
`adb shell cp -r`.

**Reconhecimento de fala na nuvem (reserva):** Whisper do Groq (`whisper-large-v3-turbo`) com o **idioma
fixo** no idioma da aula. A identificação automática foi descartada: com sotaque ela
errava (português, espanhol, islandês) e traduzia a fala. Um pedido feito em português
chega traduzido para o idioma da aula; **a IA reconhece pedidos de ajuda pelo sentido**
(`conversation_prompt.dart`). Frases como "não entendi essa frase" são reconhecidas pelo
app (`isNotUnderstoodRequest`) e marcadas `[NOT UNDERSTOOD]`.
O fim da fala é detectado por silêncio: `SpeechEndDetector.endSilence` = **2,5 s**
(era 3 s). Menos que 2 s corta quem faz pausas para pensar.

**Marcação de idiomas no texto da IA:** palavras do idioma da aula entre chaves `{word}`;
traduções entre aspas. Isso decide qual voz fala cada trecho (`speech_segments.dart`).
Nos níveis A1–B2 a ajuda sai em **português** com as palavras da aula entre chaves.

**Correção em blocos (A1–B2, pedido do dono: nunca misturar idiomas na mesma frase).** A
correção falada e mostrada tem três blocos: (1) o que errou, **só em português, em palavras
simples** ("Use o passado para ações que já aconteceram", "Use o gerúndio depois do verbo"),
sem citar palavras da frase, sem termos de gramática em inglês e sem aula de gramática
("o app é para praticar, não para ensinar"); (2) "Você disse:" + a frase do aluno; (3)
"O certo é assim:" + a frase certa (as frases na voz do idioma da aula). Não há mais a
reação em inglês antes da correção nesses níveis. Na tela (`_CorrectionBlocks` em
`chat_widgets.dart`), as palavras que mudam ficam em negrito com fundo: vermelho na frase do
aluno, verde na certa (`changedWords`). Em `speech_segments.dart`: `cleanExplanation`
(troca termos como "to be" por "o verbo", corta depois de ":", recusa aspas, chaves,
qualquer palavra em inglês ou palavras das frases; senão `genericExplanation` pelo tipo de
erro), `focusOnCorrected` (alinha as palavras e mostra só o trecho da fala que foi
corrigido, para não destacar o que estava certo, ex.: "I tried to say ..."),
`composeCorrection`. "O certo é assim" e não "O certo é": a voz engolia o "é" final.
Em C1–C2 a correção continua toda no idioma da aula (instrução + `rewriteInstruction`).

**O que não é corrigido:** frases longas ou acima do nível (os limites de `levelGuide`
valem só para a IA) e hesitações. Repetições de quem pensa ("I I went", "the, the park")
saem da fala antes de ir à IA (`hesitation.dart`) e **não são faladas** (uma dica falada
foi testada e o dono achou repetitiva e cansativa): a frase ganha o ícone de atenção.

**Ícones nas frases do aluno (pedido do dono, para ver se está indo bem):** depois que a IA
responde, cada frase do aluno ganha um ícone ao lado (`SpeechMark` e `SpeechMarkIcon` em
`chat_widgets.dart`; `_markUtterance` em `conversation_screen.dart`): **verde** (correta),
**âmbar** (atenção: tocar na frase abre um balão com o que melhorar, por exemplo palavras
repetidas, `hesitationTip`) e **vermelho** (erro: tocar não abre nada, a correção vem em
seguida). Na nova tentativa depois de uma correção, só é verde se ficou igual à forma certa;
senão é atenção, com "Ainda não ficou igual à forma certa" e a frase certa. Pedidos de
ajuda, comandos e silêncio ficam sem ícone. "Repetir frases" usa os mesmos ícones (ver o
plano de treino, item 5).

**Voz (TTS):**
- Chrome: API de voz do navegador usada direto (`web_speech*.dart`), não o `flutter_tts`
  (travava em silêncio).
- Android: **vozes neurais baixadas no aparelho** (sherpa-onnx + modelos Piper: Faber pt-BR,
  Lessac en-US), com a voz do sistema (`flutter_tts`) como reserva. A Faber fala ~15% mais
  devagar (`NeuralVoice.speedFactor` 0,85; o dono achou rápida) e todo áudio gerado ganha
  0,25 s de silêncio no fim (`withTrailingSilence`), porque o tocador cortava o último som.
  `sherpa_onnx` está **fixado em 1.13.8** porque a 2.x removeu o espeak-ng que as vozes
  Piper exigem. O espeak-ng é GPL: para distribuir o app, preferir o **Supertonic 3**
  (123 MB, 31 idiomas, sem espeak-ng). As vozes ainda não agradam o bastante; falta
  comparar Piper pt_BR **Dii** e **Miro** ("high") e o Supertonic.
- O tocador (`audioplayers`) precisa de **arquivo**, não de bytes em memória.

**Conversa (qualidade):** o app sorteia o estilo de cada resposta (`TurnStyler`: história,
opinião, curiosidade, comentário sem pergunta, pergunta divertida, simples) para não virar
entrevista. `LessonLog` (12 trocas de até 90 caracteres) evita perguntas repetidas. O
histórico completo guarda só 4 trocas, sem campos vazios (`compactJson`).
Memória do aluno: uma por idioma, atualizada a cada 4 falas e no fim da aula
(`memory_store.dart`); a nota da aula é retomada na saudação se foi há até 14 dias.

**Aula:** modo contínuo (2 s entre comentário e pergunta) e intervalado (30 s, 1 min, 2 min,
com o microfone ligado). Pausa por voz ("continuar" retoma). Ao encerrar: resumo (falado
em português nos níveis A1–B2), despedida e volta à tela inicial.

**Visual:** tudo em `lib/app/brand.dart` (cores, fonte Plus Jakarta Sans, tamanhos).
Tela inicial e Configurações usam `AppScreen`. A aula é uma tela de mensageiro
(`chat_widgets.dart`): balões, o "organismo" animado da IA (`AiOrb`), contorno de luz da
tela (`ScreenGlow`), cores por estado (`stateColor`), pulso com o volume das vozes
(`voice_level.dart`). O símbolo do app são dois balões (`brand_mark.dart`); o organismo
fica só na aula.

**Aula com a tela bloqueada (Android):** serviço em primeiro plano
(`lesson_keep_alive.dart`, pacote `flutter_foreground_task`) com notificação
"Prosa · aula em andamento" e botões Pausar/Continuar/Encerrar. Começa com o app na frente
(exigência do Android para microfone) e termina com a aula.

## Mapa do código (`ai_language_app/lib/`)

- `app/` — `brand.dart` (padrão visual), `app.dart`, `router.dart`.
- `core/services/` — IA e fala:
  `conversation_prompt.dart` (instruções, estilos, `LessonLog`, `compactJson`),
  `groq_conversation_service.dart` / `gemini_...` / `mock_...`,
  `whisper_stt_service.dart` + `whisper_audio.dart` (gravação, `SpeechEndDetector`),
  `neural_tts_service.dart` + `neural_tts_engine_*.dart` + `neural_voices.dart` (vozes),
  `device_tts_service.dart`, `web_speech*.dart`, `speech_segments.dart`,
  `voice_commands.dart`, `voice_level.dart`, `lesson_keep_alive.dart`,
  `local_stt_models.dart` + `local_stt_engine*.dart` + `local_stt_service.dart` +
  `stt_factory.dart` (fala no aparelho), `groq_limit.dart` (limite do Groq),
  `cue_player.dart` (sons de "pode falar" e "recebi").
- `core/storage/` — `memory_store.dart` (memória, nota da aula, frases para revisar),
  `progress_store.dart` (histórico de aulas), `settings_controller.dart`.
- `domain/` — modelos (`app_settings`, `session_config`, níveis CEFR), `session/`
  (`lesson_summary.dart`, `session_state*.dart`).
- `features/conversation/` — `conversation_screen.dart` (a aula inteira: ciclo de fala,
  correção, intervalo, pausa), `chat_widgets.dart` (visual da aula).
  `driving_conversation_screen.dart` é um protótipo antigo do modo carro (só no teste).
- `features/home/` (tela inicial, `progress_card.dart`), `features/settings/`,
  `features/drill/` (exercício de repetir frases), `features/common/` (`app_screen.dart`,
  botões, marca) — telas e componentes.
- `test/` — testes. `tool/` — ferramentas de prévia e de ícone (não são testes normais).

## Como rodar e verificar (PowerShell, Windows)

Rodar no navegador (use o Chrome normal em `http://localhost:8080`; a janela que o
Flutter abre com `-d chrome` dá erro `audio-capture`):
```powershell
cd ai_language_app
$env:GROQ_API_KEY = Read-Host "Cole a chave do Groq"
flutter run -d web-server --web-port 8080 --dart-define=GROQ_API_KEY=$env:GROQ_API_KEY
```
No tablet: `flutter run --release -d 4AK08N29U --dart-define=GROQ_API_KEY=$env:GROQ_API_KEY`.

Verificação padrão antes de entregar:
```powershell
flutter analyze lib test tool   # só avisos de 'material.dart' obsoleto são aceitáveis
flutter test                    # 209 testes passando no último estado conhecido
flutter build web --debug
flutter build apk --release --split-per-abi --target-platform android-arm64
```
Prévias de tela em imagem (sem abrir o app), em `build/preview/`:
```powershell
$env:FLUTTER_ROOT = Split-Path (Split-Path (Get-Command flutter).Source)
flutter test tool/chat_preview_test.dart
```
Ícone do app: `flutter test tool/gen_icon_test.dart` e depois `dart run flutter_launcher_icons`.

## Ambiente e armadilhas conhecidas

- **Notebook da empresa com Zscaler.** O Gradle usa `C:\Users\fabio.vsilva\.gradle\certs\cacerts-zscaler`
  configurado em `gradle.properties` (trustStore). Se o build falhar por certificado, é isso.
- **Modo de desenvolvedor do Windows** precisa estar ligado (o Flutter 3.5x exige links
  simbólicos dos plugins). Já está ligado.
- **PowerShell:** a saída de comandos às vezes vem vazia. Grave em arquivo
  (`> $env:TEMP\x.txt 2>&1`) e leia depois.
- **Edições:** não rode duas edições no mesmo arquivo ao mesmo tempo (uma some). Confira
  com `Select-String`. Chamadas paralelas que dependem de um arquivo temporário criado na
  mesma rodada dão corrida. Arquivos têm finais de linha misturados (CRLF/LF): ao trocar
  texto por script, confirme que a troca valeu.
- **`dart format`** reescreve o arquivo inteiro; use só em arquivos que você está mexendo.
- **Gradle/Kotlin:** projeto está em Kotlin 2.4.20 e Gradle 9.5; mantenha acima de
  2.2.20 / 8.11.1 (exigência do `flutter_foreground_task`).
- **Favicon do navegador** fica em cache; use Ctrl+Shift+R. O `index.html` usa `?v=2`.
- **Não vi o app rodando no aparelho** quando a IA anterior trabalhou: tudo que depende do
  tablet (voz, microfone, serviço em primeiro plano, bateria) precisa do teste do dono.

## Estado atual

**Desde `c8a2e70` (dez/2026), já no GitHub ou neste commit:** "Repetir frases" com a frase
escondida até a tentativa (treina escuta); sons curtos de "pode falar" e "recebi"
(`cue_player.dart`, gerados no app); limites concretos de frase para A1–B2
(`levelGuide`); aviso na tela inicial quando faltam vozes, versão nova delas ou o modelo
de reconhecimento (`voices_alert.dart`, com `version` em `neural_voices.dart`); tradução
ao tocar numa fala da IA com a aula pausada (`translate` no serviço de conversa);
aviso de limite do Groq; reconhecimento de fala no aparelho (Parakeet v3). O dono testou
no tablet: sons, frases escondidas e a aula com a fala no aparelho funcionam.

**Commit `87f570d`:** correção em blocos com destaque das palavras, explicações simples só
em português, repetições ao pensar fora da correção, voz em português mais lenta e com
silêncio no fim, modelo de reconhecimento carregado ao abrir a aula e no exercício
(`LocalSttService.warmUp`: a primeira fala demorava enquanto o Parakeet carregava), contorno
de luz dentro da área útil (cobria a barra de notificações). **Ainda não testado pelo dono
no tablet** (ele pediu o commit antes): conferir a correção falada, o "O certo é assim", a
velocidade da voz em português e se a primeira fala ainda demora (o debug mostra "+ X s
para carregar" quando o modelo não estava pronto).

**Commit `33797c2` (31/12/2026):** ícones de avaliação nas frases do aluno (correta, atenção,
erro) e fim da dica falada sobre palavras repetidas. Também ainda não testado no tablet.

**Commit `73b52ed` (31/12/2026):** "Repetir frases" refeito (descrito no plano de treino,
item 5). O dono testou várias versões no tablet ao longo do dia e aprovou o rumo ("Melhorou
bastante", "Estamos quase lá"); a última versão (regra de acerto sem palavra perdida, sons de
sino e campainha, frases de erro sorteadas, aviso "Carregando a voz") ainda não foi testada.

**Problemas conhecidos:** o aviso de build "plugins that apply KGP" vem do `flutter_tts`
(4.2.5 é a última versão; nada a fazer por ora). Um `NullPointerException` em
`:app:packageRelease` foi resolvido com `flutter clean`. Desinstalar o app apaga as vozes
e o modelo de fala (ficam na pasta do app): use `flutter run` por cima.

Tudo até o commit `a9dc2ee` está no GitHub: Whisper, comandos de voz, modo intervalado,
memória e resumo da aula, vozes naturais, conversa com estilos e sem repetição, padrão
visual, tela inicial, aula estilo mensageiro, organismo e contorno, ícone do app, pulso
com o volume da voz, serviço em primeiro plano da aula (tela bloqueada) e modo só áudio.

**Feito depois, ainda SEM commit (compila e passa nos 151 testes; o dono não testou):**
números de progresso na tela inicial, layout em duas colunas para telas largas, aquecimento
com os erros da aula anterior, exercício "Repetir frases" com nota de clareza, perguntas de
compreensão (mais frequentes no modo só áudio) e rigor das correções.

**Nada disto foi visto rodando no aparelho.** A primeira coisa a saber na próxima sessão é o
resultado dos testes do dono no tablet: ícone novo, círculo pulsando com a voz, aula com a
tela bloqueada, consumo de bateria, exercício de repetir frases e telas largas.
## Plano de treino de fala e escuta

Avaliação feita com o dono: o app é bom em volume de fala e correção de gramática; era fraco
em pronúncia, escuta, revisão dos erros e medida de progresso. O que foi feito:

1. ~~Modo só áudio~~ — feito e no GitHub. `AppSettings.hideAiText`; `ChatBubble(hidden)`
   mostra "Toque para ver o texto" nas falas da IA (ajuda, correção e resumo continuam
   visíveis). Botão de orelha no cabeçalho da aula e opção nas Configurações ("Escuta").
2. ~~Números de progresso~~ — `core/storage/progress_store.dart` guarda cada aula
   (data, segundos, falas, correções, palavras; até 400). `features/home/progress_card.dart`
   mostra "Sua semana" (minutos, aulas, palavras novas, dias seguidos) depois da primeira
   aula. Gravado em `_recordProgress()` (conversation e drill), inclusive ao sair sem encerrar.
3. ~~Layout para telas largas~~ — `Layout.wideBreakpoint` = 900 (`app_screen.dart`). `AppScreen`
   tem `children` + `sideChildren`: em tela larga, duas colunas (título, principal e botão à
   esquerda; secundário à direita); em tela estreita, uma coluna. A aula (`ChatLayout`) põe o
   círculo grande e os botões num painel ao lado. O celular em pé não mudou.
4. ~~Aquecimento com os erros da aula anterior~~ — `MemoryStore.saveReviewItems/
   loadReviewItems` (até 3 frases, valem 14 dias). `openingMessage(reviewItems:)` e a regra
   do `[START]` fazem a IA abrir com um exercício leve em vez da primeira pergunta.
5. ~~Repetir frases, com fases~~ — `features/drill/drill_screen.dart` (rota `/drill`, botão
   "Repetir frases · fase N" na tela inicial). A IA diz o item em inglês, **escondido**; o aluno
   **repete em inglês o que ouviu** (não traduz: a instrução diz isso, depois de o dono se
   confundir). `scoreRepetition` (`pronunciation_score.dart`) compara com o que o
   reconhecimento entendeu: **nota de CLAREZA, não de pronúncia fonética**. Palavra quase igual
   vale 0,5; **acerto = nota ≥ 70 e nenhuma palavra perdida** (`RepetitionScore.isHit`: "Here is
   the nearest post" no lugar de "Where is the nearest bus?" dava 72% e contava como acerto).
   - **Fases** (`domain/drill/drill_progress.dart`): 1 palavra, 2 palavras, 3 palavras, frases
     curtas (4–6), médias (7–10), longas (11–15). Começa pela fase do nível (A1/A2 na 1, B1 na 3,
     B2 na 4, C1/C2 na 5). **Rodadas de 10 itens; passa de fase com 7 acertos na mesma rodada**
     (pedido do dono: "tem que ter alguma dificuldade"). Conta só a **primeira tentativa** (a
     segunda, mais devagar, é treino); **pular conta como erro**; item que o app não conseguiu
     ouvir não conta (falha técnica). A rodada recomeça do zero ao abrir; só a fase fica
     guardada (`drill_progress_store.dart`, por idioma, com os 60 itens recentes para a IA não
     repetir). Ao passar de fase: som de três notas, a IA anuncia e **a conversa é apagada**.
   - **Itens**: a IA cria 8 por pedido, pela regra da fase (`DrillStage.rule` em
     `phraseDrillInstructions`, com a lista do que evitar), e o próximo lote é pedido 3 itens
     antes de o atual acabar. Reserva sem IA: `fallbackDrillPhrases(stage:)`.
   - **Tela**: painel enxuto no topo ("Fase 2 · Duas palavras", acertos/7 e uma barra de 10
     partes: verde acerto, vermelho erro, cinza o que falta). Enquanto a IA fala, três pontos do
     lado dela; depois, o balão com bolinhas (`maskText`: "•••• •••••"), trocado pelo texto com a
     tradução em azul **dentro do balão** depois da tentativa. A fala do aluno ganha os ícones
     da conversa (âmbar: tocar mostra "Clareza X%. Para treinar: ..."). Nada de balão de
     clareza por tentativa (o dono achou poluído); a média de todas as tentativas é dita no fim.
     Aviso de carregamento no centro até a voz da instrução tocar (`DrillLoading`).
   - **Comandos**: **botões grandes "Repetir" e "Pular"** (`DrillActionButtons`, interrompem voz
     e microfone na hora), além de Pausar e Encerrar. Por voz só valem comandos ditos por
     inteiro: com uma palavra solta o reconhecimento não sabe se a fala era português ou inglês
     ("repetir" virava "Repeater"), e a comparação aproximada (`detectCommandLoosely`) confundia
     palavras com comandos; ela ficou só na pausa ("continuar", "encerrar").
   - **Sons e falas**: acerto = sino (`Cue.success`), sem fala; erro = campainha (`Cue.fail`) e
     uma de 7 frases sorteadas sem repetir a anterior (`missLines`, `LinePicker`), seguida de
     "Vamos de novo, mais devagar" ou "Vamos para a próxima". Para ouvir os sons no computador:
     `flutter test tool/cue_sounds_test.dart` (grava em `build/preview/sons/`).
   - **Escuta curta**: nas fases 1–3, fala mínima de 0,15 s e fim de fala em 1,5 s
     (`shortAnswers`); senão palavras curtas viravam "não ouvi".
   - Os itens abaixo de 70 na melhor tentativa viram os itens de revisão do item 4.
6. ~~Perguntas de compreensão~~ — `TurnStyle.check`; no modo só áudio, o sorteio passa de
   ~1 em 8 para ~3 em 10 (`ConversationService.comprehensionFocus`).
7. ~~Correção mais esperta~~ — `CorrectionRigor` (relaxado, equilibrado, rigoroso) em
   `AppSettings`/`SessionConfig`, escolhido nas Configurações; a regra enviada à IA muda e a
   IA corrige UMA coisa por vez.
8. **Pendente: ritmo da conversa.** Precisa dos tempos do debug no tablet (Whisper, IA, voz)
   para saber onde está o gargalo. Já feito: espera de fim de fala em 2,5 s, lista de perguntas
   menor, histórico sem campos vazios.

**Teste do Whisper (feito pelo dono):** ele disse de propósito uma frase errada e a transcrição
manteve o erro. Ou seja, o Whisper não conserta a fala, e a correção por voz enxerga o que o
aluno disse. Foi um teste com uma frase; se aparecerem erros sumindo (artigos, preposições),
revisar.
## O que falta (ordem sugerida)

- **Pedido do dono (pendente):** levar para a tela de conversa o aviso de carregamento que
  o exercício "Repetir frases" ganhou (`DrillLoading` em `drill_screen.dart`: círculo girando
  com "Preparando..." / "Carregando a voz..." no centro, sumindo quando a voz começa a tocar,
  detectado pelo `voiceLevel`). Hoje a conversa abre e fica uns segundos sem nada até a
  saudação. Considerar também carregar a voz e o reconhecimento já na tela inicial.

0. **Modelo de conversa no aparelho (próximo passo grande):** testar, como foi feito com o
   reconhecimento, se um modelo pequeno no tablet dá respostas curtas, simples e corrige bem
   em A1/A2, comparando com o `gpt-oss-120b`. Decide se o app roda 100% sem nuvem.
   Também em aberto: comparar Parakeet v3 e v2 em inglês.
1. **Testes do dono no tablet** (ícone, círculo pulsando, aula com a tela bloqueada, bateria).
2. **Aula em segundo plano, etapa 2:** interrupções com `audio_session` — pausar sozinha
   em ligação, outro app tomando o áudio, fone/Bluetooth desconectando; retomar só por
   "continuar" (nunca sozinha depois de ligação).
3. **Etapa 3:** oferecer a exceção de otimização de bateria (`requestIgnoreBatteryOptimization`).
4. **Carro:** áudio e microfone pelo Bluetooth do carro, iniciar ao conectar, tela com botões
   grandes (substitui o protótipo `driving_conversation_screen.dart`). Android Auto não tem
   categoria para conversa com IA; CarPlay criou uma em 2026 (exige Mac e conta Apple paga).
   Caminho provável no Android: modo carro no próprio aparelho, som por Bluetooth.
5. **Vozes naturais:** ouvir e escolher entre Piper Dii/Miro e Supertonic 3.
6. **Conversa:** melhorar com base no que o dono perceber. Ideias: cenas de role-play
   (etapa 5), personalização (etapa 7), hábito e conquistas (etapa 8).
7. Antes de publicar: conferir o nome, licenças (espeak-ng é GPL; fonte OFL em
   `assets/fonts/OFL.txt`), política de privacidade (a fala vai ao Groq).

## Dicas finais para a próxima IA

- Leia `documentacao/plano-melhorias.md` para o histórico de cada etapa e os porquês.
- Comece cada sessão rodando `flutter analyze` e `flutter test` para saber de onde parte.
- Quando algo parecer estranho na tela, gere a prévia em imagem e olhe antes de pedir teste.
- Prefira mudanças pequenas e reversíveis; o dono testa no tablet e responde com o que viu.
