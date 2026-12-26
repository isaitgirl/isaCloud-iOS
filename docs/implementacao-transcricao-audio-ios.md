# Transcrição local de áudio no isaCloud iOS — guia de implementação

Data: **26/12/2026**. Público: agente/dev que vai implementar a transcrição local de áudio no
`isaCloud-iOS` (fork do Monal, branch **`isaCloud`**).

Fonte de verdade das decisões do produto/Android: `docs/decisoes-transcricao-audio.md` no repo
`isaCloudMessenger` (branch `feature/transcricao-audio`). O que está marcado aqui como
**[FECHADO]** é a mesma decisão do Android e não pode divergir. O que está como
**[PROPOSTA iOS]** é encaixe local sugerido a partir do código real do iOS, para confirmar antes de
implementar. O que está como **[EXISTE HOJE]** foi conferido no repositório iOS; o restante é
**[IMPLEMENTAR]**.

> Importante: **nada de transcrição/Whisper existe hoje no repo iOS**. Este documento não afirma
> como feito nada que ainda precisa ser criado. Os nomes de arquivos, classes, tabelas e funções
> citados como existentes foram buscados no repo `isaCloud-iOS` (branch `isaCloud`, 26/12/2026).
> O clone do fork do ExyteChat (`isaitgirl/ExyteChat`, branch `isaCloud`) não está neste host;
> os trechos dele citados foram conferidos na revisão fixada em `Package.resolved`
> (`a14ca1b0d493bf553d44f7fa7acaaa77d8a62fb3`), conforme `docs/exytechat-fork.md`.

> **Revisão no lado iOS (26/12/2026)**, feita no Mac contra a branch `isaCloud` do build 160:
> - a escada `isacloud_dbversion` já está em **15**; a tabela nova entra no passo **16** (§2.5);
> - o iOS **lê Ogg/Opus** com o AVFoundation; não vendorizar `libogg`/`libopus`/`libopusfile` (§1.5);
> - o motor e o decodificador ficam **só no app `Monal`**, fora do `monalxmpp`, que a extensão de
>   notificações também carrega (§1.5);
> - threads a medir no iPhone (§1.4), ida para segundo plano sem cancelamento obrigatório (§1.6) e
>   troca de ID do canal leve com job em andamento (§2.5);
> - comparação com a transcrição nativa da Apple na fase 1 (§3).

> **Situação (26/12/2026):** implementado e mesclado na `isaCloud` do app e do fork, fases 1 a 4,
> e testado nos simuladores iOS 18.6 e 27.0. As marcas [IMPLEMENTAR] abaixo são do plano original. Falta
> validar no iPhone, medir threads (§1.4) e comparar com a transcrição da Apple (§3). O que mudou em
> relação ao plano está em `docs/decisoes.md`, "Transcrição de áudio no aparelho".
>
> **Ajustes da Isadora no mesmo dia, que valem sobre o texto abaixo (§1.3, §2.9 e checklists):** o atalho
> "Transcrever" usa a fonte da hora, sem negrito; e, sem modelo instalado, o diálogo só explica que o recurso
> se habilita no menu principal → Configurações Gerais → Anexos, sem oferecer o download ali.

---

## 1. Visão geral e decisões compartilhadas com o Android

### 1.1 Princípio e privacidade — [FECHADO]

- A transcrição é **100% local/offline**, usando **whisper.cpp**. O áudio **nunca sai do
  aparelho** e não vai para nenhum servidor (nem isaCloud, nem de terceiros).
- **Nenhuma mudança no protocolo XMPP**: não enviar stanza, não criar mensagem de `reply` falsa,
  não alterar `message_history`, busca ou `Message`. A transcrição é um cache local derivado,
  exibido no próprio balão do áudio.
- Funciona depois da decriptação: como o arquivo já foi decifrado pelo app (OMEMO na stanza e
  filetransfer `aesgcm://` no `MLFiletransfer`), o modelo local lê apenas o arquivo local em
  claro. Vale para 1:1, grupo e canal, com e sem OMEMO.
- Só **ação explícita**: toque longo no áudio → **Transcrever**. Nunca transcrever
  automaticamente ao receber/baixar. Não transcrever áudio que não esteja baixado/local.
- O único tráfego de rede novo da feature é o **download do modelo** a partir da base fixa
  `https://isacloud.com.br/install/models/`.

### 1.2 Modelos fixos — [FECHADO]

| Opção | Arquivo | Tamanho | SHA-256 |
|---|---|---|---|
| Leve (`base`) | `ggml-base-q5_1.bin` | 59.707.625 bytes (~57 MiB) | `422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898` |
| Preciso (`small`) | `ggml-small-q5_1.bin` | 190.085.487 bytes (~181 MiB) | `ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb` |

- Base URL: **`https://isacloud.com.br/install/models/`** — os dois arquivos já estão publicados
  em 26/12/2026 (SHA-256 conferidos, HTTP 200 e `Content-Length` corretos). **Não usar
  `dl.isacloud.cc`**, que não existe. Em produção, só HTTPS; em builds `.dev`/teste local,
  permitir override explícito só para `localhost`/`127.0.0.1` (ex.:
  `http://127.0.0.1:<porta>/models/`), nunca para outro host ou HTTP público.
- Os dois arquivos são **imutáveis**. A base da URL, os nomes, os tamanhos e os hashes vivem no
  binário do app (catálogo fixo, sem catálogo remoto mutável). Mesmos arquivos/hashes para
  Android e iOS.
- Download sempre em `.part`; **só instalar depois de conferir tamanho exato + SHA-256**.
  Remover o `.part` em falha/cancelamento.
- Licença **MIT** (whisper.cpp/ggml/OpenAI Whisper): incluir o `LICENSE` vendorizado do
  whisper.cpp junto ao código nativo e mostrar a nota de licença em Anexos.
- iOS: seguir o padrão de constante local do app (como `IsaCloudConferenceApi` em
  `IsaCloudConference.swift` ou os métodos `+isaCloud*` de `HelperTools.h/.m`). Proposta de
  override de `.dev` por `UserDefaults`/Info.plist, validado para aceitar apenas `https` em
  produção ou HTTP em loopback. **Não** depender do feed de auto-update.
- O app usa `NSAllowsArbitraryLoads = true` em `Monal/Monal-Info.plist` (**existe hoje**); por
  isso a validação de esquema/host da URL do modelo tem de ser feita em código.

### 1.3 Comportamento e UI — [FECHADO]

- **Menu do áudio (toque longo)**:
  - **Transcrever**: aparece só em mensagem de áudio com arquivo local disponível
    (`downloadState == .complete` e `fileURL` existente/tamanho > 0), mensagem não apagada/retraída,
    sem transcrição em cache e sem job rodando para ela. Em erro, reaparece para tentar de novo.
  - **Copiar transcrição**: aparece quando há transcrição salva; copia o texto completo e mostra
    o aviso "Transcrição copiada".
  - Sem modelo instalado: diálogo **"Transcrição no aparelho"** explicando que é local, com as
    duas opções ("Leve — 57 MB", "Preciso — 181 MB"). Escolher inicia o download e avisa
    "Baixando o modelo… quando terminar, toque em Transcrever novamente." **Não encadear a
    transcrição automaticamente** após o download (mesma decisão do Android: não iniciar tarefa
    de transcrição fora do contexto do toque; no iOS também evita rodar CPU em background).
  - Cancelamento: no Android é pela notificação do worker. No iOS não há equivalente direto;
    **[PROPOSTA iOS]** item **Cancelar transcrição** no menu/balão enquanto o job roda (ou botão
    de cancelar no próprio bloco do balão), abortando o nativo e descartando parcial.
- **Balão do áudio**: a transcrição é renderizada **dentro do mesmo balão, abaixo do player**:
  - sem transcrição e fora de execução (ou após erro), o balão mostra um **atalho "Transcrever"**
    clicável no **rodapé do balão**, alinhado ao **lado oposto** do horário/cadeado/tamanho
    (no balão de saída fica à esquerda do horário; no de entrada, à direita; área de toque
    ≥ 44 pt, bold, na cor do balão), que chama o mesmo fluxo do menu (diálogo de modelo se não
    houver modelo instalado) — não é necessário toque longo; o atalho some quando a transcrição
    já existe ou enquanto o job roda; no Android o rodapé assume a largura do player de áudio
    só quando o atalho aparece, para alinhar à borda oposta sem esticar o balão;
  - rótulo pequeno **"Transcrição no aparelho"** e texto entre aspas (`“texto”`), itálico,
    **sem limite de linhas/reticências** (o texto completo aparece no balão); o texto completo
    também fica em **Copiar transcrição**;
  - **ao final do texto, depois de fechar as aspas, o tempo total que a transcrição levou entre
    parênteses**: `“texto” (7,9 s)`. Medir do início do trabalho (decode + carga do modelo +
    inferência) até o fim, em milissegundos, salvar em `duration_ms` e formatar no locale do
    aparelho (pt-BR usa vírgula; a partir de 1 min vira `1 min 05 s`); linhas antigas com
    duração 0 ficam só com as aspas (mesma decisão do Android);
  - enquanto roda: **"Transcrevendo… X%"** (sem aspas);
  - em erro: frase curta e amigável:
    - "Não foi possível transcrever este áudio." (genérico)
    - "Não foi possível detectar fala neste áudio." (sem fala)
    - "Áudio muito longo para transcrever." (> 10 min)
    - "Não foi possível ler este áudio." (falha ao decodificar/ler)
    - "Não foi possível carregar o modelo." (modelo ausente/corrompido)
    - "Transcrição cancelada."
  - cores legíveis no balão rosa/colorido e no cinza, seguindo a cor do texto do balão; não
    alterar `Message`, histórico nem busca.
- **Configurações → Anexos**: no iOS fica em **Configurações → Geral → Anexos**
  (`GeneralSettings` → `AttachmentSettings`, ver §2.4). Categoria **"Transcrição de áudio (no
  aparelho)"** com:
  - "Modelo leve" e "Modelo preciso" com estados: não baixado ("Toque para baixar (57 MB)"),
    baixando ("Baixando… 42%"), baixado ("Baixado — toque para usar"), em uso ("Em uso"), erro
    ("Falha no download — toque para tentar de novo");
  - toque sem modelo → confirmação com tamanho e aviso de que é guardado só neste aparelho e que
    pode usar dados móveis → baixar; em sucesso vira o modelo ativo;
  - toque baixando → confirmação para cancelar o download;
  - toque em baixado inativo → define como ativo (sem apagar o outro; os dois podem ficar
    baixados);
  - "Remover modelos baixados" (visível se houver algo instalado/baixando): confirmação avisando
    que **as transcrições já salvas continuam**; cancela downloads, apaga `.bin`/`.part` e limpa
    o modelo ativo;
  - nota não selecionável: **"O áudio é transcrito neste aparelho e não é enviado para servidores.
    Modelos Whisper (MIT)."**
- Sem transcrição automática, sem criar mensagem, sem enviar nada, sem alterar o áudio original.

### 1.4 Limites, idioma, fila e cancelamento — [FECHADO]

- Limite de **10 minutos** de áudio.
- Decodificar para PCM **mono 16 kHz float**; downmix se necessário; remover silêncio nas pontas;
  checar energia para detectar **"sem fala"** antes de rodar o Whisper.
- Idioma: locale do aparelho em português (`pt`, `pt-BR`, `pt-PT`, …) → **`"pt"`**; caso
  contrário → **`"auto"`**.
- **Um job por vez**; cancelamento aborta o nativo, libera o contexto e não salva nada parcial.
- Carregar o modelo por job e liberar ao finalizar (memória). **Threads**: no Android medido no
  Moto G56 5G (8 núcleos), usar até 8 threads foi ~27% mais rápido que 4 no `small` (15,6 s vs
  21,5 s) e ~20% no `base` (4,9 s vs 6,1 s); isso **não vale
  direto para o iPhone**, que tem poucos núcleos rápidos (o XR tem 2 rápidos e 4 econômicos). No iOS,
  medir 2, 4 e 6 threads em aparelho real (inclusive o XR) e fixar o valor pela medição; até lá,
  usar `min(4, núcleos)`. Manter
  `greedy.best_of = 1` no `whisper_full_params` (o padrão 5 só age no fallback de temperatura;
  evita picos de 5 decoders). Não foi benéfico adicionar `initial_prompt` pt-BR (piorou a
  pontuação/truncou em teste ruidoso) nem `suppress_nst` (neutro); não adotar sem medir.
- **Progresso real (não deixar 0% → 100%)**: o `progress_callback` do whisper.cpp só dispara
  uma vez por bloco de 30 s (no início); em áudio curto fica em 0% e pula para o fim. No Android,
  o vendor recebeu patch mínimo para propagar o `abort_callback` ao backend CPU (chamado por nó
  do grafo), usado como heartbeat do encoder (~5–75% do bloco), com `logits_filter_callback`
  (80–95% por tokens), `new_segment_callback` (~97%) e 100% no fim, percentual monotônico
  (worker: 3% após PCM e 6% após carregar o modelo). No iOS, implementar equivalente (heartbeat
  durante encode/tokens ou callbacks do whisper.cpp) e validar que a UI mostra valores
  intermediários; não aceitar só 0 → 100.

  **Patch isaCloud no whisper.cpp vendorizado (mesmo commit `c331e9ca30b539cb5104150cabd654b6d6cd011c`)**
  — aplicar no código antes de gerar o xcframework/estático iOS; reaplicar se atualizar o vendor:
  1. Em `src/whisper.cpp`, `ggml_graph_compute_helper(ggml_backend_sched_t sched, ...)` ganha dois
     parâmetros opcionais (`ggml_abort_callback abort_callback = nullptr, void * abort_callback_data
     = nullptr`) e, dentro do loop `for (i < ggml_backend_sched_get_n_backends(sched))`, propaga o
     callback para cada backend:
     ```cpp
     auto * fn_set_abort = (ggml_backend_set_abort_callback_t)
         ggml_backend_reg_get_proc_address(reg, "ggml_backend_set_abort_callback");
     if (fn_set_abort) {
         fn_set_abort(backend, abort_callback, abort_callback_data);
     }
     ```
  2. Nos chamadores de `ggml_graph_compute_helper(sched, gf, n_threads)` em
     `whisper_encode_internal` (conv, encoder e cross) e em `whisper_decode_internal`, passar
     `..., true, abort_callback, abort_callback_data`.
  3. O backend CPU (`ggml/src/ggml-cpu/ggml-cpu.c`, no fim do laço de nós) já chama
     `cplan->abort_callback(...)` depois de cada nó do grafo quando o callback está definido —
     por isso o heartbeat funciona durante o encoder (antes o cancelamento só era visto no fim do
     encode). Não é necessário alterar o ggml além de o whisper passar o callback ao scheduler.
  4. No JNI/facade ObjC++: `encoder_begin_callback` liga a fase de encoder/registra o início;
     o `abort_callback` (além de checar `isCancelled`) chama `update_progress` com uma curva de
     5%→~78% do bloco atual (para áudio curto o bloco é 100% do áudio; para blocos de 30 s,
     `chunk_start` vem do `progress_callback`); `logits_filter_callback` marca 80–95% por tokens;
     `new_segment_callback` ~97%; ao final do `whisper_full`, 100%. O percentual deve ser
     monotônico (máximo já visto) e o `abort_callback` continua chamando o cancelamento Java/Swift
     só a cada ~20 ms para não custar por nó.
  5. Validar no aparelho com áudio de ~10 s: o log/UI deve mostrar vários valores intermediários
     durante o encoder (ex.: `0 → 13 → 29 → 38 → 47 → … → 71 → 85 → 100%` no Android) e
     cancelar no meio do encoder deve interromper o job; ao atualizar o whisper.cpp, conferir que
     o patch continua presente (marcadores `// isaCloud`).
- Parâmetros do `whisper_full` iguais ao Android: `no_context=true`, `suppress_blank=true`,
  `greedy.best_of=1` (evita 5 decoders no fallback de temperatura), logs `print_*` desligados,
  log nativo suprimido, `language` vazio/`auto` = detecção automática, progresso por callback e
  cancelamento via `abort_callback`. `initial_prompt` e `suppress_nst` ficam desligados no MVP
  (testes Android não mostraram ganho; prompt piorou pontuação).
- Não transcrever áudio que não esteja baixado/local; não transcrever mensagem pendente de envio
  (ainda não existe linha no histórico com arquivo baixado).

### 1.5 Arquitetura lógica — [FECHADO] (API lógica) / [PROPOSTA iOS] (implementação)

Mesma API lógica do Android (`eu.siacs.conversations.transcription`):

- `WhisperEngine`:
  - `load(modelURL, threads)` (lança erro se não abrir o modelo);
  - `transcribe(samples16kMono, language, onProgress, isCancelled) -> String` (lança erro em
    falha/cancelamento ou retorna texto);
  - `close()`; contexto liberado em `close()`/`finally`.
- **whisper.cpp vendorizado** no mesmo commit fixado do Android:
  `c331e9ca30b539cb5104150cabd654b6d6cd011c` (inclui `ggml`), sem exemplos/testes/modelos, com
  `LICENSE`. Assim o mesmo modelo/hash tem o mesmo comportamento.
- **Build nativo iOS** — [PROPOSTA iOS a confirmar]:
  - compilar whisper.cpp como **XCFramework** estático (device `arm64` + simulador `arm64`/`x86_64`)
    via script no repo (ex.: `scripts/build-whisper-ios.sh`), desligando testes/exemplos/servidor
    e, no MVP, mantendo **CPU** (sem **Metal**, ver §1.6); medir com e sem Accelerate na fase 1;
  - **linkar a XCFramework só no app `Monal`**, não no `monalxmpp`: o framework também é carregado
    pela `NotificationService`, que tem pouca memória e já teve problema de tempo de início, e pela
    `shareSheet`. Nenhuma das duas transcreve;
  - expor um **facade Objective-C++** (`WhisperEngine.h/.mm`) no `Monal/Classes/Monal-Bridging-Header.h`;
    o `.mm` inclui `whisper.h`, e o resto do app não o vê. No `monalxmpp` ficam só a tabela
    (`DataLayer`) e as regras puras, sem dependência do whisper.cpp;
  - atenção ao tamanho da XCFramework/framework e ao símbolo final do build; medir no archive.
- **Decodificação de áudio** — [PROPOSTA iOS a confirmar]:
  - `.m4a`/AAC (gravações do próprio isaCloud iOS em `ChatAudioRecorder.swift`, 32 kHz mono AAC;
    arquivos `.m4a`/`.aac` recebidos): usar **AVFoundation** (`AVAudioFile` +
    `AVAudioConverter`/`AVAudioProcessingSettings` ou `AVAssetReader` + `AVAssetReaderTrackOutput`)
    para PCM float mono 16 kHz; não ativar sessão de áudio de reprodução (decodificação offline não
    precisa de `AVAudioSession` ativa).
  - `.oga`/`.ogg`/`.opus` (Opus do Conversations/Android): **o mesmo caminho do AVFoundation**, sem
    biblioteca adicional. Testado em 26/12/2026 com o `pt-br.oga` das fixtures do Android (Opus 48 kHz
    mono, 10,3 s, gerado com ffmpeg) nos simuladores com iOS 18.6 e 27.0: `AVAudioFile` leu os
    495.360 quadros e `AVAssetReader` entregou PCM float mono 16 kHz.
    - Preferir `AVAudioFile`: abriu o arquivo mesmo com extensão desconhecida, como a do nosso cache.
      `AVURLAsset` sem extensão conhecida falhou (`-11828`) e só abriu com
      `AVURLAssetOverrideMIMETypeKey` (`audio/ogg`).
    - Ainda a validar na fase 1: iPhone real, iOS 17 (nosso mínimo) e áudio gravado de fato no Android.
      Só se algum desses falhar, reavaliar um decodificador próprio.
  - Separar a parte pura de downmix/resample/energia/trim/sem-fala/limite em helpers testáveis
    (como `PcmSignal` no Android), independentes do AVFoundation.
  - Se o arquivo for corrompido/não decodificável: erro amigável "Não foi possível ler este
    áudio." e nada salvo.
- **Download do modelo** — [PROPOSTA iOS]:
  - `URLSession` em **background** dedicado, streaming/progresso, validação de tamanho + SHA-256
    (CryptoKit incremental, `import CryptoKit` já usado em `MLCrypto.swift`/`Stickers.swift`;
    não carregar 190 MB na RAM), escrita em `.part` e rename atômico só após conferir.
  - Detalhes do encaixe com `HelperTools`/`MonalAppDelegate` na §2.7.
- **Armazenamento** — [PROPOSTA iOS a confirmar]:
  - Modelos fora do backup: diretório próprio no container do app/grupo de apps (ver §2.7) com
    `URLResourceValues.isExcludedFromBackup = true`; nunca em `Documents` visível.
  - Transcrição em cache no banco local `sworim.sqlite` (§2.5), com decisão de backup na §2.6.
  - Transcrição não entra no `message_history`, na busca FTS (`MLMessageSearch`) nem no XML/XMPP.

### 1.6 Adaptações obrigatórias do iOS (o que difere do Android)

- **Sem foreground service/notificação persistente** equivalente à notificação do WorkManager.
  No iOS:
  - o **download** do modelo pode continuar em segundo plano com `URLSession` background;
  - a **transcrição** roda enquanto o app está ativo; ao ir para segundo plano o sistema suspende
    a execução (`UIApplication.beginBackgroundTask` só dá uma janela curta). O MVP **não promete**
    concluir em segundo plano, mas também **não precisa cancelar**: só com CPU, o processo suspenso
    congela e o job continua quando o app volta. Se o sistema encerrar o app, o job se perde e é
    refeito por ação explícita. Não gravar no banco com o app congelado (risco de `0xdead10cc`):
    guardar o resultado em memória e salvar na volta. O tempo suspenso não conta em `duration_ms`.
  - **Metal fora do MVP**: ir para segundo plano com trabalho na GPU pode derrubar o app
    (<https://github.com/ggml-org/whisper.cpp/issues/3531>). Se for adotado depois, o job tem de
    parar antes de o app sair do primeiro plano.
  - progresso e estados aparecem no balão e em Anexos; se precisar de aviso, usar os padrões
    existentes de notificação local, sem depender disso para a feature funcionar.
- **Modelo é dado, não código executável**, baixado por HTTPS separado do auto-update; não há
  permissão nova de instalação/pacote (o iOS não tem equivalente ao `REQUEST_INSTALL_PACKAGES`).
- **Memória/thermals**: `small` ocupa ~190 MB de arquivo e mais RAM ao rodar; carregar/liberar por
  job, um job por vez, avisar espaço livre e tratar falha de memória com erro amigável.
- **Privacidade em logs**: não logar o texto transcrito nem o caminho completo com dados pessoais
  desnecessários; o áudio/transcrição não vai para analytics nem crash reports.

---

## 2. Mapa real do isaCloud iOS

Levantamento feito em `/home/isadora/projects/isaCloud/isaCloud-iOS`, branch `isaCloud`
(26/12/2026). Linhas aproximadas.

### 2.1 Projeto, targets e regras de build — [EXISTE HOJE]

- Projeto Xcode: `Monal/Monal.xcodeproj/project.pbxproj`; workspace `Monal/Monal.xcworkspace`;
  `Monal/Podfile` + `Package.resolved` em
  `Monal/Monal.xcworkspace/xcshareddata/swiftpm/Package.resolved`.
- Targets:
  - **`Monal`** (app, iOS): Swift + ObjC de UI (`ChatView.swift`, `ChatInputModel.swift`,
    `ChatAudioRecorder.swift`, `GeneralSettings.swift`, `DebugView.swift`,
    `IsaCloudConference.swift`, etc.).
  - **`monalxmpp`** (framework): núcleo ObjC/Swift (`DataLayer.m`, `DataLayerMigrations.m`,
    `MLMessage.m`, `MLMessageProcessor.m`, `MLFiletransfer.m`, `MLFiletransferInfo.m`,
    `HelperTools.m`, `Polls.swift`, `IsaCloudSupervisionRules.swift`, etc.). Swift no framework
    não tem bridging header (`SWIFT_OBJC_BRIDGING_HEADER = ""`); o header Objective-C gerado é
    `monalxmpp-Swift.h`.
  - `NotificationService`, `shareSheet` (extensões), `MonalXMPPUnitTests` (testes unitários) e
    `MonalUITests`.
- O app importa o framework com `import monalxmpp` (ver `IsaCloudConference.swift`). O target de
  testes usa Swift Testing (`import Testing`, `@Test`, `#expect`) e **importa `monalxmpp`**, além
  de compilar alguns arquivos do app diretamente na fase Sources (ex.: `ChatInputModel.swift`,
  `ChatAudioRecorder.swift`, `IsaCloudConference.swift`, `PollCardRules.swift`). Arquivo novo em
  `Monal/Classes` precisa ser adicionado **manualmente** ao grupo e à fase **Sources** do(s)
  target(s) em `project.pbxproj` (como já documentado em `docs/implementacao-video-conferencia-ios.md`
  §6.3 e `docs/build-e-branches.md`).
- `IPHONEOS_DEPLOYMENT_TARGET = 17.0`, `SWIFT_VERSION = 5.0`.
- Fork do chat: `isaitgirl/ExyteChat`, branch `isaCloud`, revisão fixada
  `a14ca1b0d493bf553d44f7fa7acaaa77d8a62fb3`; regras de PR e fluxo em `docs/exytechat-fork.md`
  (clone de trabalho `~/projects/isaCloud/ExyteChat` no Mac; PR no fork **antes** do PR no app;
  atualizar `Package.resolved` e conferir em `docs/exytechat-fork.md`; nunca PR para
  `monal-im`). Mudanças no fork devem ser comentadas com `isaCloud:`.

### 2.2 Mensagem, áudio e arquivo — [EXISTE HOJE] + pontos de encaixe

- Mensagem: `Monal/Classes/MLMessage.h/.m`. Campos relevantes: `messageType`,
  `messageDBId` (`message_history_id`), `messageId`, `stanzaId`, `accountID`, `buddyName`,
  `inbound`, `retracted`, `deletedLocally`, `timestamp`. Áudio é uma mensagem
  `kMessageTypeFiletransfer` cujo `messageText` é a URL (`https://…` ou `aesgcm://…` com a chave).
  `MLMessage.fileInfo` devolve um `MLFiletransferInfo`.
- Arquivo/mídia: `Monal/Classes/MLFiletransferInfo.h/.m`:
  - `mimeType`, `size`, `downloadState` (`DownloadStateNone`, `DownloadStateHeaders`,
    `DownloadStateComplete`), `mediaDuration`, `filename`, `fileExtension`, `cacheFilePath`,
    `fileURL`, `utType`, `isAudio` (`mimeType` com prefixo `audio/`), `isImage`, `isVideo`,
    `isPDF`.
  - `fileURL` só existe quando `cacheFilePath` existe (`DownloadStateComplete`).
- Download/decrypt: `Monal/Classes/MLFiletransfer.m`:
  - `downloadFileForHistoryID:` / `downloadFileForHistoryID:andForceDownload:` (linhas ~321/326)
    usam a sessão background criada por `HelperTools createBackgroundURLSession` (`HelperTools.m:4594`,
    `kBackgroundURLSessionIdentifier` em `MLConstants.h:43/52`);
  - `handleFileDownload` (~370) verifica HTTPS, baixa, **decifra `aesgcm://`** com `AESGcm`
    (~427), grava no cache em claro (`documentCache`, nome = sha256 da URL em hex + `.` + mime em
    hex; `retrieveCacheFilePathForUrl:` ~1277 / `calculateCacheFilePathForNewUrl:` ~1297) e
    hardlinka para `Documents` conforme configuração;
  - `deleteFileForMessage:` (~688) apaga o arquivo do cache; `URLSessionDidFinishEventsForBackgroundURLSession:`
    (~1487) avisa o app delegate.
- Gravação de áudio do isaCloud iOS: `Monal/Classes/ChatAudioRecorder.swift` grava `.m4a` AAC
  32 kHz mono em `tmp`; o legado `MLAudioRecoderManager.m` grava `.m4a` AAC 32 kHz em
  `AudioRecordCache`. Envio por `ChatInputModel.swift` (`ChatInputAttachment` / gravação) e
  `ChatView.sendRecording` / `PendingUploadQueue`.
- Balão/ExyteChat: `Monal/Classes/ChatView.swift` classe `ChatViewMessage` (linha ~2985) monta
  `recording`, `files`, `attachments` a partir de `fileInfo`; áudio baixado vira
  `Recording(duration: fileInfo.mediaDuration, url: fileInfo.fileURL, mimeType: fileInfo.mimeType, size: ...)`
  (linha ~3269). Enquanto o upload próprio está pendente, `recording` usa `pendingUpload` (não
  está salvo no banco ainda).
- Decriptação OMEMO antes do armazenamento: `Monal/Classes/MLMessageProcessor.m` (bloco OMEMO
  ~552–600; filetransfer com `oob`/`aesgcm:` ~891–904). A transcrição não deve tocar no
  `MLMessageProcessor`: ela lê apenas o arquivo local já baixado/decifrado.
- **[PROPOSTA iOS] Identificação do áudio local** (novo helper, ex.:
  `TranscriptionAudio.swift` em `monalxmpp`): transcrevível se e somente se:
  1. `msg.messageType == kMessageTypeFiletransfer` e `!msg.retracted` e `!msg.deletedLocally`;
  2. `msg.fileInfo` existe, `downloadState == .complete`, `fileURL` existe e tamanho > 0;
  3. áudio: `fileInfo.isAudio` **ou** fallback por `utType` (`UTType.conforms(to: .audio)`) /
     extensão (`m4a`, `aac`, `oga`, `ogg`, `opus`, `mp3`, `wav`, …) quando `mimeType` vier
     vazio/`application/octet-stream` (no iOS o mime é preenchido no HEAD do `MLFiletransfer`,
     mas o fallback segue a mesma robustez do `TranscriptionUtils` do Android).
  - Não usar `pendingUpload` (mensagem ainda não persistida) para transcrever.

### 2.3 Conversa: menu de contexto, diálogo e balão de áudio — [EXISTE HOJE] + [IMPLEMENTAR]

**Menu de mensagem** em `Monal/Classes/ChatView.swift`:
- `enum MessageAction: MessageMenuAction` (linha ~330): `title()`, `icon()`,
  `static func menuItems(for message: ExyteChat.Message)` (~399). O filtro usa
  `(message as! ChatViewMessage).fileInfo` e `(fileInfo.downloadState as DownloadState.RawValue) == DownloadState.complete.rawValue`
  (exemplo do "Compartilhar…" para áudio/documento ~443–458).
- Tratamento da ação em `messageMenuAction:` (~1831), com `let mlMessage = (message as! ChatViewMessage).innerMessage.obj`
  e `let messageDBId = mlMessage.messageDBId`.
- **[IMPLEMENTAR]**:
  - adicionar casos (proposta de nomes) `.transcribe`, `.copyTranscription` e, se aceito o
    cancelamento pela UI, `.cancelTranscription`;
  - títulos/ícones: "Transcrever" (`waveform`), "Copiar transcrição" (`doc.on.doc`),
    "Cancelar transcrição" (`stop.circle`), seguindo o padrão existente de `NSLocalizedString`
    e `Image(systemName:)`;
  - `menuItems(for:)`: "Transcrever" só quando `TranscriptionAudio.canTranscribe(mlMessage)` for
    verdadeiro, não houver transcrição em cache nem job rodando; "Copiar transcrição" quando
    existir cache; "Cancelar transcrição" quando houver job rodando;
  - `.transcribe`: se houver modelo ativo instalado, enfileira via manager e o balão mostra
    progresso; se não houver, abre o diálogo "Transcrição no aparelho" (abaixo);
  - `.copyTranscription`: `UIPasteboard.general.string = texto` e aviso curto (o app já tem
    `inputModel.showNotice(...)` em `ChatInputModel`, usado em `saveSticker`; ou
    `alertPrompt`/toast equivalente);
  - diálogo sem modelo: usar `alertPrompt` (estrutura `AlertPrompt` já usada no `ChatView`) ou
    `.confirmationDialog` (padrão de `showClosePollDialog` em `ChatView.swift:2206`) com duas
    ações "Leve — 57 MB" e "Preciso — 181 MB"; escolher inicia o download e mostra o aviso
    "Baixando o modelo… quando terminar, toque em Transcrever novamente."; **não** chamar
    `transcribe` ao terminar o download.

**Balão de áudio** (ExyteChat):
- Hoje o áudio é desenhado pelo fork do ExyteChat, não pelo `ChatView`:
  - `Sources/ExyteChat/Model/Message.swift`: `@Published open var recording: Recording?` e
    `public struct Recording` (`duration`, `waveformSamples`, `url`, `mimeType`, `size`);
  - `Sources/ExyteChat/Views/MessageView/MessageView.swift`: `if let recording = message.recording { recordingView(recording); messageTimeView() }`
    (~247 e ~308); `recordingView` (~553) chama `RecordWaveformWithButtons`;
  - `Sources/ExyteChat/Views/Recording/RecordWaveform.swift` (`RecordWaveformWithButtons` /
    `RecordWaveformPlaying`) e `RecordingPlayer.swift` (AVPlayer; nota: não é o caminho de
    transcrição; o decoder de transcrição deve ser independente);
  - `ChatView.messageBuilder` (~1750) hoje usa `params.defaultMessageView()` para áudio; usa
    balões próprios só para figurinha/GIF/enquete (`GifMessageBubble` em `GifPickerView.swift:144`,
    `PollMessageBubble` em `PollViews.swift:14`).
- **[PROPOSTA iOS]** para cumprir "dentro do mesmo balão, abaixo do player": pequena mudança no
  fork do ExyteChat, no mesmo estilo de `quotePreview`/`quoteAuthor` (mudanças 22/27 do fork):
  - adicionar a `ExyteChat.Message` um campo opcional (ex.: `@Published open var audioTranscription: AudioTranscription?`),
    com struct/estado (ex.: `running(progress)`, `done(text)`, `failed(message)`) e o rótulo já
    localizado ou chaves de texto;
  - em `MessageView`, dentro do bloco do balão, logo após `recordingView(recording)` e antes de
    `messageTimeView()`, desenhar o bloco: quando não há transcrição e não está rodando, o
    **atalho "Transcrever"** vai no rodapé do balão, ao lado oposto do horário/cadeado/tamanho
    (no balão de saída à esquerda; no de entrada à direita; largura do rodapé alinhada ao player
    de áudio enquanto o atalho aparece); com transcrição, rótulo pequeno "Transcrição no
    aparelho" + texto em itálico entre aspas com o tempo entre parênteses no fim
    (`“texto” (7,9 s)`, **sem lineLimit/reticências**: texto completo no balão); rodando mostra
    "Transcrevendo… X%";
    em erro mostra a frase curta e o atalho no rodapé de novo; usar
    `theme.colors.messageText(message.user.type)`/cor secundária do balão para legibilidade no
    balão rosa/colorido e no cinza; o atalho precisa de ação (callback/fechamento) que o app
    ligue ao fluxo de transcrição; acessibilidade `accessibilityLabel` com o texto completo
    incluindo a duração;
  - no `ChatViewMessage` (`ChatView.swift`), sobrescrever o novo campo lendo o cache/estado do
    manager; quando o estado mudar, atualizar a célula como o fork exige para redesenhar (ver
    padrão do sticker em `ChatView.swift:2760`, que troca o objeto/`triggerRedraw` porque o
    ExyteChat compara o objeto da lista);
  - no app, `ChatView` escuta as notificações do manager (padrão `.onReceive` de
    `kMonalMessageFiletransferUpdateNotice` ~2760 / `kMonalUpdatedMessageNotice` ~2781) e
    reatribui/redesenha só a mensagem afetada;
  - fluxo de entrega no fork: branch a partir de `isaCloud`, PR no `isaitgirl/ExyteChat` para
    `isaCloud`, merge antes do PR do app, atualizar `Package.resolved` e `docs/exytechat-fork.md`.
- Alternativa sem mexer no fork: desenhar um balão próprio de áudio no `messageBuilder` (clone de
  `GifMessageBubble`), reproduzindo player/waveform/menu/reações/horário. **Não recomendada**:
  duplica o player e o menu do ExyteChat; citar só se a equipe recusar a mudança no fork.
- Cores: o app tem `IsaCloudBubbleColors` (`IsaCloudColorMath.swift`, `GeneralSettings.swift`)
  para as cores dos balões próprios; o balão de áudio segue tema/cores do ExyteChat; validar
  contraste nos dois modos (claro/escuro) e com cor personalizada.

### 2.4 Configurações → Anexos — [EXISTE HOJE] + [IMPLEMENTAR]

- A tela é **`AttachmentSettings`** em `Monal/Classes/GeneralSettings.swift` (linha ~700),
  aberta por `GeneralSettings` ("General Settings", linha ~197; item **"Attachments"** linha
  ~240/246). `GeneralSettings` é apresentada por `MLSettingsTableViewController.m`
  (`GeneralSettingsRow`, ~415) via `[[SwiftuiInterface new] makeViewWithName:@"GeneralSettings"]`
  (`SwiftuiHelpers.swift:1250`); há também `ActiveChatsGeneralSettings`.
- Padrão de preferência: `GeneralSettingsDefaultsDB` com `@defaultsDB("chave")`
  (`GeneralSettings.swift:~49–196`); listas de opções com `Form`/`Section`/`SettingsToggle`/
  `Picker`.
- **[IMPLEMENTAR / PROPOSTA]**:
  - adicionar uma `Section(header: Text("Transcrição de áudio (no aparelho)"))` em
    `AttachmentSettings` (pode ficar junto do Form existente, antes/depois de "General File
    Transfer Settings"/"Download Settings"/"Upload Settings"/"GIFs");
  - estado observável compartilhado do `TranscriptionModelManager` (singleton) via
    `@ObservedObject`/`@StateObject` ou notificações; atualizar na thread principal;
  - linhas "Modelo leve"/"Modelo preciso" com summary dinâmico e ações descritas na §1.3
    (confirmação de download/cancelamento/remoção, seleção do ativo); botão "Remover modelos
    baixados" com confirmação; nota de privacidade/licença não selecionável;
  - persistir o modelo ativo em `UserDefaults` (ex.: chave `transcription_model` via
    `@defaultsDB("transcription_model")` em `GeneralSettingsDefaultsDB`, ou direto no manager);
    padrão = primeiro modelo instalado; limpar se o arquivo não existir (restauração/limpeza);
  - exibir espaço livre/aviso de espaço antes do download (padrão iOS: verificar
    `URLResourceValues.volumeAvailableCapacityForImportantUsage`).
- Textos na tabela da §2.9.

### 2.5 Banco local e escada de migrations — [EXISTE HOJE] + [PROPOSTA]

**Onde está o banco hoje:**
- `sworim.sqlite` no container do app group:
  `HelperTools getContainerURLForPathComponents:@[@"sworim.sqlite"]` (`HelperTools.m:1344`;
  caminho montado em `DataLayer.m:72`). Em build `.dev` sem app groups (Personal Team), o
  `HelperTools` cai para `Application Support` privado do app (`HelperTools.m:1350–1356`).
- Acesso: `DataLayer` (`Monal/Classes/DataLayer.h/.m`) usa `MLSQLite` (`MLSQLite.h`) com
  instância thread-local e transações `voidWriteTransaction`/`idReadTransaction`/etc. Exemplos
  de métodos de tabelas isaCloud em `DataLayer.m`: pendências de convite (`~2966`), círculos
  (`~3677`), mensagens agendadas (`~3782`, tabela `isacloud_scheduled_message`, migration 11).
- Migrations: `Monal/Classes/DataLayerMigrations.m`:
  - escada do Monal (`dbversion` na tabela `flags`), até `7.013` (~1151);
  - **escada própria do isaCloud**, fora da escada do Monal, na flag
    **`isacloud_dbversion`**, via
    `+ (BOOL) updateISACloudDB:(MLSQLite*) db toVersion:(int) version withBlock:(monal_void_block_t) block`
    (`DataLayerMigrations.m:1227`) e `+ (void) migrateISACloudDB:(MLSQLite*) db`
    (`:1257`). A escada isaCloud está hoje em **`toVersion:15`** (`:1431`; 13 =
    supervision, 14 = aviso falso no Notas, 15 = flag de autodecrement, no build 159);
    `migrateISACloudDB:` roda dentro da transação de `migrateDB:withDataLayer:` (~1169) com
    `PRAGMA foreign_keys=off` antes e `on` depois (~1204–1215).
  - Cada passo é **aditivo/idempotente**: `IF NOT EXISTS` para tabelas/índices e checagem
    `pragma_table_info(...)` antes de `ALTER TABLE ADD COLUMN` (exemplos migrations 5–13).
- Padrões de dependência por `message_history_id`: `reactions` e `filetransfer_info`
  (migrations 7.002/7.004, `DataLayerMigrations.m:~977/996`) usam
  `FOREIGN KEY(message_history_id) REFERENCES message_history(message_history_id) ON DELETE CASCADE`.
  **Atenção:** o gap-fill do canal leve
  (`DataLayer.m:1788 isaCloudMoveLiveMessagesAfterGapFillInChat:...`) copia linhas de
  `message_history` para novos `message_history_id`s e move explicitamente `filetransfer_info` e
  `reactions` (`UPDATE ... SET message_history_id=? WHERE message_history_id=?`, ~1823) antes de
  apagar a linha antiga. Qualquer tabela nova presa a `message_history_id` precisa ser movida lá
  também, senão a transcrição é perdida no gap-fill.
- Deletações/limpezas existentes em `DataLayer.m`:
  - `clearMessagesWithBuddy:onAccount:` (`:2184`) — apaga histórico de uma conversa (é chamado
    também em `removeAccount`/reset de contato em `:731`); usa `PRAGMA secure_delete=on`;
  - `autoDeleteMessagesAfterInterval:` (`:2203`) — expiração automática de mensagens;
  - `retractMessageHistory:` (`:2231`) — retratação (também apaga arquivo de áudio via
    `MLFiletransfer deleteFileForMessage:`; a linha de `message_history` **não** é apagada, vira
    `message=''`, `messageType=Text`, `retracted=1`);
  - `deleteMessageHistoryLocally:` (`:2245`) — apaga uma mensagem localmente;
  - `removeAccount:` (`:572`) — apaga a conta em transação com `secure_delete=on`, remove
    arquivos de filetransfer, limpa FTS e apaga explicitamente tabelas isaCloud sem FK
    (`isacloud_pending_invites`, `isacloud_circles`, `isacloud_circles_meta`);
  - `deleteMuc:forAccountID:` (`:1657`) só apaga `muc_favorites` (não apaga mensagens); apagar
    conversa usa o caminho de limpeza de mensagens.
  - `MLFiletransfer deleteFileForMessage:` (`MLFiletransfer.m:688`) apaga o cache do arquivo.

**Modelo de dados proposto — [PROPOSTA iOS a confirmar]:**

Criar a tabela na escada isaCloud (**`isacloud_dbversion` 15 → 16**; não mexer na escada do
Monal). Espelha o Android, adaptada à chave real do iOS:

```sql
CREATE TABLE IF NOT EXISTS isacloud_transcription (
    message_history_id INTEGER NOT NULL PRIMARY KEY,
    account_id         INTEGER NOT NULL,
    buddy_name         TEXT NOT NULL,
    body               TEXT NOT NULL,
    model              TEXT,
    duration_ms        INTEGER NOT NULL DEFAULT 0,
    created_at         INTEGER NOT NULL,
    FOREIGN KEY(message_history_id)
        REFERENCES message_history(message_history_id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS isacloud_transcription_chat
    ON isacloud_transcription(account_id, buddy_name);
```

- **Chave `message_history_id`** (não `message_uuid` como no Android): no iOS a referência
  canônica de mensagem nas tabelas derivadas (`reactions`, `filetransfer_info`) é
  `message_history_id`, e é o que `ChatViewMessage`/`MLMessage.messageDBId` carrega. O
  `messageId` de cliente não é único/confiável em MUC/canal.
- Campos `account_id`/`buddy_name` facilitam limpeza por conta/conversa e diagnóstico; a chave
  primária é a FK de mensagem com `ON DELETE CASCADE` (como reactions/filetransfer_info).
- `body` é o texto da transcrição; `model` guarda o id (`base`/`small`); `duration_ms` guarda o
  tempo total do trabalho de transcrição em milissegundos (0 para linhas antigas/sem duração);
  `created_at` em epoch segundos (padrão das tabelas isaCloud; ou millis como no Android se
  preferirem — escolher um e documentar). O Android também adicionou `duration_ms` na v4 sem
  bump de versão porque a v4 ainda não tinha sido publicada, com auto-cura da coluna em bancos
  `.dev` existentes; no iOS a tabela já nasce com a coluna na migration 16 (não há banco v16
  publicado) e a auto-cura pode usar `pragma_table_info` para adicionar a coluna se um build
  local anterior à coluna existir.
- **Migration 16** em `DataLayerMigrations.m`, dentro de `migrateISACloudDB:`, depois do passo 15 e
  antes do `MLMessageSearch catchUpIndexInDatabase:`. Conferir o último número antes de codar: um
  passo com número já usado **não roda** em quem já atualizou:
  ```objc
  [self updateISACloudDB:db toVersion:16 withBlock:^{
      [db executeNonQuery:@"CREATE TABLE IF NOT EXISTS isacloud_transcription (...) ;"];
      [db executeNonQuery:@"CREATE INDEX IF NOT EXISTS isacloud_transcription_chat ON isacloud_transcription(account_id, buddy_name);"];
  }];
  ```
- **Auto-cura** — [PROPOSTA]: no fim de `migrateISACloudDB:` (roda a cada abertura) executar
  novamente `CREATE TABLE IF NOT EXISTS`/`CREATE INDEX IF NOT EXISTS` num helper idempotente
  (ex.: `+ (void) ensureTranscriptionTable:(MLSQLite*) db`), para recriar a tabela se a flag
  avançou mas a tabela sumiu/corrompeu (equivalente ao auto-cura do `onOpen` do Android).
- **Gap-fill**: em `isaCloudMoveLiveMessagesAfterGapFillInChat:...` (`DataLayer.m:1788`), junto
  das linhas que movem `filetransfer_info` e `reactions` (~1823), adicionar
  `UPDATE isacloud_transcription SET message_history_id=? WHERE message_history_id=?`.
  **Job em andamento e estado em memória** também usam o ID antigo: o `TranscriptionManager` deve
  escutar `kIsaCloudMessagesMovedNotice` (postada em `MLMucProcessor.m`, com `oldIds`/`newIds` na
  mesma ordem) e trocar o ID do job, do progresso/erro e do cache. Ao salvar, conferir se a mensagem
  ainda existe e não foi retratada; se não, descartar o resultado sem erro.
- **Limpezas** (coerentes com o Android):
  - `deleteMessageHistoryLocally:`, `clearMessagesWithBuddy:`, `autoDeleteMessagesAfterInterval:`
    — a FK `ON DELETE CASCADE` limpa junto; ainda assim, manter transações existentes com
    `secure_delete=on` para o texto não ficar em páginas livres;
  - `retractMessageHistory:` — apagar explicitamente a linha da transcrição (o áudio é apagado e
    a mensagem deixa de ser áudio; não é um DELETE de `message_history`);
  - `removeAccount:` — apagar explicitamente por `account_id` junto das outras tabelas isaCloud
    (`isacloud_pending_invites`/`isacloud_circles`), antes de apagar a conta;
  - opcional: `pruneOrphans` na abertura (equivalente ao Android), por SQL
    `DELETE FROM isacloud_transcription WHERE message_history_id NOT IN (SELECT message_history_id FROM message_history)`.
- **Métodos no `DataLayer`** (padrão `isacloud_scheduled_message` / `reactions`):
  `getTranscriptionForHistoryId:`, `saveTranscriptionForHistoryId:accountID:buddy:body:model:createdAt:durationMs:`
  (`INSERT ... ON CONFLICT(message_history_id) DO UPDATE`), `deleteTranscriptionForHistoryId:`,
  `deleteTranscriptionsForAccount:`, `deleteTranscriptionsForBuddy:accountID:`,
  `moveTranscriptionFromHistoryId:toHistoryId:`. Expor em `DataLayer.h` (framework
  `monalxmpp`); uma camada Swift `TranscriptionStore` (cache em memória por historyId + leitura
  lazy, padrão do `TranscriptionStore` Android) pode ficar em `monalxmpp` por cima desses
  métodos. Não usar `MLMessage`/`message_history` para guardar o texto.
- **Downgrade seguro**: um app antigo (que só conhece até a versão 15 da escada isaCloud) não roda
  nenhum passo novo e ignora a tabela; a flag `isacloud_dbversion` fica em 16 e o app novo não
  re-roda passos já feitos (a tabela continua lá). Se o banco antigo voltar de backup para a
  versão nova, a escada roda até a 16 e cria a tabela. Não usar `ALTER` destrutivo.
- **Testes** — [IMPLEMENTAR]: `MonalXMPPUnitTests` com Swift Testing, no padrão de
  `MessageSearchTests.swift` (banco temporário `MLSQLite.sharedInstance(forFile:)`, transação,
  `CREATE TABLE`/linhas antigas). Adicionar testes para: banco no esquema v15 sem a tabela →
  passa a rodar o passo 16 e cria tabela/índice preservando mensagens/reações/filetransfer;
  idempotência (rodar duas vezes); CRUD incluindo `duration_ms` (round-trip e formato de exibição
  com vírgula em pt-BR e `min`/`s` a partir de 60 s); `ON DELETE CASCADE` ao apagar mensagem;
  retratação; `removeAccount`; gap-fill move a transcrição; `pruneOrphans`; downgrade (flag 16,
  tabela existente → nenhum passo re-executa). Pode ser necessário expor o passo/helper de teste em
  `DataLayerMigrations` (ex.: um método de classe para rodar a escada num `MLSQLite` de teste,
  mantendo `migrateDB:withDataLayer:` intacto).

### 2.6 Backup, restore e exportação — [EXISTE HOJE] + decisão recomendada

**O que existe hoje no iOS:**
- Não há um "backup próprio" do app como o `.ceb` do Android.
- O **backup do sistema (iCloud/iTunes)** inclui o container do app group onde está
  `sworim.sqlite` por padrão: **nada exclui o banco** do backup (o único uso de
  `isExcludedFromBackup` hoje é o da lista do fediverso, em `FediverseCore.swift:625`, padrão a
  reaproveitar para os modelos), e `PasswordMigration.swift` confirma que restaurar backup do iCloud desativa
  contas até reentrar a senha (o banco volta, o Keychain não).
- O **export/import de banco** existe em `DebugView.swift` (`LogFilesView`, seção "Database
  Files", linha ~93): **"Main Database"** chama `DataLayer.exportDB()` (`DataLayer.m:355` —
  `MLSQLite vacuumInto:` para um `sworim_<uuid>.db` temporário, depois comprimido com gzip), e
  **"Import Database…"** copia para `import-sworim.sqlite` no container; na próxima abertura
  `HelperTools applyPendingDatabaseImport` (`HelperTools.m:1270`) troca `sworim.sqlite` e roda as
  migrations. Esse fluxo é um **VACUUM do banco inteiro**, portanto leva todas as tabelas
  (inclusive as isaCloud).
- Também existe o fluxo visível ao usuário **"Importar do Monal"** (`ImportFromMonalView` em
  `SwiftuiHelpers.swift:1518`) que usa o mesmo `import-sworim.sqlite`. Depois do import, o
  `DataLayer sharedInstance` limpa cache de avatares (`DataLayer.m:314–323`).
- **Modelos de transcrição ainda não existem**; nada de exclusão de backup para eles hoje.

**Decisão recomendada — [PROPOSTA iOS, coerente com o Android]:**
1. **Transcrições ficam em `sworim.sqlite`** (`isacloud_transcription`) como cache local
   derivado. Como o banco já vai no backup do sistema (iCloud/iTunes) junto com as mensagens, a
   transcrição viaja com ele de forma coerente (mesmos `message_history_id` ao restaurar o mesmo
   banco). O **export/import de banco do DebugView/Importar do Monal** também leva as
   transcrições, pois exporta o banco inteiro — análogo ao backup automático do Android incluir
   o banco `isacloud`; a diferença é que no Android o `.ceb` filtra tabelas e no iOS não há
   export seletivo. **Não** alterar `DataLayer.exportDB()` para excluir a tabela nesta feature.
2. **Nunca enviar transcrições por XMPP** nem para servidores isaCloud; o banco local só sai do
   aparelho se a pessoa ativar backup do sistema ou exportar o banco manualmente (documentar a
   nota de privacidade de forma honesta: "O áudio é transcrito neste aparelho e não é enviado
   para servidores"; o backup local do aparelho, se ativado, inclui o banco como já inclui as
   mensagens).
3. **Modelos sempre fora do backup**: gravar em diretório dedicado (proposta:
   `HelperTools getContainerURLForPathComponents:@[@"whisper-models"]`), criar com
   `isExcludedFromBackup = true` (`URLResourceValues`) **antes** de baixar/gravar qualquer
   arquivo e garantir proteção de arquivo (`HelperTools configureFileProtectionFor:`). Motivo da
   escolha: `Library/Caches` pode ser purgado pelo sistema a qualquer momento (perderia 190 MB e
   obrigaria novo download), e `Documents` é visível em Arquivos; o container do app group não é
   exposto ao usuário e o flag de exclusão mantém o modelo fora do backup do sistema. Limpar
   `.part` antigos na inicialização e apagar `.part` em falha/cancelamento.
4. **Após restauração/importação**, o modelo não estará presente (ou estará excluído do backup):
   o manager deve considerar "não baixado" qualquer modelo sem arquivo `.bin` completo do tamanho
   esperado, limpar a preferência de modelo ativo se o arquivo não existir, apagar `.part`
   órfãos e mostrar "Toque para baixar" em Anexos. As transcrições antigas continuam visíveis no
   balão/menu; o usuário baixa o modelo de novo para transcrever novos áudios. Se o banco for
   restaurado em versão antiga (v15 ou anterior), a escada até a 16 cria a tabela.
5. Se no futuro o produto quiser excluir transcrições do backup do sistema, isso exigiria
   arquivo separado fora do SQLite ou exclusão explícita do banco — decisão diferente da acima;
   registrar em `docs/decisoes.md` se mudar.

### 2.7 Download de arquivos/mídia e gerenciamento de modelos — [EXISTE HOJE] + [PROPOSTA]

**O que existe hoje:**
- `HelperTools createBackgroundURLSession` (`HelperTools.m:4594`) cria uma sessão
  `backgroundSessionConfigurationWithIdentifier:kBackgroundURLSessionIdentifier` com
  `sessionSendsLaunchEvents = YES`, `sharedContainerIdentifier = kAppGroup`, `discretionary = NO`,
  delegada por `MLFiletransfer`. `kBackgroundURLSessionIdentifier` está em `MLConstants.h`
  (`im.monal.alpha.backgroundHttpFetch` em `IS_ALPHA`; `br.com.isacloud.messenger.backgroundHttpFetch`
  caso contrário).
- `MonalAppDelegate.m:539 application:handleEventsForBackgroundURLSession:completionHandler:`
  tem hoje um **MLAssert** de que o `identifier` é exatamente `kBackgroundURLSessionIdentifier`,
  cria a sessão e guarda **um** `backgroundURLSessionCompletionHandler`; o fim dos eventos vem
  por `MLFiletransfer URLSessionDidFinishEventsForBackgroundURLSession:` (~1487) →
  notificação `kMonalFiletransferEventsFinished` → `handleFiletransferEventsFinished` (~548/292).
- Ou seja, **não dá para usar a mesma sessão para modelos sem sujar o `MLFiletransfer`**, e um
  identificador novo derrubaria o app no assert se o app delegate não for atualizado.

**Proposta de encaixe (a confirmar):**
- Criar **sessão background própria** para modelos, com novo identificador em `MLConstants.h`
  (ex.: `kTranscriptionModelURLSessionIdentifier`, com variante `IS_ALPHA`; usar o mesmo esquema
  de bundle/app group, não o id fixo de outro app). Configuração no padrão do
  `HelperTools`: `background(withIdentifier:)`, `sharedContainerIdentifier = kAppGroup`,
  `sessionSendsLaunchEvents = true`, `discretionary = false`, `URLSessionDownloadTask` com
  `taskDescription = modelID`.
- Atualizar `MonalAppDelegate.m:539` para aceitar **os dois** identificadores (o de filetransfer
  e o de modelos) e manter tratamentos/completion handlers separados (não reutilizar o mesmo
  handler único para ambos). No delegate da nova sessão, `urlSessionDidFinishEventsForBackgroundURLSession`
  chama o completion correspondente (via notificação/delegate próprio, seguindo o padrão do
  `MLFiletransfer`, que já lida com freeze/desfrio).
- **Gerenciador de modelos** — [PROPOSTA] `TranscriptionModels.swift` +
  `TranscriptionModelManager.swift` no app `Monal` (o catálogo pode ficar em `monalxmpp`; manter
  URLSession/UI juntos; ver §2.11):
  - catálogo fixo `TranscriptionModels`: dois modelos (`base`/"Leve"/`ggml-base-q5_1.bin`/tamanho/
    SHA-256, `small`/"Preciso"/`ggml-small-q5_1.bin`/tamanho/SHA-256), base URL e validação de
    esquema/host (HTTPS; loopback só em `.dev`/teste);
  - singleton `TranscriptionModelManager`: estado/progresso por modelo (`notDownloaded`,
    `downloading(progress)`, `downloaded`, `active`, `failed`), modelo ativo persistido,
    `download(modelID)`, `cancelDownload(modelID)`, `setActiveModel(modelID)`,
    `removeAllModels()`, `installedURL(for:)`, `isInstalled(_:)`; `Combine`/NotificationCenter
    para a UI (Anexos, diálogo e balão);
  - download com `URLSessionDownloadDelegate`: progresso pelo `didWriteData`; ao terminar, mover
    para `whisper-models/<filename>.part` (ou arquivo temporário do sistema copiado em streaming),
    conferir **tamanho exato** e **SHA-256 incremental** (CryptoKit `SHA256()` com `update(data:)`
    em blocos; não `Data(contentsOf:)` nos 190 MB), só então mover de forma atômica para
    `<nome>.bin`; em qualquer erro/`cancel`, apagar `.part` e marcar `failed` (sem retry
    automático; toque tenta de novo); em sucesso, definir como modelo ativo;
  - persistência: arquivos no diretório de modelos (com `isExcludedFromBackup = true`, criação e
    proteção de arquivo via `HelperTools configureFileProtectionFor:`); estado ativo em
    `UserDefaults`; na inicialização limpar `.part` e validar modelo ativo por existência +
    tamanho (hash completo no boot de 190 MB é caro; hash é conferido no download; se quiser
    conferência forte após restore, fazer sob demanda ao carregar no engine);
  - sem encadear transcrição após o download (decisão fechada): o sucesso só atualiza estado/UI.
- **Alternativa mais simples para o MVP** (se a sessão background dedicada atrasar): usar
  `URLSession` foreground com delegate de progresso e escrever `.part` em disco; o download para
  quando o app é suspenso e pode ser retomado/refeito ao voltar. Como o pedido de arquitetura é
  background, a recomendação é a sessão dedicada; registrar a escolha em `docs/decisoes.md`.

### 2.8 Identificação de áudio local e checagem de "baixado" — [EXISTE HOJE] + [IMPLEMENTAR]

- Fonte: `MLMessage.messageType == kMessageTypeFiletransfer` + `MLMessage.fileInfo`
  (`MLFiletransferInfo`). `downloadState == DownloadStateComplete` ⇔ existe arquivo no cache
  (`fileURL`/`cacheFilePath` não nulos). `isAudio` = `mimeType` começa com `audio/`.
- O cache em claro ficou em `documentCache` após `MLFiletransfer handleFileDownload` (decifrado
  `aesgcm://`); portanto a transcrição lê o arquivo já decifrado e não toca em OMEMO.
- Checar também `fileURL` existente e `attributesOfItemAtPath` tamanho > 0, e
  `!msg.retracted && !msg.deletedLocally`.
- MIME ausente: enhance em helper novo (`TranscriptionAudio.swift`, §2.2) com fallback por
  `utType` / extensão; não alterar `MLFiletransferInfo.isAudio` se não for necessário (ou pelo
  menos manter o comportamento atual para não afetar UI de áudio existente).
- Mensagem própria ainda pendente (`ChatViewMessage.pendingUpload`) não tem `MLMessage`/fileInfo
  salvo → não transcrever nesse estado.

### 2.9 Strings, localização e ícones — [EXISTE HOJE] + [IMPLEMENTAR]

- Arquivos de strings do isaCloud:
  - `isaCloud/localization/Base.lproj/Localizable.strings` (inglês; hoje tem só as chaves
    próprias do isaCloud, mescladas no build com as do Monal);
  - `isaCloud/localization/pt-BR.lproj/Localizable.strings` (pt-BR, ~704 linhas).
- Regra (`docs/traducoes.md`): **chave = texto em inglês**, valor = tradução; adicionar a mesma
  chave em `Base` e `pt-BR`; **não** editar `Monal/localization/external` (vem do Weblate do
  Monal e é sobrescrito pelo script `scripts/isacloud-merge-localizations.sh`, que também troca
  "Monal" por "isaCloud" nos valores). O projeto no repo iOS usa `pt-BR` (igual ao guia de
  conferência); os arquivos Android têm `values/` (EN), `values-pt/` e `values-pt-rBR/`.
- Textos a adicionar (alinhados ao Android `strings_transcription.xml`):

| Inglês (chave) | pt-BR (valor) |
|---|---|
| On-device audio transcription | Transcrição de áudio (no aparelho) |
| Light model | Modelo leve |
| Accurate model | Modelo preciso |
| Remove downloaded models | Remover modelos baixados |
| Audio is transcribed on this device and is not sent to any server. Whisper models (MIT). | O áudio é transcrito neste aparelho e não é enviado para servidores. Modelos Whisper (MIT). |
| Tap to download (%@) | Toque para baixar (%@) |
| Downloading… %d%% | Baixando… %d%% |
| Downloaded — tap to use | Baixado — toque para usar |
| In use | Em uso |
| Download failed — tap to try again | Falha no download — toque para tentar de novo |
| Download %@ model? | Baixar o modelo %@? |
| The download is about %@ and is stored only on this device. Mobile data may be used. | O download tem cerca de %@ e será guardado só neste aparelho. Pode usar dados móveis. |
| Download | Baixar |
| Downloading the model… when it finishes, tap Transcribe again. | Baixando o modelo… quando terminar, toque em Transcrever novamente. |
| Cancel download? | Cancelar o download? |
| The partial download will be discarded. | O download parcial será descartado. |
| Keep downloading | Continuar baixando |
| %@ model in use | Modelo %@ em uso |
| Remove downloaded models? | Remover os modelos baixados? |
| Transcriptions already saved stay on this device, but you will need to download a model again to transcribe other audios. | As transcrições já salvas continuam neste aparelho, mas será preciso baixar um modelo de novo para transcrever outros áudios. |
| Models removed | Modelos removidos |
| Transcribe | Transcrever |
| Copy transcription | Copiar transcrição |
| Transcription copied | Transcrição copiada |
| Transcription | Transcrição (rótulo do clipboard) |
| On-device transcription | Transcrição no aparelho |
| “%@” | “%@” |
| “%@” (%@) | “%@” (%@) — o segundo `%@` é o tempo formatado, ex. `7,9 s` / `1 min 05 s` |
| On-device transcription: %@ | Transcrição no aparelho: %@ (acessibilidade) |
| Transcribing… %d%% | Transcrevendo… %d%% |
| To transcribe, choose a model. The audio is processed only on this device and is not sent anywhere. | Para transcrever, escolha um modelo. O áudio é processado só neste aparelho e não é enviado a lugar nenhum. |
| Light — %@ | Leve — %@ |
| Accurate — %@ | Preciso — %@ |
| Could not transcribe this audio. | Não foi possível transcrever este áudio. |
| No speech could be detected in this audio. | Não foi possível detectar fala neste áudio. |
| Audio too long to transcribe. | Áudio muito longo para transcrever. |
| Could not read this audio. | Não foi possível ler este áudio. |
| Could not load the model. | Não foi possível carregar o modelo. |
| Download a transcription model first. | Baixe um modelo de transcrição primeiro. |
| Transcription cancelled. | Transcrição cancelada. |

- Não há strings de notificação obrigatórias no iOS (não há canal/foreground service como o
  Android); se quiserem aviso local opcional, criar as chaves correspondentes.
- Ícones: o app já usa SF Symbols direto no código (`ChatView.swift`, `GeneralSettings.swift`)
  e assets em `Monal/Images.xcassets`/`Monal/Media.xcassets`. Para a feature não é preciso novo
  asset: usar SF Symbols existentes (`waveform`, `doc.on.doc`, `stop.circle`,
  `arrow.down.circle`, `trash`, `checkmark.circle`, `exclamationmark.circle`), e as cores do
  tema/`isaCloudPink`/`isaCloudBlue` já existentes.

### 2.10 Testes no iOS — [EXISTE HOJE] + [IMPLEMENTAR]

- Target `MonalXMPPUnitTests`, Swift Testing (`import Testing`, `@Test`, `#expect`). Roda com:
  `xcodebuild -workspace Monal/Monal.xcworkspace -scheme "Monal Tests" -destination "platform=iOS Simulator,id=<UDID>" ... -only-testing:MonalXMPPUnitTests test`
  (ver `docs/troubleshooting.md:116–120`; todos os arquivos de teste atuais passam).
- Padrões reais a seguir:
  - `Monal/MonalXMPPUnitTests/MessageSearchTests.swift` cria banco temporário
    `MLSQLite.sharedInstance(forFile:) as! MLSQLite`, `voidWriteTransaction`, tabelas e linhas —
    ótimo modelo para testes de migration/store;
  - `Monal/MonalXMPPUnitTests/PollsTests.swift` — regras puras (`Polls.swift` em `monalxmpp`);
  - `Monal/MonalXMPPUnitTests/IsaCloudConferenceTests.swift` — parse/validação de
    HTTP/URL com `IsaCloudConference.swift` compilado diretamente no target de testes;
  - arquivos app-only testados diretamente são adicionados à fase Sources de
    `MonalXMPPUnitTests` no `project.pbxproj`; arquivos em `monalxmpp` (ex. `TranscriptionModels.swift`,
    `TranscriptionStore` via `DataLayer`) ficam disponíveis com `import monalxmpp`.
- **[IMPLEMENTAR]** `TranscriptionTests.swift` (nome a confirmar) com:
  - catálogo: nomes, tamanhos, SHA-256, base URL HTTPS, rejeição de host não permitido/HTTP em
    produção, override local só em loopback;
  - regra de idioma (`pt`, `pt-BR`, `pt-PT` → `"pt"`; outros → `"auto"`);
  - helpers de PCM: downmix/resample para 16 kHz mono, trim de silêncio, detecção de sem fala,
    limite de 10 min (truncar/rejeitar conforme decisão do Android);
  - máquina de estados do manager: não baixado → baixando → baixado/ativo → erro; cancelamento
    limpa `.part`; remover modelos limpa ativos; hash/tamanho errado não instala; restauração
    com modelo ausente vira não baixado;
  - migration 16/CRUD/limpezas/gap-fill/downgrade (ver §2.5);
  - se possível, teste da transcrição de uma fixture curta real (`.m4a` e `.oga`) **sem** incluir
    modelo no repo (modelo fica fora do git; teste de engine pode ser manual/integrado, não
    depende de baixar 59 MB no CI).
- Sem testes de UI obrigatórios; validação visual/manual no simulador e iPhone conforme checklist
  da §4.

### 2.11 Propostas de arquivos e targets (para implementar)

| Arquivo proposto (pasta `Monal/Classes/` salvo indicado) | Target | Papel |
|---|---|---|
| `TranscriptionModels.swift` | `monalxmpp` (+ testes via `import monalxmpp`) | catálogo fixo, URL, tamanhos, SHA-256, validação, strings de modelo/erro? (strings de UI ficam nas `.strings`) |
| `TranscriptionStore.swift` / métodos em `DataLayer.h/.m` | `monalxmpp` | tabela `isacloud_transcription`, cache em memória/lazy, CRUD |
| `TranscriptionAudio.swift` (ou helpers equivalentes) | `monalxmpp` | identifica áudio local, regra de idioma, PCM signal helpers (downmix/resample/energia/trim) |
| `WhisperEngine.h/.mm` (facade ObjC++ sobre `whisper.cpp`) + `../../whisper.cpp/` (vendorizado) | `Monal` (app) | engine nativo, `load`/`transcribe`/`cancel`/`close` |
| `TranscriptionDecoder.swift` | `Monal` (app; + Sources dos testes) | decodifica `.m4a` e `.oga/.opus` via AVFoundation (`AVAudioFile`) → PCM 16 kHz mono float, 10 min, trim, sem fala |
| `TranscriptionManager.swift` | `Monal` (app) | fila/um job por vez, estado em memória, progresso/cancelamento, listener, salva no store |
| `TranscriptionModelManager.swift` | `Monal` (app) | download background próprio, progresso/estado, hash/tamanho, `.part`, storage excluído do backup, modelo ativo |
| `GeneralSettings.swift` (alterar `AttachmentSettings`) | `Monal` | nova Section de transcrição |
| `ChatView.swift` (alterar `MessageAction`, `menuItems`, `messageMenuAction`, `ChatViewMessage`, `.onReceive`) | `Monal` | menu/diálogo/estado no balão |
| Fork `isaitgirl/ExyteChat`: `Message.swift`, `MessageView.swift` (e localização se preciso) | fork `isaCloud` | desenhar transcrição abaixo do player dentro do balão |
| `MonalAppDelegate.m` / `MLConstants.h` / `HelperTools.h/.m` (alterar) | `Monal`/`monalxmpp` | identificador da sessão background de modelos, handler, URL base, path/proteção de arquivo |
| `MLFiletransferInfo`/`MLMessage` | — | **não precisa mudar** para o MVP (só usar); muda apenas se o fallback de mime for centralizado |
| `Monal/MonalXMPPUnitTests/TranscriptionTests.swift` | `MonalXMPPUnitTests` | testes |

Lembrete de projeto Xcode: Swift novo em `Monal/Classes` está no grupo de arquivos do projeto; os
arquivos do target `monalxmpp` e do app vivem em grupos/fases distintos; adicionar **manualmente**
em `project.pbxproj` (grupo + `PBXBuildFile`/Sources do target correto), como nos PRs recentes.
Se criar uma pasta nova (ex.: `Transcription/`), adicionar ao grupo correspondente; arquivos de
teste também precisam entrar em `MonalXMPPUnitTests` se forem app-only.

---

## 3. Plano de implementação em fases para o agente iOS

Cada fase é entregável e testável; o fork do ExyteChat pode andar em paralelo nas fases 2–4.

### Fase 1 — PoC do engine e da decodificação (sem UI final)

1. Vendorizar `whisper.cpp` no commit fixado `c331e9ca30b539cb5104150cabd654b6d6cd011c` (com
   `LICENSE`, sem exemplos/testes/modelos); script de build XCFramework/estática no Mac; ligar
   ao app `Monal` via facade ObjC++ (§1.5); medir tamanho e memória.
2. `WhisperEngine` (load/transcribe/progress/cancel/close) com parâmetros do §1.4; carregar
   modelo de um arquivo local (PoC pode usar modelo obtido manualmente para teste, nunca
   commitado); rodar em thread de background, não na main.
3. Decodificação: `.m4a` AAC via AVFoundation (incluindo gravação do `ChatAudioRecorder.swift`);
   validar `.oga`/`.opus` pelo mesmo caminho em iPhone real, no iOS 17 e com áudio gravado no Android;
   ponta a ponta: arquivo → PCM 16 kHz mono float → trim/sem fala/limite 10 min → Whisper →
   texto. Medir tempo realista por minuto de áudio (não prometer "alguns segundos").
4. Testes unitários dos helpers puros (PCM, idioma, sem fala, limite) e fixtures curtas; validar
   cancelamento no meio do `whisper_full` (não deixar thread/contexto vazando).
5. Medir 2, 4 e 6 threads, com `base` e `small`, em iPhone real (inclusive o XR) e registrar tempo e
   memória em `docs/decisoes.md`.
6. **Comparar com a transcrição nativa da Apple antes de fazer as telas.** Num Mac com macOS 26.7,
   `SpeechTranscriber` (iOS 26+) lista `pt_BR`, e `SFSpeechRecognizer` pt-BR informa suporte no
   aparelho; nada foi medido em iPhone. Usar cerca de 10 áudios reais (limpos, com ruído, curtos e
   longos) e comparar texto, tempo, memória e disponibilidade por aparelho. No `SFSpeechRecognizer`,
   exigir `requiresOnDeviceRecognition = true`, senão o áudio pode ir para a Apple.
   - O plano continua sendo o **Whisper**: cobre o iPhone XR (iOS 18) e fica igual ao Android.
   - Trocar ou combinar motores é decisão da Isadora, com os números na mão.

### Fase 2 — Modelos, download e Configurações → Anexos

1. `TranscriptionModels` (catálogo/URL/hashes/validação) + `TranscriptionModelManager` com
   sessão background própria (novo identificador em `MLConstants.h`, handler no
   `MonalAppDelegate`, completion handlers separados), progresso/cancelamento, `.part`,
   checagem exata de tamanho + SHA-256 incremental, rename atômico, diretório
   `whisper-models` com `isExcludedFromBackup=true` e proteção de arquivo, limpeza de `.part` e
   validação do ativo na inicialização; sem retry automático; sem encadear transcrição.
2. `AttachmentSettings` (em `GeneralSettings.swift`): nova Section com as duas linhas, estados,
   diálogos de download/cancelamento/remoção, nota de privacidade/licença, atualização na main
   thread; persistir modelo ativo.
3. Strings em `isaCloud/localization/{Base,pt-BR}.lproj/Localizable.strings` (§2.9).
4. Testes do catálogo/validação/estado; validar download real contra um servidor local em
   `.dev` (loopback) e depois contra `https://isacloud.com.br/install/models/` (já publicado);
   conferir `isExcludedFromBackup` (ex.: backup do simulador/arquivo
   `Attributes`), comportamento offline/erro/cancelar/remover.

### Fase 3 — Cache local, migration e fila de transcrição

1. `DataLayerMigrations.m`: passo `isacloud_dbversion` 16 + auto-cura idempotente; schema,
   métodos no `DataLayer.h/.m` (`TranscriptionStore`), gap-fill, retract, removeAccount, prune;
   testes de migration/CRUD/limpezas.
2. `TranscriptionManager` (fila um job por vez, estado em memória por `message_history_id`,
   apenas em runtime), `TranscriptionAudio` (condição de áudio local/baixado + idioma),
   `TranscriptionDecoder` + engine; worker em background thread com progresso 0..1, salva no
   store ao finalizar, descarta parcial em erro/cancelamento; erros amigáveis.
3. Integração com ciclo de vida do app: em segundo plano o job congela e continua na volta (§1.6);
   permitir refazer se o app tiver sido encerrado; trocar o ID no canal leve (§2.5); nada de logar
   texto. Testar memória com `small` em aparelho real/simulador.

### Fase 4 — Menu, diálogo e balão (app + fork ExyteChat)

1. Fork `isaitgirl/ExyteChat` (branch `isaCloud`): campo de transcrição em `Message` + bloco
   desenhado em `MessageView` abaixo de `recordingView` (rótulo, texto entre aspas, progresso,
   erro), com cores do balão e acessibilidade; PR no fork, merge, atualizar `Package.resolved` e
   `docs/exytechat-fork.md` (agente no Mac, onde o clone do fork existe).
2. App `ChatView.swift`: `ChatViewMessage` expõe o estado/cache; listener do manager atualiza a
   linha (padrão `triggerRedraw`/nova instância, ver sticker em `:2760`); `MessageAction`
   `.transcribe`/`.copyTranscription`/`.cancelTranscription`; `menuItems` com as condições
   fechadas; `messageMenuAction` executa; diálogo sem modelo com duas opções (download + aviso,
   sem auto-chain); copiar com `UIPasteboard` + aviso; cancelar.
3. Validar visual nos dois tipos de balão (próprio rosa/colorido e cinza de outro), claro/escuro,
   1:1/grupo/canal, com OMEMO, texto longo (sem corte + copiar).

### Fase 5 — Polimento, backup/restore, testes e documentação

1. Revisar erros/limites: sem fala, muito longo, falha de leitura, modelo ausente/corrompido,
   memória, espaço livre, cancelamento, remover modelos com transcrições salvas.
2. Backup/restore/exportação: validar backup do sistema/iCloud (ou simulador/arquivo) levando o
   banco com transcrições e não levando modelos; validar DebugView "Main Database" export/import
   e "Importar do Monal"; validar que modelo ausente após restore volta a "não baixado" e que
   transcrições antigas continuam visíveis; validar downgrade/upgrade de banco.
3. Rodar `MonalXMPPUnitTests` (ou só os novos testes) e o checklist manual da §4; atualizar
   `docs/` do iOS (decisões/estado) e `CHANGELOG.md`/`CHANGELOG-USERS.md` conforme as regras do
   repo iOS (`## Próximo build`, se for o caso) quando autorizado a commitar; conferir build
   `.dev`/TestFlight em iPhone real.

---

## 4. Riscos, divergências em relação ao Android e checklist de validação

### 4.1 Riscos e divergências (leia antes de codar)

1. **Ogg/Opus**: o AVFoundation leu o `.oga` de teste nos simuladores com iOS 18.6 e 27.0, sem
   biblioteca extra (§1.5). O risco que resta é iPhone real, iOS 17 e áudio gravado no Android:
   validar na fase 1.
2. **Segundo plano**: não existe foreground service/notificação de progresso como no Android.
   Download de modelo pode usar `URLSession` background (com sessão própria e app delegate
   ajustado); transcrição é só com o app ativo (janela curta de `beginBackgroundTask`). Não
   prometer transcrição concluindo com o app fechado. Só com CPU, o job congela com
   o app suspenso e continua na volta; se o app for encerrado, é refeito por ação explícita (§1.6).
3. **Backup do iOS inclui o banco por padrão**: o container do app group (onde está
   `sworim.sqlite`) entra no backup do sistema, e o export do DebugView faz VACUUM do banco
   inteiro. Se a tabela for criada em `sworim.sqlite`, transcrições irão junto (decisão
   recomendada, análoga ao backup automático do Android); modelos **precisam** de exclusão
   explícita (`isExcludedFromBackup`) e devem ser limpos/rebaixados após restauração. Validar
   que não se esqueceu do flag no diretório **antes** de baixar.
4. **Sessão background única atual**: `MonalAppDelegate` faz `MLAssert` só com
   `kBackgroundURLSessionIdentifier` e guarda um único completion handler. Criar sessão nova sem
   alterar o delegate derruba o app; com dois identificadores, separar os completion handlers
   para não liberar o handler errado. (Alternativa de MVP: URLSession foreground, mas menos
   robusta para 190 MB.)
5. **Memória/thermal/AParelhos modestos**: `small` (~190 MB de arquivo) + Whisper consome
   bastante RAM; carregar/liberar por job, threads conforme a medição da §1.4, um job por vez, sinos de
   `didReceiveMemoryWarning`, aviso de espaço livre; medir em aparelho real e documentar tempos
   realistas.
6. **Metal/Accelerate (whisper.cpp)**: Accelerate usa a CPU e entra na medição da fase 1. Metal fica
   fora do MVP: além de aumentar o build, pode derrubar o app ao ir para segundo plano (§1.6). Manter
   o mesmo commit do whisper.cpp e os mesmos hashes de modelos do Android.
7. **Fork do ExyteChat**: o balão e o player de áudio vivem no fork; para desenhar dentro do
   balão, seguir o fluxo do `docs/exytechat-fork.md` (PR no fork antes, revisão fixada em
   `Package.resolved` atualizada; o clone do fork `~/projects/isaCloud/ExyteChat` está no Mac,
   não neste host Linux). Sem isso, o texto não aparece no lugar certo ou o app compila a versão
   antiga do pacote.
8. **Motor só no app `Monal`**: não linkar whisper.cpp no `monalxmpp`, que a `NotificationService` e a
   `shareSheet` também carregam. O facade ObjC++ entra pelo `Monal-Bridging-Header.h` (§1.5).
9. **Privacidade**: a transcrição é local, mas o áudio já decifrado fica no cache `documentCache`
   (comportamento atual do Monal); a feature não deve copiar o áudio para lugar novo, nem logar
   transcrição/áudio, nem enviar nada. O download do modelo é a única requisição nova (HTTPS
   para `isacloud.com.br`, ou loopback em `.dev`); não usar `dl.isacloud.cc`.
10. **Modelos publicados em 26/12/2026**: `https://isacloud.com.br/install/models/` já serve
    `ggml-base-q5_1.bin` e `ggml-small-q5_1.bin` com os hashes da tabela. Para desenvolvimento
    local ainda se pode usar servidor local + override validado (loopback), sem deixar URL/hash
    alternativos no binário de produção; conferir os hashes baixados contra a tabela.
11. **Retratação/gap-fill**: áudio retratado tem o arquivo apagado; transcrição presa ao
    `message_history_id` deve ser movida no gap-fill do canal leve e apagada em retração/remoção
    de conta/conversa; senão sobra órfã ou some do balão. O job em andamento também precisa trocar de
    ID (`kIsaCloudMessagesMovedNotice`, §2.5).
12. **Expectativa de tempo**: `small` em celular pode levar dezenas de segundos por minuto de
    áudio; a UI deve mostrar progresso e permitir cancelar, sem prometer "alguns segundos".
13. **Catálogo/DebugView/Backup**: o fluxo "Importar do Monal" (`ImportFromMonalView`) também usa
    `import-sworim.sqlite`; garantir que o modelo ativo/arquivos `.part` sejam revalidados depois
    de qualquer troca/importação de banco (ex.: no início do gerenciador).

### 4.2 Checklist de validação

- [ ] `./gradlew` não é aplicável ao iOS; compilar no Mac com `pod install` e scheme `Monal` /
      `Monal Tests` (ver `docs/implementacao-video-conferencia-ios.md` §7 e
      `docs/troubleshooting.md`); rodar `MonalXMPPUnitTests` (somente o target unitário).
- [ ] Build `.dev` (`scripts/isacloud-dev-device.sh`) e instalar em iPhone real e simulador iOS
      18/26.x/27.x (evitar runtime com bug de emoji se for usar emojis; ver troubleshooting).
- [ ] Modelos: baixar "Leve" e "Preciso" em Anexos; progresso/estado; cancelar no meio (`.part`
      apagado); erro de rede e tentar de novo; tamanho/SHA errados (simular servidor local)
      não instalam; trocar modelo ativo; remover modelos (transcrições salvas continuam); nota
      de privacidade/licença visível; confirmação de dados móveis/tamanho.
- [ ] Sem modelo: menu "Transcrever" abre diálogo com as duas opções; escolher inicia download e
      mostra aviso; **não** transcreve sozinho ao terminar; depois de baixado, tocar em
      Transcrever inicia e mostra "Transcrevendo… X%".
- [ ] Formatos: `.m4a`/AAC gravado no próprio iOS; `.m4a`/AAC recebido; `.oga`/Opus recebido do
      Conversations/isaCloud Android, em iPhone real e no iOS 17; `.opus`/`.ogg` se possível; áudio inválido/corrompido →
      erro "Não foi possível ler este áudio.".
- [ ] Conversas: 1:1, grupo OMEMO, canal público; mensagem enviada e recebida; áudio próprio
      pendente de upload não mostra Transcrever até baixar/salvar; áudio não baixado não mostra
      Transcrever (mostrar/baixar normalmente pelo fluxo existente).
- [ ] Balão: atalho "Transcrever" visível em áudio local sem transcrição e ausente quando já há
      transcrição/está rodando; tocar no atalho inicia a transcrição (ou abre o diálogo de modelos);
      rótulo "Transcrição no aparelho" + texto entre aspas abaixo do player, sem limite de linhas
      (texto completo), com o tempo entre parênteses depois das aspas (`“texto” (7,9 s)` em pt-BR; `1 min 05 s` acima de
      1 min; linha antiga com `duration_ms=0` só com aspas); texto completo em Copiar transcrição;
      legível no balão rosa/cor personalizada e no cinza, modo claro e escuro; VoiceOver lê a
      transcrição; mensagem/lista não entram em busca nem alteram `message_history`; nenhuma
      stanza XMPP é enviada (conferir log/omemo).
- [ ] Erros amigáveis: sem fala (áudio em silêncio), áudio > 10 min (rejeitar/avisar), falha de
      leitura/corrompido, modelo ausente/corrompido; cancelar libera o job e não salva partial;
      um job por vez (tentar outra mensagem durante execução). Progresso: conferir que o
      percentual/“Transcrevendo… X%” anda em valores intermediários durante o encoder e a
      decodificação (não só 0 → 100), incluindo cancelamento no meio do encoder.
- [ ] Idioma: aparelho em português (pt-BR, pt-PT) usa `"pt"`; aparelho em inglês/espanhol usa
      `"auto"` (conferir com áudio em pt e em outro idioma).
- [ ] Limpeza: apagar mensagem localmente, retrair (arquivo apagado; transcrição some),
      limpar conversa, apagar conta, expiração automática, gap-fill de canal leve mantém a
      transcrição ligada à mensagem movida; abrir banco após downgrade/upgrade sem erro.
- [ ] Backup/restore: backup do sistema (iCloud/iTunes ou cópia do container no simulador) leva
      `sworim.sqlite` com transcrições e **não** leva `whisper-models`; restaurar em outro
      aparelho/simulador deixa transcrições visíveis e modelos como "não baixado"; export
      "Main Database"/import do DebugView e "Importar do Monal" funcionam e rodam migration;
      `.part` órfão é limpo.
- [ ] Configurações → Anexos: textos EN e pt-BR; estados de download; remover modelos; nada
      quebra a tela de Anexos existente (autodownload, upload, GIFs).
- [ ] Performance/privacidade: medir tempo e memória com `small` em aparelho real; conferir que
      nada do áudio/transcrição vai para logs, XMPP, analytics/crash; única rede nova é o
      download do modelo na base oficial.
- [ ] Atualizar a documentação/decisões do iOS e o changelog conforme regras do repo iOS quando
      a Isadora pedir commit/release (não fazer PR no Monal upstream; seguir `docs/build-e-branches.md`).

---

## 5. Referências no repo Android (para consulta)

- `docs/decisoes-transcricao-audio.md` — decisões fechadas e validação Android.
- `eu.siacs.conversations.transcription`: `TranscriptionModels`, `TranscriptionModelManager`,
  `ModelDownloadWorker`, `PcmDecoder`/`PcmSignal`, `TranscriptionManager`, `TranscriptionWorker`,
  `TranscriptionNotifications`, `TranscriptionUtils`; `TranscriptionStore` e
  `IsacloudDatabase` (migration 3 → 4).
- Na tela Android: `AttachmentsSettingsFragment`, `message_context.xml`,
  `ConversationFragment`, `MessageAdapter.displayAudioMessage`/`item_message_content.xml`.
- Strings equivalentes: `src/main/res/values/strings_transcription.xml`,
  `values-pt/strings_transcription.xml` e `values-pt-rBR/strings_transcription.xml`.

No repo iOS, relacionar também `docs/implementacao-video-conferencia-ios.md` (formato de guia e
regras de projeto Xcode/localização), `docs/implementacao-enquetes-ios.md` (migrations isaCloud e
modelo de dados), `docs/exytechat-fork.md` (fork do balão) e `docs/traducoes.md` (strings).
