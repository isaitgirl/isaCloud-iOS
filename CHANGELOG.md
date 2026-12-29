# Changelog do isaCloud para iOS

Mudanças do fork isaCloud sobre o Monal. A lista do que está feito e do que falta está em [ROADMAP.md](ROADMAP.md).

## 0.0.1 (build 163) — 29/12/2026

Enviado ao TestFlight às 18:42 e instalado no `.dev` do iPhone. Branches `feature/fediverso-parceiros`, `feature/fediverso-lista-amigos` e `feature/persistir-visibilidade-contas`, mescladas direto na `isaCloud`. Fork do ExyteChat na revisão `3733a3e`. Testado no simulador iOS 18.6.

### Novidades
- **Amigos do fediverso em servidores parceiros.** A tela do Fediverso ganha a opção "Usar também servidores parceiros" (`<peers accepted/>`), desligada por padrão e exibida só quando o servidor da conta tem parceiros. A lista deles abre numa folha, em ordem alfabética. Ao ligar, o app esquece as perguntas já feitas e procura na hora e de novo 75 s depois. O amigo confirmado por um parceiro (atributo `peer` do `<match/>`) aparece com "Confirmado por …". Igual ao Android; protocolo em `docs/contrato-fediverso.md`.

### Melhorias
- **Lista de amigos do fediverso igual à do Android.** Sai o avatar redondo (para quem ainda não é contato, era só a letra do JID, que muitas vezes não batia com o nome), "Adicionar" vira texto rosa e "Confirmado por …" fica em azul (`isaCloudPartner`, com versão para o modo escuro), quebrando a linha em vez de cortar o domínio.
- **Olho das contas fica guardado.** A escolha do olho da lista de contas (ocultar as conversas de uma conta) sai da memória e passa a ser gravada em `[HelperTools defaultsDB]` (chave `isaCloudHiddenChatListAccounts`, array dos ids das contas), pelos métodos `+[HelperTools hiddenChatListAccountIDs]`, `isChatListAccountHidden:` e `setChatListAccount:hidden:`; `ActiveChatsViewController` só repassa. Ao desativar a conta (`-[DataLayer updateAccounWithDictionary:]` com `enabled` falso, ou `disableAccountForPasswordMigration:`) ou removê-la (`-[MLXMPPManager removeAccountForAccountID:]`), a escolha é apagada, então a conta reativada volta visível. Igual ao Android 2.21.2-118, que guarda no banco; no iOS não foi para o banco para não exigir migração. Contador de não lidas, notificações e busca não mudam.

### Correções
- **VoiceOver no menu de contas.** Linhas como "Privacidade" e "Novidades do isaCloud" eram lidas com o endereço de uma conta conectada ao fediverso: a célula reaproveitada mantinha o rótulo de acessibilidade. `MLSettingsTableViewController` agora o limpa a cada uso.

### Testes
- `FediverseCoreTests`: leitura dos parceiros no vínculo (ordem, repetidos, sem parceiros) e perguntas esquecidas ao religar.
- Simulador iOS 18.6, com parceiros fictícios num servidor de teste: lista em ordem alfabética, opção guardada ao reabrir a tela e escondida numa conta vinculada de servidor sem parceiros. "Confirmado por …" conferido no iPhone em 29/12/2026, com dois servidores de verdade, e a lista nova de amigos também, no tema escuro.
- `ChatListAccountVisibilityTests`: conta desconhecida visível, gravação e leitura, chave apagada ao mostrar a última, valor inválido e conta nula.
- Olho das contas no simulador iOS 18.6: conta oculta continua oculta ao encerrar e reabrir o app; desativada e reativada, volta visível. Remoção de conta não foi testada no app.
- Testes do app: 66 XCTest e 407 swift-testing, sem falhas.

## 0.0.1 (build 162) — 26/12/2026

Enviado ao TestFlight às 17:01 e instalado no `.dev` do iPhone. Branches `feature/linha-do-audio`, `feature/figurinhas-indice` e `feature/figurinhas-zip`, mescladas direto na `isaCloud`. Fork do ExyteChat na revisão `3733a3e`. Testado nos simuladores iOS 18.6 e 27.0.

### Novidades
- **Linha do andamento no áudio.** O balão ganhou uma linha com uma bolinha que anda junto com a reprodução, em qualquer velocidade. Com o áudio iniciado, dá para arrastar a bolinha ou tocar num ponto da linha. O ExyteChat só desenhava a onda sonora, que o app nunca preenche, e o espaço ficava vazio. Fork do ExyteChat na revisão `3733a3e`.
- **Exportar e importar figurinhas em ZIP, compatível com o Android.** Menu "⋯" na folha de figurinhas (e botão na biblioteca vazia), com seleção, contagem e resultado. Formato `isacloud-stickers` v1 (`manifest.json` + `images/<sha256>`), o mesmo do Android; nada muda no XMPP. `StickerZip.swift` lê e grava o ZIP com o zlib do sistema, sem dependência nova; `StickerArchive.swift` valida o contrato e os limites (2000 figurinhas, 16 MiB por imagem, 256 MiB no total); `StickerLibrary.importEntries` preserva id, datas e favorito, e não duplica imagem.

### Melhorias
- **Velocidade por áudio.** O 1,5x ou 2x vale só para o balão em que foi escolhido, e os outros tocam em 1x. A escolha fica só na memória do player, até sair da conversa (no build 161 era geral e gravada).

### Correções
- **Ir para um ponto do áudio** usa a duração do arquivo, e não a da mensagem, que pode faltar, e não aplica mais a posição ao áudio que estava aberto antes.
- **GIF em branco ao abrir uma folha.** O primeiro quadro se perdia quando a visão mudava de tamanho e só voltava quando a animação avançava; `GifImageView` o desenha de novo depois do layout (visto no simulador do iOS 18).
- **Biblioteca de figurinhas protegida** (`StickerLibrary.swift`, separado de `Stickers.swift`). Um `index.json` que não pôde ser lido abria a biblioteca vazia, e a figurinha seguinte gravava por cima dele. Agora nada é gravado enquanto o índice não for lido, e a leitura é refeita quando o aparelho é desbloqueado ou a folha é aberta. O índice danificado vira `index.json.corrupt` e é refeito pelas imagens da pasta, com as datas dos arquivos e sem as favoritas. Imagens fora do índice voltam à biblioteca.

### Testes
- `AudioSpeedTests` (fork): posição do toque na linha, limites do andamento, ponto de destino e velocidade mantida depois do salto.
- `StickerArchiveTests` (app): ida e volta, ZIP com deflate como o do Android, arquivos hostis, cortados e adulterados.
- `StickerLibraryTests` (app): índice ilegível, danificado e com imagens de fora, exclusão. `StickerFormatTests` entrou no alvo de testes.

## 0.0.1 (build 161) — 26/12/2026

Enviado ao TestFlight às 15:28 e instalado no `.dev` do iPhone. Branch `feature/transcricao-audio`, mesclada direto na `isaCloud`. Fork do ExyteChat na revisão `0d849a0`. Testado nos simuladores iOS 18.6 e 27.0.

### Novidades
- **Transcrição de áudio no aparelho (Whisper).** Botão "Transcrever" no rodapé do balão de áudio e no menu da mensagem, com porcentagem, "Cancelar", texto completo no balão (rótulo "Transcrição no aparelho" e tempo gasto) e "Copiar transcrição". O áudio não sai do aparelho e nada muda no XMPP. Motor: whisper.cpp v. `c331e9ca` só em CPU, em `whisper/`, compilado por `scripts/build-whisper-ios.sh` e ligado só ao app (extensões e `monalxmpp` ficam sem ele).
- **Modelos em Ajustes → Configurações Gerais → Anexos.** Leve (57 MB) e Preciso (181 MB), baixados sob demanda numa `URLSession` de segundo plano própria, com conferência de tamanho e SHA-256, fora do backup. O download termina mesmo com o app encerrado pelo sistema.
- **Velocidade do áudio: 1x, 1,5x e 2x.** Pílula ao lado da duração, no áudio que está tocando ou pausado no meio; o tom da voz não muda e a escolha vale para os próximos áudios, também depois de fechar o app. Ao pausar, o balão guarda o tempo restante e a barra (antes voltava ao começo, embora o áudio continuasse de onde parou). Tudo no fork.
- **Tipo de chamada numa folha que sobe de baixo (iPhone, iOS 26+).** O `UIAlertController` virava um balão preso ao topo; agora é a `CallTypeSheet`, com ícones de telefone e câmera. iOS 18, iPad e Mac seguem com o diálogo do sistema.
- **Tradução:** "What call do you want to place?" ganhou pt-BR no override do isaCloud (o do Monal estava em inglês).
- **Banco:** tabela `isacloud_transcription` (passo 16 da escada `isacloud_dbversion`), apagada junto com a mensagem, a retração ou a conta, e que acompanha a troca de id do canal leve.
- **Segundo plano:** uma transcrição por vez. No congelamento o motor para, e a transcrição recomeça sozinha na volta; nada é gravado no banco com o app em segundo plano.

### Testes
- `TranscriptionTests` e `TranscriptionFileTests` (app), `AudioTranscriptionTests` e `AudioSpeedTests` (fork).

## 0.0.1 (build 160) — 24/12/2026

Enviado ao TestFlight às 11:04 e instalado no `.dev` do iPhone. Branch `feature/logs-para-suporte`, mesclada direto na `isaCloud`; a correção do C53 entrou direto na `isaCloud`.

### Novidades
- **Logs para suporte sempre à mão.** A tela de Depuração agora aparece em Ajustes → Sobre, como "Logs e diagnóstico", em todos os builds. As opções avançadas (UDP, Crash Testing, Extra Settings e Reconnect All) continuam escondidas e liberam com 17 toques na versão, também em DEBUG (com um aviso). Sem liberar, a tela mostra só os logs, as medições, as métricas e a remoção de aparelhos OMEMO.
- **Log longo ligado por padrão, sem texto de mensagens.** `IsaCloudLogLongo` vem `YES` (quem desligou na mão continua desligado). Limite de 10 arquivos de 25 MB por pasta, cota de 250 MB (app e extensões somam até cerca de 500 MB). `MLLongLog isaCloudRedactedText:` troca por `[redacted N]` o conteúdo de `body`, `subject`, `html`, `reaction`, `url`, `password`, `token` e dos elementos SASL (mantendo tags e atributos), os valores das consultas ao banco, a chave dos links `aesgcm://`, o valor de `token=` e o texto das linhas `Decrypted:`, `notification manager should show notification`, `Not showing preview for`, `Deleting file for url` e `Got direct text file item:`. Os bytes crus (`RECV(n):`) não entram mais no log longo. O rawlog não muda.
- **Vários logs de uma vez.** A lista de logs mostra nome curto numa linha (origem e data local, tamanho à direita), com caixa de marcação, "Selecionar tudo" e uma linha "Log longo (últimas N h)", marcada por padrão quando o log longo está ligado. Os botões "Enviar para a equipe do isaCloud" e "Compartilhar…" geram um único `isacloud-logs-b<build>-<data>Z.tar.gz` (`IsaCloudLogArchive`: tar ustar escrito em blocos de 1 MB, gzip nível 6), com conferência de espaço livre (1,3 × o tamanho) e trabalho fora da thread principal.
- **Envio para reports@.** `MLCrashReporter sendLogArchive:completion:` manda o arquivo cifrado por OMEMO, uma tentativa, sem a outbox de crash. Limite de 100 MB e do upload do servidor; tempo limite de 60 s + 1 s a cada 100 KB (máximo 15 min); resposta atrasada não gera mensagem. Confirmação antes do envio; falha oferece "Compartilhar…" com o mesmo arquivo.
- **Título e grupos.** A tela mostra o título "Logs e diagnóstico"; a lista traz o log longo primeiro (com o tamanho antes do gzip, `MLLongLog sizeForHours:`), depois os logs do App, das Notificações e das demais extensões, um box por origem.
- **Visual igual ao das Configurações Gerais.** As listas da tela "Logs e diagnóstico" (e das abas avançadas) usam `insetGrouped`, com margens e cantos arredondados, sem a margem extra em volta da tela.
- **Remoção de aparelhos OMEMO antigos na mesma tela.** A `OmemoClearDevicesRow` saiu do Extra Settings e fica em "Aparelhos da sua conta", sempre visível. O botão "Remover aparelhos antigos…" só fica ativo com a conta conectada e mais de um aparelho na lista; a contagem é atualizada a cada 4 s. `isaCloudClearOtherOwnDevices` não mudou.

### Correções
- **C53: crash ao abrir um canal com muitas não lidas.** O avatar com iniciais de um participante era criado sem trava, e a lista do chat o lê ao mesmo tempo na thread principal e na comparação em segundo plano. `MLChannelContact` e `MLContact` agora protegem o avatar guardado, `generateColorFromJid:` protege as cores e `MLMessage.reactions` é `atomic`. Análise em `docs/analises-crashes.md`.

### Testes
- `IsaCloudAvatarRaceTests` (Swift Testing): leitura do avatar por várias threads, com e sem troca de nick.
- `IsaCloudLogArchiveTests` (Swift Testing): redação do log longo, nomes da lista, nomes e cabeçalhos do tar, e ida e volta de um tar com arquivos vazio, de 1000 bytes e de 1025 bytes.

## 0.0.1 (build 159) — 24/12/2026

Enviado ao TestFlight às 10:17 e instalado no `.dev` do iPhone. Branch `fix/omemo-aviso-mensagem-duplicada`, mesclada direto na `isaCloud`.

### Correções
- **Identidade OMEMO refeita a cada início em instalações novas.** O modelo do banco (`Monal/sworim.sqlite`, trocado no Monal em 07/11/2026) nasce com `dbversion=7.013` e sem a linha `device_id`, que só o degrau 5.305 do Monal insere, e esse degrau não roda em banco novo. A checagem de aparelho em `DataLayerMigrations` fazia `UPDATE flags ... WHERE name='device_id'`, sem efeito sem a linha, então apagava `signalIdentity`, `signalSignedPreKey`, `signalPreKey` e `signalContactSession` a cada início do processo (app, extensão de notificação, share sheet). Correção: `DataLayer isaCloudStoreDeviceId:inDatabase:` faz `INSERT ... ON CONFLICT(name) DO UPDATE`. A comparação e o apagamento não mudaram, de propósito: quem já foi afetado passa por uma última troca de identidade e depois fica estável. A migração 15 (`+migrateISACloudDB:`) também acrescenta a flag `autodecrement~message_history` quando falta (menor `message_history_id`, ou 0), com `INSERT OR IGNORE`. Afetados: instalações novas do build 100 (09/11/2026) em diante, o primeiro com esse modelo. Bancos antigos e o `.dev` com APNS sandbox não passam por essa checagem. O build 155 gravava a identidade ao criá-la, mas o início seguinte a apagava: não resolvia a causa. Testes: `IsaCloudFreshInstallDatabaseTests` (cópia do modelo real).
- **Aviso falso "A message could not be opened on this device" nas Notas para si mesmo.** Uma mensagem OMEMO enviada do Android para a própria conta chega ao iPhone em duas cópias com o mesmo id: o carbon `sent` (decifrado e gravado) e a entrega direta. A segunda cópia não decifra de novo (libsignal, código 3, "Duplicate Message"), e desde o commit 59be2b7ad (build 142) `MLMessageProcessor` gravava a linha de aviso para qualquer falha de 1:1 com payload. Agora `isaCloudDecryptLiveMessage:withMucParticipantJid:isDuplicate:` (MLOMEMO) informa a duplicata, e `MLMessageProcessor` só ignora a cópia (com log `isaCloud: repeated copy of OMEMO message`) quando a mensagem, ou a que ela corrige (`replace@id`), já está no chat. Mensagem duplicada que não está no histórico continua gerando o aviso (perda real).
- **Migração 14 do banco isaCloud (`+migrateISACloudDB:`).** Apaga uma vez as linhas `isaCloud-undecryptable` gravadas desde o build 142 em chats com o jid da própria conta, da mesma conta (`DataLayer isaCloudRemoveFalseUndecryptableLinesInDatabase:`). Nenhuma outra conversa, mensagem ou conta é tocada.
- Testes: `IsaCloudOmemoDuplicateTests` (busca por id, limpeza por conta e chat, maiúsculas no jid).

## 0.0.1 (build 158) — 22/12/2026

Enviado ao TestFlight às 20:48 e instalado no `.dev` do iPhone. Branch `feature/icone-fediverso-menu`, mesclada direto na `isaCloud`. No Android, a mesma mudança saiu no mesmo dia na 2.21.2-111, só no canal beta.

### Melhorias
- **Ícone do fediverso no menu do avatar.** Ícone rosa (14 pt, `FediverseIcon`) logo depois do JID das contas vinculadas, como no Android (o JID longo é cortado no meio), com rótulo de acessibilidade; estado de vínculo guardado em memória por conta (`FediverseService.linkedState`), atualizado nas respostas do servidor de `fetchLink`, `finishLink` e `unlink`, sem religar por resposta antiga (epoch); `refreshLinkStates()` chamado ao aparecer o menu, só para contas sem estado conhecido.

## 0.0.1 (build 157) — 22/12/2026

Enviado ao TestFlight às 20:10 e instalado no `.dev` do iPhone. Amigos do fediverso (branch `feature/amigos-fediverso`) e C52 (branch `fix/c52-visto-por-ultimo-nil`), mescladas direto na `isaCloud`. No Android, a mesma feature saiu no mesmo dia na 2.21.2-110, só no canal beta.

### Novidades
- **Amigos do fediverso (`urn:xmpp:isacloud:fediverse:0`).** A pessoa vincula o endereço do fediverso à conta XMPP e descobre quais mútuos também estão no isaCloud. Tela em `FediverseView.swift`, aberta pelo botão de molécula em Contatos, entre o botão de círculos e o "+" (mesma ordem do Android), e pela linha "Fediverso" nas configurações da conta. A lista de quem a pessoa segue é lida direto da instância (`FediverseInstanceClient`, escopo `read:accounts`, token revogado no fim) e fica só no aparelho, fora do backup e do App Group; a comparação com o diretório do servidor é feita no aparelho, por códigos SHA-256. `FediverseService` confirma sozinho quem perguntou, ao conectar e a cada `<changed/>`, só no app principal. Não aparece em conta supervisionada nem em servidor sem a feature. `ISACLOUD_DISCO_GENERATION` 4. Contrato em `docs/contrato-fediverso.md`, plano em `docs/implementacao-fediverso-ios.md`.
- **Diagnóstico do fediverso no log longo.** Linhas `isaCloud fediverse:` com etapa, tempo, motivo da falha e, nos pedidos à instância, domínio, código HTTP e sinais de bloqueio (`FediverseInstanceClient.trace`). Como ler: `docs/contrato-fediverso.md`, "Diagnóstico nos apps".
- **Log sem dados do fediverso.** Os pedidos da feature entram no log só com o nome do elemento, inclusive no log dos bytes recebidos (`isaCloudFediverseLogText:`, `isaCloudFediverseRedactedRawText:`).

### Correções
- **Crash no topo do chat quando o "visto por último" sumia (C52).** O bloco do `TimelineView` no cabeçalho do `ChatView` relia `contact.lastInteractionTime` como `Date` não opcional; se o campo já era `nil`, o `ObservableKVOWrapper` lançava `ObservableKVOWrapperCastingError`. Agora o bloco usa a data já lida pelo cabeçalho. Relatório de um usuário no build 156 (21/12/2026, iPhone11,8, iOS 18.7.11).
- **Relatório de crash sem o log do app.** `-[MLLogFileManager newLogFileName]` guardava só o nome do arquivo para o `crash_callback`, e a cópia do rawlog falhava quando o app criava um arquivo novo depois de abrir (4 dos 11 relatórios recebidos). Agora vai o caminho completo.

### Diagnóstico
- **Linha de log `isaCloud C52: last seen of … cleared with its chat open`** (`MLContact handleLastInteractionTimeUpdate:`), também no log longo, quando o "visto por último" some com o chat do contato aberto.

## 0.0.1 (build 156) — 18/12/2026

Enviado ao TestFlight às 16:09 e instalado no `.dev` do iPhone. Correção urgente de uma regressão do build 155.

### Correções
- **Build 155 recusava toda mensagem OMEMO (regressão).** A proteção nova de `-[MLOMEMO encryptMessage:withMessage:toContact:]` contava as chaves do envelope com `[envelope find:@"header/key"]`. No envelope montado localmente, os `<key>` entram no `<header>` antes de ele entrar no `<encrypted>` e não herdam o namespace, então a busca não achava nenhum: a contagem dava zero (até para os nossos próprios devices) e toda mensagem cifrada com texto, foto ou texto, era recusada com "Enviar novamente". Visto no iPhone da Isadora às 15:58 (`refusing to send ... keys for own devices: 0`). Agora a contagem percorre `envelope.children` → `header` → `key` e lê o atributo `rid` direto. As chaves e a identidade não foram afetadas (`deviceid` 1897514526 o tempo todo). Faltou, antes do envio do 155, mandar uma mensagem cifrada num aparelho real.

## 0.0.1 (build 155) — 18/12/2026

Enviado ao TestFlight às 15:13 e instalado no `.dev` do iPhone. Correções de OMEMO (branch `fix/omemo-sem-chaves`, mesclada direto na `isaCloud`). No servidor, no mesmo dia e sem relação com o app: `mod_cloud_notify_quiet` v6 (MDS e leitura por carbon viram alerta "Leitura sincronizada", para a extensão tirar a notificação lida em outro aparelho com o app fechado).

### Correções
- **Identidade OMEMO nova a cada login completo.** `-[MLOMEMO createLocalIdentiyKeyPairIfNeeded]` cria `deviceid` e identidade novos quando `MLSignalStore` não acha a linha da conta em `signalIdentity`, mas só gravava a identidade em `saveValues:`, chamado por `generateNewKeysIfNeeded` apenas quando faltam prekeys. As prekeys ficam por conta, não por identidade: uma conta sem a linha `signalIdentity` e com prekeys suficientes nunca gravava a identidade nova e gerava outra a cada processo novo. Caso real: goticodocalypso@capivaral.cc, 12 devices OMEMO em 17/12/2026 e mais 3 em 18/12, um por login completo (`Authenticated` no Prosody). Agora a identidade e a signed prekey são gravadas (`saveValues:@[]`) no momento em que são criadas, e o log `Created new omemo identity` mostra a conta e quantas prekeys ela já tinha. O Monal upstream (`develop`, 18/12/2026) tem o mesmo código. Ainda falta descobrir como a linha `signalIdentity` sumiu: isso depende do log do aparelho afetado.
- **Mensagem OMEMO saía sem nenhuma chave.** `encryptString:toDeviceids:` pula os devices sem sessão (só pede para refazê-la). Logo depois de uma identidade nova, nenhum device tinha sessão, e a mensagem saía com o `<header>` sem `<key>`: perdida para todos, em silêncio (o Gajim registrava `no keys found` e o isaCloud, "device desconhecido"). Agora `-[MLOMEMO encryptMessage:withMessage:toContact:]` devolve `BOOL`: NO quando há texto, o destino tem devices conhecidos e nenhum deles recebeu chave. Nesse caso, `-[xmpp sendMessage:…]` não envia e marca a mensagem com erro (`OMEMO`, "Enviar novamente"); a sessão pedida durante a tentativa costuma estar pronta no reenvio. A mensagem agendada devolve o erro ao agendar. Mensagens de transporte de chave e destinos sem devices conhecidos seguem como antes.

## 0.0.1 (build 154) — 16/12/2026

Enviado ao TestFlight às 15:14 e instalado no `.dev` do iPhone. Badge do ícone pela extensão no iOS 27 e logs da lista ao abrir (branch `fix/badge-extensao-e-log-da-lista`), push filtering também no `.dev` (branch `feat/push-filtering-dev`); as duas mescladas direto na `isaCloud`.

### Melhorias
- **Push filtering também no `.dev`.** A Apple aprovou no mesmo dia o segundo pedido, para `br.com.isacloud.messenger.dev.notificationService`. A chave `com.apple.developer.usernotifications.filtering` entrou em `isaCloud/dev-entitlements/NotificationService/NotificationService.ios.entitlements`, e `+[HelperTools isaCloudHasPushFiltering]` devolve YES sempre (a checagem do sufixo `.dev` saiu). O código do aviso passivo continua atrás desse interruptor. O `.dev` passa a se comportar como a produção nas notificações.

### Correções
- **Badge do ícone não descia pela extensão no iOS 27.** `NotificationService updateUnread` postava uma notificação local só com `content.badge` (`badge_update`), e o iOS 27 recusava sempre com `UNErrorDomain Code=2002` ("No content that needs to alert"), 338 vezes em 12 h de log. Agora a extensão chama `setBadgeCount:withCompletionHandler:`, como o app já faz em `updateUnread` do `MonalAppDelegate`. Efeito: quando a mensagem era lida em outro aparelho com o app fechado, o número do ícone ficava para trás.

### Diagnóstico
- **Linha de log no início em primeiro plano:** `isaCloud list: foreground refresh, database unread=…, max history id=…` (`MonalAppDelegate applicationWillEnterForeground:`), com o contador de não lidas e o maior `message_history_id` do banco nesse momento. Serve para investigar a lista que não mostra uma mensagem 1:1 nova ao abrir o app (só aparece ao sair e abrir de novo). Usa o novo `DataLayer isaCloudMaxMessageHistoryId`.
- **Linha de log a cada recarga da lista:** `isaCloud list: refreshDisplay loaded N pinned + M unpinned, top: <jid> at <conta> unread=… last=…` (`ActiveChatsViewController refreshDisplay`). Lê só a conversa do topo (o `unreadCount` é preguiçoso e consulta o banco uma vez; a célula reaproveita o valor). Junto da linha anterior, diz se a mensagem nova já estava no banco ao abrir e se a lista a carregou.

## 0.0.1 (build 153) — 16/12/2026

Enviado ao TestFlight às 09:56 e instalado no `.dev` do iPhone. Push filtering liberado pela Apple (pedido LZ8H53L72D, de 24/10/2026). Branch `feat/push-filtering`, mesclada direto na `isaCloud`. Validado no TestFlight em 16/12/2026: a chamada com o app fechado toca pelo CallKit, e a notificação de mensagem some na hora quando ela é lida em outro aparelho.

### Melhorias
- **Entitlement `com.apple.developer.usernotifications.filtering` de volta, só na extensão de produção.** Ela volta a `Monal/NotificationService/NotificationService.ios.entitlements`, e no portal a capability "Notification (NSE) Filtering" foi ligada no App ID `br.com.isacloud.messenger.notificationService`. O App ID da extensão do `.dev` não oferece a opção, então `isaCloud/dev-entitlements/` continua sem a chave, e o app (`Monal.ios.entitlements`) também.
- **`ISACLOUD_HAS_PUSH_FILTERING` virou decisão em tempo de execução.** `+[HelperTools isaCloudHasPushFiltering]` (calculado uma vez) responde NO quando o bundle do app termina em `.dev` e YES nos outros casos. Com filtering, `isaCloudPushPlaceholderContent` devolve conteúdo vazio (o iOS não mostra nada) e as duas funções de remoção do placeholder saem sem fazer nada. O `.dev` mantém o aviso passivo. Quando o `.dev` ganhar a capability: fazer a função devolver YES e pôr a chave no entitlement do `.dev`.
- **Chamada com o app fechado:** com a entitlement, `reportNewIncomingVoIPPushPayload` deve funcionar a partir da extensão (antes falhava com `notificationserviceextension Code=2`). O aviso local do build 138 continua como reserva, só para quando o CallKit falhar.
- **Servidor sem mudança:** fpush v4 (alerta de reserva passivo em pt-BR, collapse id, push de chamada fora do limite), `mod_cloud_notify_quiet` e `mod_csi_battery_saver` seguem como estão e são compatíveis. Fica para avaliar depois se os pushes "sem importância" voltam a ser alerta.

## 0.0.1 (build 152) — 14/12/2026

Enviado ao TestFlight às 15:51 e instalado no `.dev` do iPhone. Cadastro sem convite com mais provedores (PR 124), copiar de novo o link e descrição dos convites pendentes dos círculos (PR 125), C50/C51 (PR 126) e parser XML com limite de token de 64 KiB (PR 127).

### Melhorias
- **Cadastro sem convite com mais provedores.** A tela "Criar uma nova conta" (`RegisterAccount.swift`) passa a listar voz.social.br (pré-selecionado), conversations.im, yax.im, xmpp.cc e xmpp.earth, cada um com o seu termo de uso. O suchat.org ficou de fora: o servidor não aceita cadastro pelo app (responde ao pedido de formulário só com o link do site, `jabber:x:oob`). É uma lista própria, separada de `HelperTools isaCloudServerDomains`, que continua nos links de convite e não mudou.
- **"Outro provedor" no fim da lista.** A opção de digitar o servidor, que era "Manual input" ("Entrada manual") no topo, agora é "Outro provedor" (`pt-BR`) e fica por último, com a tag `RegisterAccount.manualServerIndex` (-1). A lista de servidores nunca é indexada com essa tag: `actualServer` e `termsSiteForCurrentLanguage` tratam o caso antes.
- **Texto de ajuda do cadastro atualizado.** A chave "The selectable XMPP servers ... conversations.im, for example" saiu de `Localizable.strings`; a nova diz que os servidores da lista são públicos e que dá para escolher "Outro provedor" para digitar o servidor.
- **Círculos: copiar de novo o link de convite pendente.** Na lista "Esperando resposta" do círculo, o convite de pessoa nova ainda válido ganha o botão "Copy link" (e o item no menu de contexto), que lê o link de novo pelo comando `urn:xmpp:isacloud:circle:0#invite-link` (`xmpp.m`, `isaCloudInviteLink:ofCircle:completion:`). Só aparece quando o servidor anuncia a feature (`supportsInviteLink`) e com a mesma permissão de cancelar. Falha mostra o alerta "Could not copy the link". `ISACLOUD_DISCO_GENERATION` sobe para 2, para a sessão retomada refazer o disco#info e enxergar a feature.
- **Convite com descrição, data de criação e marca de supervisionada.** Cada `<pending>` da leitura (`urn:xmpp:isacloud:circle:0`) ganha `created` (ISO 8601, vira epoch no cache do `DataLayer`, como o `expires`), `supervised="true"` (só convite de link de conta supervisionada) e `label` (até 60 caracteres, só quando não vazio). O cache guarda os três dentro do JSON da coluna `pending` (sem migração). `IsaCloudCirclePending` ganha `created`, `supervised` e `label`. O comando `#invite` aceita o campo opcional `label` (`isaCloudInviteNewPersonToCircle:supervised:label:completion:`), e o servidor anuncia `urn:xmpp:isacloud:circle:0#invite-label` (`supportsInviteLabel`). `ISACLOUD_DISCO_GENERATION` sobe para 3. A tela de convite ganha a etapa "Descrição (opcional)" antes de criar o link, e a lista "Esperando resposta" mostra o nome do convite, o selo de conta supervisionada e "criado em".

### Correções
- **C51: segundo desligamento depois de o app já congelado (`0xdead10cc` em 14/12/2026, build 151).** Quando a task do UIKit expira, o handler dela agora encerra também os wakeups de push pendentes (cancela os timers e chama os `completionHandler` depois de suspender o logger). O timer do wakeup não faz nada se o wakeup já foi encerrado, não desliga de novo se o app já está congelado (`+[HelperTools isAppSuspended]`) e só chama o `completionHandler` se foi ele quem tirou a entrada de `_wakeupCompletions`. `prepareForFreeze:` e `+[MLSQLite isaCloudQuiesceForFreeze]` saem sem fazer nada com o app já congelado: a barreira do banco do C46 não abre conexão nem pega a trava de escrita sem task ativa.
- **C50: aviso de expiração preso no log com o disco lento (`0xdead10cc` em 14/12/2026, build 151 `.dev`).** `signalSuspension` não chama mais `[DDLog allLoggers]` (um `dispatch_sync` sem prazo na fila do DDLog): usa o `fileLogger` e o logger do log longo (`+[MLLongLog fileLogger]`).
- **C50, solução de fundo: um arquivo de log por processo, sem `flock`.** O rawlog do app continua `Monal <data>.rawlog`; as extensões gravam `Monal-<processo> <data>.rawlog` (por exemplo `Monal-NotificationService ...`), na mesma pasta `Library/logs`, com 32 MB por arquivo e 128 MB no total. Com isso `MLLogFileManager` e `MLLongLogFileManager` respondem `NO` em `shouldLockLogFile:` e o log não segura mais trava de arquivo no grupo de apps (fim da família C04/C48/C50). A tela Depuração → Logfiles lista os arquivos de todos os processos (`+[HelperTools isaCloudAllRawlogFileInfos]`). Testes em `HelperToolsTest`.
- **Conta em laço de reconexão e catch up que nunca terminava (miniatura grande em XEP-0264/XEP-0447).** O parser XML em Rust (crate rxml 0.13, `MonalXmlStreamParserWrapper`, `XmlParserBridge` em `SwiftHelpers.swift`) estava com `max_token_length = 1024`, que vale para nome de elemento, nome de atributo e **valor** de atributo. Clientes da família do Conversations (ex.: monocles) mandam miniaturas como data URI num atributo (`<thumbnail xmlns='urn:xmpp:thumbs:1' uri='data:image/png;base64,...'/>`, aqui com 1518 caracteres num resultado de MAM da sala support@conference.monocles.eu). O rxml recusava a stanza com `RestrictedXml("long name or reference")`, o app mandava stream error bad-format, reconectava, o smacks reenviava a mesma stanza e o ciclo se repetia, sem o catch up terminar. O limite passa a 65536 (64 KiB); o 8192 de buffer não mudou. O rxml pré-aloca um buffer desse tamanho por parser (64 KiB por conexão).

## 0.0.1 (build 151) — 11/12/2026

Enviado ao TestFlight às 17:51 e instalado no `.dev` do iPhone. Restrições da conta supervisionada no iOS (`docs/plano-restricoes-conta-supervisionada-ios.md`, seções 0 a 6, etapas A e B; PR 122) e exclusão da conta pela responsável (`docs/plano-excluir-conta-supervisionada.md`; PR 123). Regras e textos em `docs/guia-restricoes-conta-supervisionada-ios.md`.

### Novidades
- **Conta supervisionada: uma conta só no aparelho (restrição 1, regras A e B).** A conta supervisionada só entra em aparelho sem nenhuma conta (regra A), e um aparelho com conta supervisionada não aceita outra conta (regra B). Vale para o link de cadastro (`MonalAppDelegate.m`, antes de abrir a tela), para o `RegisterAccount` e o `OneClickRegistration` (antes de qualquer conexão), para o `WelcomeLogIn` (cadastro e login de conta nova) e para a conta nova do `XMPPEdit`. Em Configurações, "Add Account" some quando há conta supervisionada (`MLSettingsTableViewController.m`). A barreira final fica no `DataLayer addAccountWithDictionary:` (devolve `nil` com a regra), que conta as marcas na tabela dentro da transação de escrita, porque o cache dos círculos não pode ser lido ali.
- **Marcador da conta supervisionada.** Coluna nova `isacloud_supervised` na tabela `account` (migração 13 de `+migrateISACloudDB:`), gravada pelo link de cadastro com `isacloud-supervised=1`. A função `IsaCloudSupervision` (`monalxmpp`) decide "supervisionada" pelo marcador ou pelo cache dos círculos (o próprio JID com `supervised`); funciona com a conta desativada, sem objeto `xmpp`.
- **Autocorreção do marcador.** Depois de cada leitura bem-sucedida dos círculos, `xmpp.m` chama `IsaCloudSupervision syncSupervisionMarker` antes de postar `kMonalIsaCloudCirclesUpdated`: o marcador segue o cache nos dois sentidos (liga se o cache diz supervisionada, desliga se não diz, para a supervisão tirada no servidor devolver a conta ao normal, inclusive "Apagar conta no servidor"). Servidor sem a feature não mexe no marcador; no caminho de erro nada muda.
- **Excluir conta supervisionada (restrição 1, última parte).** Sem "Delete Account on Server" (o servidor recusa). "Remove Account from this Device" só aparece quando a conta não está online, para uma conta que não conecta não ficar presa; a confirmação avisa que as mensagens e as chaves da conta são apagadas. Linhas da seção de edição passam por `isaCloudEditRows`, que decide quais aparecem.
- **Lembrete "Antes de conversar" (restrição 2).** Ao abrir a lista de conversas, e de novo quando os círculos são lidos, cada conta supervisionada habilitada que ainda não viu o aviso recebe um alerta com "Entendi" (gravado em `isacloud_safety_tips_seen`, por conta). Um alerta por vez, pela fila de telas (`ActiveChatsViewController`). "Dicas de segurança" no cartão rosa do `XMPPEdit` reabre o mesmo texto, sem gravar nada.
- **Regra pura testada.** `IsaCloudSupervisionRules.refusal(accountCount:hasSupervised:newIsSupervised:)` (`IsaCloudSupervisionRules.swift`, também no alvo de testes) com `IsaCloudSupervisionTests`: vazio, conta livre, supervisionada, supervisionada desativada e conta desativada.
- **Textos.** Chaves em inglês no `NSLocalizedString`, pt-BR em `isaCloud/localization/pt-BR.lproj/Localizable.strings` (bloco "Conta supervisionada: lembrete...").
- **Conta supervisionada: menu de anexos, prévia de links, figurinhas, Configurações, popover "+", membros da sala e link de adicionar contato (restrições 3 a 6 e caso 19, etapa B).** `ChatInputBar` não oferece GIF, Localização nem "Criar conferência" quando a conta da conversa é supervisionada (`IsaCloudSupervision.isSupervised(accountID:)`, recalculado no `ChatView` a cada `kMonalIsaCloudCirclesUpdated`). Defesas: `openGifPicker` não abre o seletor (menu e sheet de figurinhas), `sendLocation` e `createConferenceFromInputBar` retornam sem fazer nada, e a tela antiga (`chatViewController.m`) não monta nem envia "Send Location". A galeria de figurinhas esconde "Com GIF" e Configurações esconde provedor e chave de GIF quando `allEnabledSupervised()`.
- **Prévia de links desligada na conta supervisionada.** `ChatView` passa `linkPreviewsEnabled(showURLPreview && !isaCloudSupervised)`, sem tocar no fork do ExyteChat. `chatViewController.m` não chama `loadPreviewWithUrlForRow:` (GET/HEAD) na conta supervisionada. O estado do `ChatView` já nasce calculado no `init`, para nenhuma prévia começar antes do `onAppear`. A lista de conversas e as notificações continuam com "🔗 A Link" (só texto, sem rede).
- **Caso 19 (contrato de círculos).** Com `allEnabledSupervised()`, o popover "+" de `ContactsView` some por inteiro (os cinco itens ficariam sem uso) e `ContactsView` recalcula no `onAppear` e no `kMonalIsaCloudCirclesUpdated`. `MemberList` não mostra "Add members to group" / "Invite participants to channel" quando a conta da sala é supervisionada. `showAddContactWithJid:preauthToken:prefillAccount:andOmemoFingerprints:` (`ActiveChatsViewController.m`) abre a conversa se o contato já está no roster; senão, não abre o cadastro quando a conta pré-escolhida é supervisionada ou, sem conta, quando todas as habilitadas são; mostra "This account is supervised and cannot do this." (chave que já existia no pt-BR).
- **Texto do convite.** `"Supervised account (under 16)"` (pt-BR "Conta supervisionada (menores de 16 anos)") substitui "for children" no `CirclesView`; a tradução antiga e o comentário que falava em "crianças" saíram. Nenhum "children"/"criança" restou em código ou tradução (só em docs e changelog).
- **Excluir a conta supervisionada pela responsável (`#delete-supervised`, contrato 13.9).** No menu do membro supervisionado, a dona do círculo vê "Excluir conta" (só com `supportsSupervision()`). A confirmação é um `.alert` com `TextField`: o botão "Excluir" só fica ativo com o nome de usuário digitado (`IsaCloudSupervisionRules.deleteConfirmationMatches`, sem diferenciar maiúsculas nem espaços nas pontas). `isaCloudCircleCommand:fields:unknownNodeText:` (em `xmpp.m`) troca o texto de erro só desta ação quando o servidor não conhece o nó (`item-not-found`/`feature-not-implemented` sem elemento do círculo). Sucesso: aviso "Conta excluída." e os círculos são lidos de novo. Teste unitário em `IsaCloudSupervisionTests`.

### Pendências desta etapa (não feitas aqui)
- Login de conta supervisionada que já existe no servidor, em aparelho com conta livre: a barreira só enxerga o marcador, e o marcador só chega depois do primeiro sync dos círculos.

## 0.0.1 (build 150) — 10/12/2026

Enviado ao TestFlight às 15:09 e instalado no `.dev` do iPhone (branches `feature/faixa-tipo-sala` e `feature/status-envio-na-lista`, mescladas direto na `isaCloud`).

### Melhorias
- **Faixa de tipo na lista de conversas e contador de não lidas à direita** (como no Android, `isaCloudMessenger/docs/decisoes-faixa-tipo-sala.md`). Cada linha ganha uma faixa de 4 pt na borda esquerda: rosa para canal, azul para grupo e sala de círculo, cinza para 1:1 e para o item de Novidades (colorsets `isaCloudStripe*`, com variante escura). A faixa é um `CALayer` no `contentView`, para não sumir quando a linha é destacada. O avatar e o pino andam 4 pt para a direita. O contador sai do canto do avatar e vai para a direita da linha da prévia, com o "@" e o sininho à esquerda dele (`UIStackView` montada em `awakeFromNib`, sem mexer no `.xib`). O contador que notifica passa de vermelho para rosa (`isaCloudBadgeNotify`, `#FF006F` / `#FF4D93` no escuro); o cinza não mudou. A largura do contador vem do número (círculo de 22 pt para um dígito, pílula com 6 pt de cada lado para mais), com a imagem do balão em `resizableImageWithCapInsets:`.
- **Badge de tipo só na sala de círculo.** O `#` de canal e o ícone de pessoas de grupo privado saíram de cima do avatar com foto própria (`loadIconForContact:cacheKey:`, `MLImageManager.m`); a sala de um círculo mantém o avatar do círculo como badge. Como a imagem do avatar é a mesma em todas as telas, o badge sai também do cabeçalho da conversa e da lista de contatos.
- **Sininhos da lista em cinza.** O de silenciado e o de só menções herdavam o rosa da cor de destaque; agora usam `systemGrayColor`, o cinza do contador que não notifica. O "@" de menção continua rosa.
- **Status de envio na prévia da lista** (como no Android). Quando a última mensagem é minha, a prévia mostra à direita os ícones do chat: reloginho cinza (enviando; o chat mostra spinner), check cinza no círculo vazado (chegou ao servidor, `IsaCloudStatusIcons.sentToServer`), `checkmark.circle` na cor do balão (entregue), `checkmark.circle.fill` na cor do balão (lida) e exclamação vermelha (erro), na mesma ordem de regras do `ChatView`. Helper `IsaCloudListStatusIcons` (`@objc`, em `GifPickerView.swift`). A lista passa a observar `kMonalSentMessageNotice`, `kMonalMessageReceivedNotice`, `kMonalMessageDisplayedNotice` e `kMonalMessageErrorNotice` e reconfigura as linhas visíveis (debounce de 0,3 s). Mensagem enviada de outro aparelho (cópia) fica no check cinza, porque as confirmações não chegam a este; anexo em upload mostra o reloginho.

## 0.0.1 (build 149) — 09/12/2026

Enviado ao TestFlight às 15:45 e instalado no `.dev` do iPhone (PR 28 do fork, `a14ca1b`).

### Corrigido
- **Crash ao abrir um canal com muitas mensagens não lidas de vários dias (C49, relatório de 09/12 no build 148).** A lista de mensagens do ExyteChat (`SplitInfo.operationsSplit`, `UIList+OperationsSplit.swift`) mandava inserir linhas na seção de dia errada quando surgia um dia novo acima de outro que também ganhava linhas (`NSInternalInconsistencyException`: "attempt to insert row 50 into section 0, but there are only 3 rows in section 0 after the update"). As inserções de linha agora usam a posição do dia na lista final, e as remoções, a posição na lista inicial, como o `performBatchUpdates` espera; trocas e edições não mudaram. Testes em `Tests/ExyteChatTests/OperationsSplitTests.swift` do fork. Mudança nº 29 do fork (PR 28).

## 0.0.1 (build 148) — 08/12/2026

Enviado ao TestFlight às 16:35 e instalado no `.dev` do iPhone (PR 121).

### Corrigido
- **`0xdead10cc` com o logger gravando no `.rawlog` depois de encerrar as tasks (C48).** O `DDFileLogger` trava o arquivo de log (`flock`) no grupo de apps a cada gravação, e o app encerrava a última task (UIKit, BGTask ou o wakeup do push) antes de suspender a fila do logger, então o iOS podia suspender o app no meio de uma gravação. Agora `signalSuspension` vem antes em `checkIfBackgroundTaskIsStillNeeded`, nas expirações (UIKit, processing e refreshing) e no fim do wakeup do push, e espera as filas dos loggers terminarem a gravação em andamento (até 0,3 s). `flushLogsWithTimeout:` também não espera mais a fila do DDLog com o logger suspenso.
- **`0xdead10cc` no push silencioso sem tempo do iOS (C47).** Em 08/12 o `dasd` encerrou a atividade do push na hora e o iOS suspendeu o app 0,35 s depois, com o `MainApp` preso (log do sistema: "Found locked file lock: .../locks/MainApp"). `incomingWakeupWithCompletionHandler:` agora abre a background task do UIKit (`addBackgroundTask`) antes do `MLProcessLock`, como o C45 nos BGTasks; o aviso de expiração dela congela as contas e solta a trava.
- **`0xdead10cc` com o checkpoint do WAL ou uma gravação adiada em andamento no congelamento (C46 e C41).** O checkpoint automático do WAL não é mais enfileirado nem roda com o app congelando, e o congelamento cancela o que estiver na fila e espera o checkpoint em andamento (até 1 s). Antes de soltar as tasks, o congelamento também espera por até 1 s cada gravação em andamento no banco, para o iOS não suspender o app no meio de uma escrita.

## 0.0.1 (build 147) — 08/12/2026

Enviado ao TestFlight às 15:15 e instalado no `.dev` do iPhone (PR 120).

### Corrigido
- **Aparelho OMEMO próprio que se publica de novo não é mais removido em laço.** A limpeza de aparelhos antigos da própria conta (`cleanupOwnOldDevices`, `MLOMEMO.m`) tira o aparelho marcado como não visto há mais de 90 dias, e o `lastReceivedMsg` (`MLSignalStore.m`) só é atualizado ao decifrar uma mensagem. Um aparelho que fica meses sem mandar mensagem cifrada que decifremos (caso relatado por um usuário do Monal com o Dino, que republica a lista e volta a ser removido) era removido de novo a cada ciclo. Agora, em `processOMEMODevices:from:`, quando um aparelho da própria conta marcado como removido da lista volta a ser publicado, o `lastReceivedMsg` é renovado por `isaCloudMarkDeviceSeenInDevicelist:` e o log registra a volta. O método não mexe em `brokenSession`, porque `updateLastSuccessfulDecryptTime:` zera essa flag e não deve ser reaproveitado aqui. Vale também como correção para o Monal. Testado no `.dev` em 08/12/2026 com "Limpar outros aparelhos OMEMO…" em poli e poli2: os aparelhos em uso voltaram em segundos, cada um com a linha do log, e nenhum foi removido de novo. As repetições da linha nos primeiros 2 s eram os outros clientes publicando a lista ao mesmo tempo, não o isaCloud.

## 0.0.1 (build 146) — 07/12/2026

Enviado ao TestFlight às 14:09 e instalado no `.dev` do iPhone (PR 119).

### Melhorias
- **Banner de conta supervisionada nos detalhes da conta** (PR 119). Quando a própria conta é supervisionada, o `XMPPEdit` mostra abaixo do avatar um card com cadeado branco num círculo `isaCloudPink`, "Conta supervisionada" e "Responsável: …" (só o título quando o responsável não está no cache dos círculos). Ponte `IsaCloudSupervisionInfo` (Swift, `@objc`) em `CirclesView.swift`; tradução nova "Responsible: %@". Altura do card fixa (54 pt): letras muito grandes podem cortar a segunda linha.

## 0.0.1 (build 145) — 07/12/2026

Enviado ao TestFlight às 13:47 e instalado no `.dev` do iPhone (PRs 115, 116, 117 e 118).

### Melhorias
- **Conta supervisionada (para crianças) nos círculos** (`docs/analise-menores-circulos.md`; contrato, seção 13; servidor `mod_isacloud_supervision`, em produção desde 04/12/2026; PRs 115 e 118). A conta só conversa com as pessoas e as salas dos seus círculos; a trava é do servidor.
  - Convite por link do círculo: opção "Conta supervisionada (para crianças)", só para a dona, escolhida antes de criar o convite (`isaCloudInviteNewPersonToCircle:supervised:`).
  - Lista de membros: selo "Supervisionada"; sem "Tornar admin", "Remover admin" e "Passar o círculo" para supervisionada; para a dona, "Tirar supervisão", "Passar supervisão" e "Gerar link para trocar a senha" (`#unsupervise`, `#transfer-supervision`, `#reset-password`; a folha do link tem QR, compartilhar, copiar e a validade com hora).
  - A própria conta supervisionada vê "Conta supervisionada, responsável: …" no topo dos círculos e não cria círculo nem convida.
  - Cadastro pelo link supervisionado (`;isacloud-supervised=1`, lido no `MonalAppDelegate`): a `RegisterAccount` gera uma senha de 24 caracteres e não mostra campo de senha (só "Senha: ••••••••••"), para o iOS não oferecer salvá-la; sorteia de novo se a senha contiver o nome de usuário.
  - Erros de supervisão mostram o `<text>` do servidor (`isaCloudCircleErrorText:`).
  - Retomada de sessão: `ISACLOUD_DISCO_GENERATION` (em `xmpp.h`); um estado salvo com geração menor abre sessão nova uma vez, para o disco#info trazer a feature nova (o `.dev` não mostrava a opção do convite). Subir o número sempre que o app passar a ler algo novo do disco#info.
- **Modal de reações no formato do WhatsApp** (`docs/analise-folha-de-reacoes-whatsapp.md`; PR 27 do fork, `3102009`). No topo, um "+" num círculo rosa (`reactionAddButtonBG: Color("isaCloudPink")` no tema) abre o teclado de emojis, e um chip por emoji com a contagem reage com ele; tocar num chip que já é meu tira a minha reação (XEP-0444: um emoji por pessoa). Chips em ordem de contagem, depois o mais recente. A linha "Você" só aparece depois que eu reajo, sempre primeiro, e os emojis dela são só exibição; as demais pessoas em ordem alfabética. O filtro por emoji e o chip "Todas" saíram. Tradução nova: "Add reaction" (rótulo de acessibilidade do "+").

### Corrigido
- **C45: `0xdead10cc` num BGAppRefresh cancelado pelo iOS antes de o app rodar** (`docs/analises-crashes.md`; comparação de caminhos em `docs/analise-caminhos-0xdead10cc.md`). Na troca do Wi-Fi para o celular, o `dasd` cancelou o refresh 0,6 s depois de começar, antes do launch handler; o aviso de expiração se perdeu (ainda não havia `expirationHandler`), o app pegou o `locks/MainApp`, reconectou e foi suspenso menos de 1 s depois.
  - `handleBackgroundRefreshingTask:` e `handleBackgroundProcessingTask:` abrem também a background task do UIKit (`addBackgroundTask`) antes do `MLProcessLock`. O aviso de expiração dela só chega quando nada mais segura o app, então serve de último aviso antes da suspensão.
  - Na expiração da task do UIKit, um BGTask ainda registrado é tratado como morto: o app o completa (`setTaskCompletedWithSuccess:NO`) e desliga as contas, em vez de esperar um aviso que não vai chegar ("isaCloud C45: UIKit task expiring with a bg ... task still registered").
  - Os `expirationHandler` dos BGTasks ignoram a expiração de uma tarefa que já foi completada por esse caminho.
  - Fora do alcance: a thread principal presa no `unfreeze` dentro do launch handler (05/12 18:25) continua podendo atrasar o desligamento.

## 0.0.1 (build 144) — 04/12/2026

Enviado ao TestFlight às 14:48 e instalado no `.dev` do iPhone (PRs 112, 113 e 114).

### Melhorias
- **Anexo aparece na conversa antes do upload** (`docs/analise-anexo-antes-do-upload.md`, caminho A). Foto, GIF, figurinha, vídeo, áudio gravado e documento ganham o balão na hora, com o arquivo local e o spinner de envio; a compressão e o upload seguem em segundo plano.
  - Nova classe `PendingUpload` (cópia do arquivo numa pasta própria em `temporaryDirectory/isaCloud-pending-uploads`, miniatura e duração do vídeo e do áudio) e `PendingUploadQueue` (uma fila por conversa, em ordem, dentro de uma tarefa de fundo do UIKit). O balão é `ChatViewMessage.pendingUpload(_:to:ownJid:)`, com id `pending|<uuid>` até ser salvo.
  - Falha de conexão (rede, conta reconectando, timeout, slot sem resposta, servidor ocupado) é tentada de novo sozinha, com espera de 2, 5, 10, 20 e depois 30 s, por até 30 minutos a partir da primeira tentativa. Recusa do servidor (arquivo grande demais, 403, 404 etc.) não é tentada de novo.
  - Esgotado o prazo, ou em recusa, o balão fica com "!" e o toque longo mostra "Ver erro", "Enviar novamente" (não aparece para arquivo grande demais) e "Excluir". Depois do envio, o balão recebe a mensagem salva com o mesmo lugar na lista.
  - `xmpp.m` (`requestHTTPSlotWithParams:`): o erro de código 0 leva `isaCloudTransient = YES` quando é desconexão (`error == nil`), `<error type="wait">` ou uma condição `service-unavailable`, `remote-server-timeout`, `remote-server-not-found`, `internal-server-error`, `resource-constraint` ou `recipient-unavailable`. Texto e código do erro não mudaram.
  - `handleGlobalRefresh` (`MLMessage.m`) e `optionalMessageDataForHistoryID:` (`DataLayer.m`) ignoram mensagem sem `messageDBId` (anexo ainda não salvo), para o refresh do segundo plano não fechar o app (C44).
  - Limites: a fila vive na memória. Fechar o app perde os anexos ainda não enviados (sair da conversa e voltar, não). O envio em segundo plano com o app fechado segue fora do alcance (exigiria `URLSession` em segundo plano).
  - `sendForwardedFile` (encaminhar) e a outbox do compartilhamento não mudaram.

### Corrigido
- **C43: `0xdead10cc` no push de fundo durante a atualização de apps do iOS** (`docs/analises-crashes.md`). Com o app estrangulado pelo iOS, o `didReceiveRemoteNotification` chegou 30 s depois do push e a gravação da IPC levou 22 s; o timer do `WAKEUP_TIMEOUT` só era armado depois disso e o iOS suspendeu o app reconectando, com o `locks/MainApp` travado.
  - `incomingWakeupWithCompletionHandler:` arma o timer logo no começo, antes do `MLProcessLock`, da IPC e da espera da extensão; o prazo é lido uma vez (`isaCloudWakeupTimeout`).
  - Antes do `connectIfNecessary`, o app não conecta se o timer já encerrou o acorde ou se passou do limite (`timeout - MIN(5 s, timeout/2)`, `ISACLOUD_WAKEUP_MIN_CONNECT_TIME`); o log diz quanto tempo levou ("isaCloud C43: wakeup ... connecting after Ns").
  - A espera pela extensão não grava mais `Monal.disconnectAll` na IPC depois de o timer congelar o app.
  - `backgroundTimeRemaining` não serve para isso: nos acordes de fundo ele vale `DBL_MAX` (log de 04/12).
- **C28: `0xdead10cc` com a thread principal presa em `disconnectAll` quando uma tarefa de fundo expira** (`docs/analises-crashes.md`, 6 relatórios de 17/11 a 04/12, builds 113 a 143).
  - `disconnectWithStreamError:` não salva mais o estado na thread de quem chamou (desde o build 109): com um acúmulo de stanzas, a `receiveQueue` abria uma transação por stanza sem parar e essa gravação nunca pegava a trava. O caminho conectado salva dentro da `receiveQueue` (`closeSocket`); o atalho de conta desconectada salva se a conta não estiver congelada.
  - `closeSocket` salva o estado dentro da `receiveQueue`, não antes de despachar para ela.
  - `-[MLSQLite idWriteTransaction:]`: o aviso de transação acima de 2 s formata a pilha (símbolos resolvidos) na fila `im.isacloud.sqlite.lockstats`, não com a trava de escrita presa (mesma técnica do C41).
  - Fora do alcance: uma única transação lenta ou presa na rede quando a tarefa expira (24/11 e 29/11) continua possível.
- **Galeria sem rede não falhava mais em silêncio.** Escolher um vídeo que está só no iCloud sem conexão fazia o item sumir sem aviso (`loadFileRepresentation` falhava, `PHPhotosErrorDomain` 3164 ou `NSURLErrorDomain`). Agora o `SystemMediaPicker` conta as falhas (`PickerLoadFailures`) e o `ChatView` mostra o aviso ("precisa de conexão para ser baixado" ou "Não deu para carregar o item"); durante o carregamento a caixa mostra "Preparando" e ele termina em qualquer resultado. Os itens que carregaram seguem como antes.

## 0.0.1 (build 143) — 02/12/2026

Enviado ao TestFlight às 16:27 e instalado no `.dev` do iPhone (PRs 108, 109, 110 e 111).

### Mudado
- **Editor de figurinhas, como no Android** (`docs/analise-figurinha-pinca-texto.md`, `Stickers.swift`). A foto começa inteira em 1x (contain), pode ficar menor que a moldura e a pinça amplia ou reduz no ponto entre os dedos; toque duplo na foto volta a 1x e ao centro; a foto vai até 2048 px. Uma pinça só, na prévia: com texto selecionado muda o texto, sem seleção muda a foto; toque fora dos textos desmarca. Campo de texto multilinha (até 4 linhas, Enter quebra linha), limite de 60 caracteres contados por grafema (emoji conta 1), botão ✓ "Concluir" ao lado da lixeira, e a fonte encolhe para caber em 90% do quadrado.
  - **Pinça em UIKit:** o `MagnifyGesture` do SwiftUI disputava os toques com o `ScrollView` e os gestos dos textos e quase não pegava; agora um `UIPinchGestureRecognizer` (`StickerPinchRecognizer`) fica na window, filtrado ao quadrado pelo delegate, simultâneo com os outros gestos. A camada (`PinchCatcher`) tem `allowsHitTesting(false)`, para o toque e o arrasto dos textos chegarem. Dois dedos andando juntos também arrastam a foto.
  - **Folha parada:** quando o segundo dedo encosta no quadrado, os `UIPanGestureRecognizer` dos ancestrais (arrastar para fechar a folha e rolagem) são desligados até o fim da pinça (`reset()`), e o `ScrollView` fica com `scrollDisabled` durante a pinça.
  - **Texto:** seleção mais visível (contorno de 2 pt e fundo leve); pinça sobre um texto não selecionado o seleciona (retângulo medido com folga de 16 pt). A largura de quebra acompanha o tamanho da fonte (`wrapWidth`), então a pinça só muda o tamanho e mantém as linhas (Enter e quebras automáticas); uma palavra mais larga que a quebra faz a fonte encolher em vez de partir a palavra.
  - **Moldura da prévia:** tracejado preto como no Android (1,5 pt, 6/6) sobre uma linha branca fina, visível no quadriculado, em fotos claras e escuras e no modo escuro.
  - Testado no `.dev` do iPhone em 02/12/2026.
- **Chip de resposta na caixa de texto, como no Android.** Responder (menu ou deslizar) não escreve mais `> texto` na caixa: um chip dentro da caixa mostra a seta rosa, o autor em negrito e até 2 linhas do original, com X para cancelar (`ChatInputQuote`, `ChatInputModel.quote`, `ChatInputBar.quoteChip`), e o teclado abre (`ChatTextInput.focusToken`). O corpo enviado não muda: citação + resposta (`composedText`), com `<reply>` e o fallback XEP-0428 de antes.
  - **Rascunho:** o banco guarda o corpo inteiro; o chip fica em `UserDefaults` (`ChatInputQuoteStore`, por conta e conversa) e volta ao reabrir. O chip fixo da edição não é guardado.
  - **Edição de uma resposta:** a citação vira chip fixo, sem X; ao salvar, o bloco original volta intacto na frente.
  - **Agendar com chip:** permitido, com a citação no texto (sem `<reply>`). Agendamento cancelado e mensagem que não gravou voltam com o chip.
  - **Sem mídia na resposta:** com o chip, somem o clipe, o microfone e o atalho de figurinhas; o enviar fica apagado até haver resposta; responder durante uma gravação é ignorado.
- **Microfone ou enviar, como no Android:** o microfone só aparece com a caixa vazia; ao digitar ou anexar, o enviar toma o lugar dele (texto e áudio não saem mais juntos). O toque longo no enviar (agendar) segue igual.
- Testes de `ChatInputModelTests` e `QuoteFormattingTests` atualizados (plano em `docs/plano-chip-de-resposta-ios.md`); passam desde a correção do alvo de testes (abaixo).

### Corrigido
- **Alvo de testes compilando de novo.** Desde 24/11 o `MonalXMPPUnitTests` não compilava: `IsaCloudConference.swift` entra também no alvo de testes, e o `openNotesToSelf(account:)` usava `MonalAppDelegate`, que só existe no app. A função foi para uma extensão de `IsaCloudConferenceNote` no `ChatView.swift` (só do app). Rodada de 02/12/2026 (`-only-testing:MonalXMPPUnitTests`): 286 testes passam, entre eles `ChatInputModelTests` e `QuoteFormattingTests`; falhavam 2 de `HelperToolsTest` e 1 de `GiphySearchTests`, quebrados sem aviso enquanto o alvo não compilava, todos por erro do teste (o app estava certo):
  - **Redução de foto:** os dois testes supunham o padrão "Apenas grandes", que virou "Sempre" em 09/11 (`ee258af75`); agora ligam o modo "large" por um instante (`withCompressionMode`, suíte serializada).
  - **Figurinha do Giphy:** o resultado `b2` do teste não tinha miniatura e o parser o descarta (regra de 04/11), então o `gifs[2]` derrubava o processo com "Index out of range"; o `b2` ganhou só a miniatura parada (o caso que o teste quer provar) e a contagem virou `#require`.
  - Rodada com `-only-testing:MonalXMPPUnitTests` depois das correções: todos passam.

## 0.0.1 (build 142) — 02/12/2026

Enviado ao TestFlight às 12:27 e instalado no `.dev` do iPhone (PRs 105, 106 e 107; PR 26 do fork do ExyteChat, `6f1f8d1`).

### Adicionado
- **"Ver erro" no menu da mensagem que não foi enviada.** Até aqui o balão mostrava só o "!" e o motivo ficava no log (30/11/2026, testando os círculos, uma mensagem para uma sala voltou com `not-acceptable` "You are not currently connected to this chat"). O toque longo agora oferece "Ver erro", "Enviar novamente" e "Excluir localmente". O alerta "Mensagem não enviada" usa o novo `MessageSendError` (`ChatView.swift`): lê a condição do `errorType` gravado por `MLMessageProcessor` ("tipo - condição") e troca as mais comuns por frases em pt-BR (`not-acceptable` em sala, `forbidden`, `not-authorized`, `registration-required`, `service-unavailable`/`recipient-unavailable`, `item-not-found`, `jid-malformed`, `remote-server-not-found`, `remote-server-timeout`, `resource-constraint`); as demais mostram o `<text>` do servidor, como o isaCloud Android, ou "O servidor recusou a mensagem (condição)" sem texto. Erros de download do `MLFiletransfer` mostram o texto já gravado.
- **Card de resposta (iOS, PR 106; PR do fork `isaitgirl/ExyteChat#26`, `6f1f8d1`).** Plano em `docs/plano-card-de-resposta-ios.md`, decisão em `docs/decisoes.md`.
  - **Resposta vinculada (XEP-0461):** a primeira citação vira um card dentro do balão (`ReplyCardView`, no fork): barra, autor em negrito, até 3 linhas do texto citado, miniatura de 42 pt quando a foto já está no aparelho, largura de 200 a 280 pt. Toque no card salta para a original e a faz brilhar.
  - **Cores:** no meu balão, fundo preto a 18%; nos balões dos outros, fundo da cor do texto a 8% e barra e autor na cor do meu balão (`messageMyBG`).
  - **Mera citação** (sem id, mensagem de antes do build 128, citação digitada à mão, ou sem vínculo): continua como antes, em linha, com a barra, o ⓘ e o balãozinho.
  - **Prévias de link:** só as URLs da resposta; um link dentro da citação não gera prévia.
  - **Acessibilidade:** o card é um elemento só, com rótulo "Resposta a %@: %@" (`replyCardLabelFormat`, `isaCloud/localization/pt-BR.lproj/Localizable.strings`).
  - **Autor da citação sempre presente:** `QuoteAuthor.name(for:)` (`ChatView.swift`) usado no menu "Responder" e no deslizar. Em conversa individual, mensagem recebida leva o nome do contato e mensagem minha leva o meu nome (antes só havia `Nome:` em grupo e canal). Em grupo e canal, nada muda.
  - **Autor de quem não mandou `Nome:`:** `QuotedOriginal.message(for:)` acha a original uma vez só (salto, miniatura e autor); `ChatViewMessage` guarda `quoteAuthor` pelo `loadQuoteOriginal(of:)`, em `init` e `adopt`. Original apagada ou fora do banco: sem autor.
  - **Testes:** `Tests/ExyteChatTests/ReplyCardTests.swift` (fork). Os casos da tabela do plano seguem para o `.dev` e o iPhone.
- **Círculos de contatos (iOS, etapas 1 a 5b; 01/12/2026).** Contrato em `docs/contrato-circulos.md`, implementação em `docs/implementacao-circulos-ios.md`.
  - **Descoberta:** `max-pending-invites`, `max-owned`, `max-members` e `rooms-host` vêm do `disco#info` com `urn:xmpp:isacloud:circle:0` (`MLIQProcessor.m`), guardados no estado da sessão. Sessão retomada sem essa informação abre sessão nova uma vez (`isaCloudDropResumeIfDiscoIncomplete`, `xmpp.m`).
  - **Leitura e cache:** `<circles/>` lido depois do catchup e no aviso `<circles-changed>` (headline sem corpo, não gera push; `MLMessageProcessor.m`). Cache na tabela `isacloud_circles` e `isacloud_circles_meta` (migração 12), gravado por `isaCloudReplaceCircles` (`DataLayer.m`).
  - **Convite de círculo nas pendentes:** `<circle-invite>` só vale com a sala no `rooms-host`; passa pelo filtro de desconhecidos, vence no `expires` e ganha card próprio com seção "Convites de círculo" (`MLMucProcessor.m`, `ContactsView.swift`). Convite falso de outra sala cai como convite de grupo comum.
  - **Etiquetas e filtro:** etiqueta de cada círculo na lista de contatos e filtro por `id` do círculo (dois círculos com o mesmo nome são duas etiquetas), em `ContactEntry.swift` e `ContactsView.swift`.
  - **Comandos:** os comandos do círculo em `urn:xmpp:isacloud:circle:0` (`xmpp.m`), com os erros traduzidos para a pessoa.
  - **Telas:** `CirclesView.swift` (lista, criar e renomear, detalhe, convite por link ou conta existente, adicionar contato, cancelar convite, papéis, passar, remover, sair e apagar com escopo "Só do círculo" ou "Também dos contatos de todos do círculo"), "Grupo do círculo" nos detalhes da sala (`ContactDetails.swift`), e avisos ao sair da sala e ao apagar um contato de círculo.
  - **Avatar do círculo:** `MLImageManager.m`, com o ícone escolhido e o degradê próprio.

### Mudado
- **"Reenviar" passa a se chamar "Enviar novamente"**, como no Android (só a tradução pt-BR mudou; a ação é a mesma, que já respeitava o OMEMO e o tipo de conversa).
- **Mensagem de sala recusada com `not-acceptable` faz o app reentrar na sala.** Como o Android (`pingAndRejoin`), `MLMessageProcessor` chama `-[MLMucProcessor ping:]` na sala, e a resposta `not-acceptable` do ping já dispara o reingresso; assim "Enviar novamente" funciona alguns segundos depois. Log: "bounced with not-acceptable, pinging room".
- **Citação com autor (iOS):** toda citação enviada leva o nome de quem escreveu, também em conversa individual (`> Nome: texto`, o mesmo formato do Android). O fallback XEP-0428 continua cobrindo a linha inteira (`ChatInputModel.quote`, `QuoteFormatting.quoteLine`).
- **Detalhes do grupo e do canal:** sem "Nome do grupo:" e "Assunto do grupo:" (renomear pelo lápis no título, só dona e admin); o assunto aparece sem rótulo, com o lápis no fim ou "Sem assunto" (`ContactDetails.swift`).
- **Lista de membros:** a própria conta primeiro, com o selo "Você"; depois por papel (dono, admin, moderador, membro, visitante) e por nome sem acento e sem caixa (`MemberList.swift`, `ChannelMemberList.swift`).
- **Seletor de contatos (`ContactPicker.swift`):** busca no topo; cartão "Adicionar pelo endereço" em grupos privados e canais, fora de salas de círculo; o botão de confirmar na barra mostra o contador; voltar cancela.
- **Adicionar ao círculo:** busca no topo e alerta com o endereço da conta.
- **Etiquetas dos círculos:** também na linha "Notas para si mesmo" de cada conta e nos detalhes do contato, abaixo de "Visto por último". O toque abre a tela do círculo (um botão por etiqueta com `navigationDestination(item:)`, sem `NavigationLink` na linha do Form, que disparava todos). Todas as etiquetas quebram linha (`IsaCloudFlowLayout`), sem o "+N" (`ContactsView.swift`, `ContactDetails.swift`).
- **Botão Círculos:** ícone das bolinhas na barra da lista de contatos, à esquerda do +; saiu do menu do + (`ContactsView.swift`).
- **OMEMO sem avisos para a pessoa (commit `59be2b7ad`).** Lema da dona do produto: não tem que exibir mensagem de OMEMO para o usuário praticamente nunca.
  - **Histórico (MAM) que não decifra:** não vira "mensagem que não pôde ser decifrada". No grupo, a primeira vira a linha "Seu histórico do grupo começa a partir de agora" (`kIsaCloudHistoryStartMessageId`, `isaCloudHistoryStartLineForChat:` em `MLMessageProcessor.m`, `HistoryStartLine` em `ChatView.swift`), uma por conversa. Decifragem silenciosa do histórico: `isaCloudDecryptHistoryMessage:` e `decryptOmemoEnvelope:…isaCloudHistory:` (`MLOMEMO.m`), sem repetir sessão, sem chave de transporte e sem texto de erro.
  - **MUC sem mensagem local:** pede `<before/>` vazio em vez do último stanza id (`xmpp.m`, `handleMamResponseWithLatestId`), para não deixar de fora a mensagem mais nova do arquivo.
  - **Ao vivo, 1:1:** mensagem que não decifra vira uma linha discreta, uma por sequência (`kIsaCloudUndecryptableMessageId`, `isaCloudUndecryptableLineForChat:`, `isaCloudLastMessageInChat:` em `DataLayer.m`); o reparo da sessão continua (`isaCloudDecryptLiveMessage:`).
  - **Ao vivo, grupo:** mensagem que não decifra fica só no log.
  - **Eco do próprio aparelho:** segue sem corpo (preserva o `stanzaid` e as mensagens agendadas), em `MLMessageProcessor.m` (`isaCloudFromThisDevice`).
  - **Avisos de OMEMO só no log:** `postOMEMOMessageForUser:` (aparelho novo, aparelho inativo, chave trocada) e a notificação "New omemo device" (`MLOMEMO.m`).
  - **Sem alerta nem tela de espera:** "No OMEMO keys found" e "Loading OMEMO keys" saem de `ChatView.swift` (`checkOmemoSupport`); envio para contato sem chaves pergunta com "Encryption not available yet" (`needsPlainSendPrompt`, `askToSendWithoutEncryption:…destinationPending:`).
  - **Traduções:** pt-BR em `isaCloud/localization/pt-BR.lproj/Localizable.strings` ("Seu histórico do grupo começa a partir de agora", "Uma mensagem não pôde ser aberta neste aparelho", "Criptografia ainda indisponível" e o texto do alerta).

### Corrigido
- **Campo de digitação do chat pulava em mensagens com vários parágrafos (`ChatTextInput.swift`):** o `ChatPlaceholderTextView` agora usa TextKit 1 (o TextKit 2 estimava a altura dos parágrafos fora da tela e a rolagem saltava); a altura é medida numa cópia do texto, fora da view viva; e o cursor é levado à vista no `layoutSubviews`, sem o `DispatchQueue.main.async` antigo.
- **Crash ao ingressar por linha de histórico sem `participantJid` (`MLMessage.m`, `contact`):** a linha "Seu histórico do grupo começa a partir de agora" pertence ao grupo e não tem participante; `createContactFromJid:` recebia nil e abortava. Agora usa o JID do grupo.
- **Entrar na sala do círculo:** na tela do círculo, com a sala fora da lista, o botão vira "Ingressar no grupo" e entra como sala (`joinMuc` e espera da sala no banco, `isaCloudWaitForMucJoin`, compartilhada com o Ingressar dos convites). Antes, `addToRoster` de um contato sem `isMuc` mandava pedido de contato ao JID da sala (`CirclesView.swift`, `ContactsView.swift`).
- **Remoção de sala (status 301/307/321, `MLMucProcessor.m`):** sala de círculo some da lista sem aviso (`keepBuddylistEntry:NO`, histórico local apagado, como em "Remover da lista"). Grupo ou canal comum deixa de mostrar o banner vermelho com o JID e passa a mostrar um aviso neutro com o nome da sala (`BannerStyleInfo`, 6 s), via `+[HelperTools isaCloudPostNotice:forAccount:]` e o ramo `isaCloudNotice` em `-[MonalAppDelegate showConnectionStatus:]`.
- **Traduções:** "Join Group", "Join Channel" e "Join group" (Ingressar no grupo e no canal) e os textos de remoção de grupo e canal (`isaCloud/localization/pt-BR.lproj/Localizable.strings`).

## 0.0.1 (build 141) — 30/11/2026

Enviado ao TestFlight às 13:16 e instalado no `.dev` do iPhone (PR 104).

### Corrigido
- **C40: SIGABRT no download de um arquivo cuja mensagem o canal leve moveu.** O preenchimento de lacuna (`isaCloudMoveLiveMessagesAfterGapFillInChat`) grava a mensagem com outro `message_history_id`, e os retornos do `NSURLSession` ainda usavam o id antigo: `createMessageFromHistoryID:` disparava o `MLAssert` de `messageDataForHistoryID:`. Novo `+[MLMessage isaCloudOptionalMessageFromHistoryID:]` (confere a linha no banco antes, devolve nil se ela sumiu), usado nos 6 retornos de `MLFiletransfer.m` (HEAD, início e fim do download, progresso de download e de envio). O progresso sem mensagem é ignorado e o fim do download descarta o arquivo, como já fazia para mensagem apagada. Log: "isaCloud C40: message N is gone".
- **C41: `0xdead10cc` com a medição de espera do banco.** `recordLockWaitCount:` simbolizava pilhas (`dladdr`) logo depois do `BEGIN IMMEDIATE`/`BEGIN DEFERRED`, com a trava do SQLite na mão; agora a simbolização roda na fila serial `im.isacloud.sqlite.lockstats`, fora da transação (`MLSQLite.m`).

## 0.0.1 (build 140) — 28/11/2026

Enviado ao TestFlight às 16:03 e instalado no `.dev` do iPhone (PR 103).

### Mudado
- **"Mostrar convites de desconhecidos" ligada por padrão.**
  - **Antes:** convite de grupo ou canal de quem não é contato era descartado em silêncio (`-[MLMucProcessor isaCloudHandleInviteToRoom:...]`, regra 5). Em 28/11/2026 a Isadora convidou a Manu para um grupo pela conta `xmpp.social.br`, que não está nos contatos dela (só a conta `im.isacloud.cc` está): o convite chegou duas vezes (Gajim e isaCloud) e o log mostrou "the inviter is not a contact and invites from strangers are off"; não apareceu pendência nem a sala.
  - **Agora:** `isacloudShowInvitesFromStrangers` passa a ser YES por padrão (`MLXMPPManager.m`). Como até o build 139 o padrão era NO gravado, uma migração única liga a opção em quem já tem o app e grava o marcador `isacloudInvitesFromStrangersDefaultOnMigrated`; depois disso, a escolha do usuário vale.
  - Motivo: todo convite já espera aprovação manual (Ingressar, Recusar, Recusar e Bloquear), então mostrar o de desconhecidos não faz o app entrar em sala nenhuma sozinho. Bloqueados, convites com mais de 30 dias e o limite de 50 pendências continuam valendo.

## 0.0.1 (build 139) — 28/11/2026

Enviado ao TestFlight às 11:50 e instalado no `.dev` do iPhone (PR 102; testado no `.dev` em 28/11: padrão desligado, aviso respeitando o Não Perturbe sem a opção e furando com ela).

### Mudado
- **Interruptor para a chamada furar o Não Perturbe (padrão desligado).**
  - Chave nova `isaCloudCallsBreakDoNotDisturb` (BOOL, padrão NO), com migração em `MLXMPPManager.m` (a tela de notificações lê a chave, e o `@defaultsDB` lança erro se ela faltar, ver C18).
  - Interruptor em Configurações → Notificações (`GeneralSettings.swift`).
  - A extensão de notificação (`NotificationService.m`, `isaCloudPostCallFallbackForMessage:accountID:payload:`) usa `UNNotificationInterruptionLevelTimeSensitive` só com a opção ligada e `UNNotificationInterruptionLevelActive` sem ela.
  - Motivo: quem está no Não Perturbe não deve ser interrompido sem ter escolhido isso.

## 0.0.1 (build 138) — 28/11/2026

Enviado ao TestFlight às 11:25 e instalado no `.dev` do iPhone (PR 101; testado no `.dev` em 28/11: o aviso aparece, fura o Não Perturbe, toca o sino e se repete).

### Corrigido
- **Chamada recebida com o app em segundo plano: aviso local quando o CallKit recusa a chamada.**
  - **Antes:** `reportNewIncomingVoIPPushPayload` falhava com `Error Domain=com.apple.CallKit.error.notificationserviceextension Code=2` (o app não tem a entitlement de push filtering, ainda não liberada pela Apple). O iPhone não tocava e a pessoa não ficava sabendo da ligação. Diagnóstico de 28/11/2026, com uma chamada de teste do Android para uma conta aberta no Gajim, no Android, no iOS (build 137, produção) e no Monal do macOS: o servidor entregou o convite a todos, o Android tocou e o iOS caiu nesse erro. O mesmo erro aparece no log de 27/11.
  - **Agora:** `NotificationService` (`handleIncomingVoipCall:`), no erro do completion e antes do `killAppex`, posta uma notificação local `isaCloud-call-<proposeID>` (título com o nome do contato, corpo "Chamada de áudio/vídeo recebida", som padrão, nível `active`, `userInfo` com `isaCloudIncomingCallPayload`). Método `isaCloudPostCallFallbackForMessage:accountID:payload:`; a postagem é síncrona (`postUserNotificationRequest:`, com timeout de 1 s), então sai antes do `killAppex`.
  - Tocar na notificação (`MonalAppDelegate`, `didReceiveNotificationResponse:`) decodifica o payload, ignora propostas com mais de 60 s (carimbo `delay` ou data da notificação), posta `kMonalIncomingVoipCall` no `MLNotificationQueue` (o `MLVoIPProcessor` faz o desempate e mostra a tela de chamada) e chama `incomingWakeupWithCompletionHandler:`.
  - Ao remover a chamada recebida (`MLVoIPProcessor removeCall:`), a notificação entregue `isaCloud-call-<jmiid>` é removida.
  - Textos novos: "Incoming audio call" e "Incoming video call" (pt-BR no override do isaCloud). A extensão lê o texto do bundle do app, porque o merge das traduções do isaCloud só roda no target do app.
  - **Fura o Não Perturbe:** nível `timeSensitive`, com a entitlement `com.apple.developer.usernotifications.time-sensitive` só no app (`Monal/Monal.ios.entitlements` e `isaCloud/dev-entitlements/Monal.ios.entitlements`). No target da extensão a assinatura recusa a entitlement ("not found and could not be included in profile"), mas o aviso postado pela extensão vale como do app (testado no `.dev` em 28/11: saiu com som com o Não Perturbe ligado).
  - **Toque de ~28 s no lugar do bip:** `isaCloudCallRingSoundName` gera um sino de duas notas (G5 e E5, a cada 2,5 s) em WAV PCM de 16 bits e o grava uma vez em `<app group>/Library/Sounds/isacloud-ring-v1.wav`, um dos lugares onde o `UNNotificationSound` procura. Sem arquivo de áudio de terceiros e sem mexer no `project.pbxproj`. Se a gravação falhar, usa o som padrão.
  - **Repetição:** o iOS corta o som quando o banner temporário some (em menos de 10 s no teste), e o app não consegue forçar o estilo "Persistente". Por isso, além do aviso imediato, a extensão agenda `kIsaCloudCallRepeatCount` (5) repetições a cada `kIsaCloudCallRepeatInterval` (8 s), até `kIsaCloudCallMaxRingSeconds` (45 s) contados do `propose` (`MLConstants.h`). Identificadores `isaCloud-call-<id>` e `-r1`…`-r5` (`HelperTools isaCloudCallNotificationIdentifiersForJmiid:`).
  - **Fim das repetições:** `HelperTools isaCloudRemoveCallNotificationsForJmiid:` apaga as pendentes e as entregues, e espera até 300 ms pela central de notificações. É chamado:
    - pela extensão, ao receber `retract`, `reject`, `accept`, `proceed` ou `finish` (`MLMessageProcessor`);
    - pelo app, ao tocar no aviso;
    - no `MLVoIPProcessor removeCall:`.
  - **Limite conhecido:** se o fpush descartar o push do `retract` pelo limite de 20 s, o aviso segue tocando até os 45 s.

## 0.0.1 (build 137) — 27/11/2026

Enviado ao TestFlight às 19:55 e instalado no `.dev` do iPhone (PR 100; testado no `.dev` em 27/11: com OMEMO, sem OMEMO, cancelamento e posição do menu).

### Novo
- **Mensagem agendada (1:1, até 72 h).**
  - Toque longo no botão de enviar (`Menu` com ação principal em `ChatInputBar.swift`, ancorado no botão; o `.contextMenu` levantava o botão para o terço superior da tela): "Em 5 minutos", "Em 30 minutos", "Em 1 hora" e "Escolher data e hora…". Só em conversa 1:1, com texto, sem anexo, resposta ou edição, conectado e com o servidor anunciando `urn:isacloud:schedule:0` (`-[xmpp supportsScheduledMessages]`).
  - O servidor guarda e entrega (`mod_isacloud_schedule`, no `isacloud-custom-plugins`, ativo na srv-01 em isacloud.im, xmpp.social.br e voz.social.br). O app monta a mensagem como num envio (OMEMO cifrado na hora de agendar) e a manda dentro de um IQ `<schedule at><forwarded>`; também `list` e `cancel`.
  - O texto fica numa tabela local (`isacloud_scheduled_message`, migração 11 do isaCloud). Quando o eco chega (carbon `sent` ou MAM), `MLMessageProcessor` põe a mensagem no histórico com o texto guardado e a data do horário marcado, antes do descarte da cópia OMEMO do próprio aparelho. A cópia local só é descartada 7 dias depois do horário, para o eco que vem pelo catch-up do MAM.
  - Faixa acima do campo ("N mensagens agendadas · HH:MM") e lista com "Cancelar envio" (`ScheduledMessages.swift`).
  - Análise e protocolo em `docs/analise-mensagem-agendada.md`; instruções para Android e Web em `docs/guia-mensagem-agendada-android-web.md`.

## 0.0.1 (build 136) — 27/11/2026

Enviado ao TestFlight às 16:15 (PR 99 e a limpeza da notificação vazia; as duas correções testadas no `.dev` em 27/11, a da notificação vazia com o `.dev` já recebendo push).

### Corrigido
- **Canal leve: a conversa volta na ordem certa depois da busca, e a lista mostra a última mensagem de verdade.**
  - **Antes:** a busca da lacuna trazia mensagens do arquivo com ids novos, e as menções que tinham chegado ao vivo durante a lacuna eram movidas para o fim. Quando a menção chegava antes de mensagens buscadas de horário posterior, a conversa ficava fora de ordem. Em 27/11, numa sala de canal leve, duas mensagens ao vivo (14:52 e 14:55) ficaram depois de mensagens de 15:13 e 15:14, e a prévia da lista mostrava 14:55 em vez de 15:16.
  - **Agora:** a reordenação pega o trecho inteiro desde a primeira mensagem ao vivo da lacuna (`isaCloudMoveLiveMessagesAfterGapFillInChat:`): as mensagens buscadas a partir desse horário são copiadas junto e entram em ordem de horário. As mensagens buscadas mais antigas que isso ficam onde estão. Os banners removidos são só os das mensagens que chegaram ao vivo (`liveNewIds`), então as mensagens do arquivo continuam avisando. Depois de mover, a lista de conversas relê a prévia (`kMonalContactRefresh`). Log: "gap fill of … : N messages, M moved", com N = mensagens da sala com id maior que a abertura da busca.
- **Notificação vazia ("isaCloud" sem texto) não fica mais pendurada até abrir o app.**
  - **Antes:** sem push filtering, a extensão entrega um placeholder passivo a cada push. Ele só era apagado no push seguinte (que entregava outro) ou quando o app abria. Medido em 27/11/2026: ficava de 1 a 96 min, ao lado da mensagem de verdade e, em cerca de 18 de 49 execuções, sozinho, porque a mensagem tinha sido lida em outro aparelho durante a execução.
  - **Agora:** `PushSingleton killAppex` chama `HelperTools removeIsaCloudPushPlaceholdersBeforeExitWithTimeout:0.3` antes do `_exit`, já depois do `disconnectAll`: lista as notificações entregues, apaga as marcadas com `isaCloudPushPlaceholder` e espera (no máximo 300 ms no total) a central de notificações responder. Log: "removed N push placeholder notification(s) before exit", "no push placeholder to remove before exit" ou "no answer from the notification center". Análise em `docs/analise-notificacao-pela-propria-mensagem.md` (alternativa B).

### Técnico
- **Push no `isaCloud.dev` (27/11/2026).** O `.dev` passa a receber push de verdade e a rodar a extensão de notificação, para testar mudanças nela sem ir ao TestFlight.
  - `isaCloud/dev-entitlements/Monal.ios.entitlements`: `aps-environment = development`.
  - `XMPPIQ setPushEnableWithNode:onAppserver:`: quando o `kAppGroup` termina em `.dev`, o `pushModule` é `isaCloudDeviOS` (mais `-sandbox`), não `monalProdiOS`. O `.dev` tem tópico APNs próprio (`br.com.isacloud.messenger.dev`).
  - Servidor (srv-01, 27/11 15:10): módulo `isaCloudDeviOS-sandbox` no fpush, com o certificado "APNs SSL (Sandbox)" do App ID `.dev` (válido até 27/12/2027). Ver o README do fpush.
  - Se o `.dev` e o app de produção estiverem logados na mesma conta, os dois recebem o push.

## 0.0.1 (build 135) — 26/11/2026

Enviado ao TestFlight às 16:27 (PR 98; testado no `.dev` em 26/11, 10:31 → 11:53, abrindo sem encerrar: 26 salas buscadas em ~10 s com a `conversejs.org` fora do ar).

### Corrigido
- **Canal leve: a busca ao abrir não deixa mais canais para trás quando uma sala não responde.**
  - **Antes:** a lacuna era por conta. Uma sala inacessível (`support@conference.monocles.eu`, `remote-server-timeout`, e uma consulta perdida quando o app congelou) deixava a lacuna da conta aberta, e as outras salas, já marcadas como buscadas, não eram buscadas de novo enquanto o processo vivesse. Em 26/11 a abertura das 10:07 não trouxe nada (o servidor tinha guardado 11 no guiaxmpp, 10 no conversations, 4 no prosody); só ao matar o app vieram 167, 80, 63, 55 e 52 mensagens.
  - **Agora:** cada sala tem a própria lacuna (`_isaCloudRoomGapSince`), marcada a cada inativo, inclusive com busca em voo. Uma consulta enviada antes do último inativo é reenviada, e a resposta velha é ignorada (confere `since` e `h0`). Sala que falha não segura as outras e só é tentada de novo depois do próximo inativo. O banco guarda só a data mais antiga pendente (`isaCloudSyncMucLightGapStart`). A contagem do servidor (`deferred`) também dispara a busca de uma sala que o app não sabia que precisava buscar.

## 0.0.1 (build 134) — 25/11/2026

Enviado ao TestFlight às 16:27 (branch `fix/descoberta-incompleta-na-retomada`; boot de 60 s nos dois simuladores e `.dev` no iPhone antes do envio; o caso real não se reproduz sob demanda).

### Corrigido
- **Foto sem envio numa sessão retomada cuja descoberta de serviços não terminou.**
  - **Sintoma (log de produção de 25/11, conta `im.isacloud.cc`):** o pedido de slot do HTTP Upload saía sem `to` e o Prosody respondia `service-unavailable`. O estado da conta estava com `accountDiscoDone=0`, `supportsHttpUpload=0` e `supportsPubSub=0` em todas as retomadas; só desativar e reativar a conta resolvia.
  - **Causa provável:** o restart do Prosody (13.0.8, ~14h) obrigou uma sessão nova; o app foi congelado antes de processar o disco, e o servidor aceitou retomar essa sessão nas vezes seguintes. A retomada reaproveita o estado salvo e nunca repete o disco.
  - **Correção:** `isaCloudDropResumeIfDiscoIncomplete` (em `xmpp.m`), chamado antes do `<resume>` inline do SASL2 e do legado. No app principal, se a sessão salva tem `streamID` e `accountDiscoDone=NO`, zera o `streamID` e abre sessão nova; as mensagens sem ack são reenviadas depois do `<enabled>`. Uma vez por conta e processo; a extensão não muda. Log: "whose disco never finished ... binding a new session instead of resuming".

## 0.0.1 (build 133) — 25/11/2026

Enviado ao TestFlight às 13:32 (C39, PR 96, branch `fix/c39-mimetype-arquivo-retratado`; boot de 60 s nos dois simuladores e `.dev` no iPhone antes do envio).

### Corrigido
- **Arquivo apagado ou retratado durante a checagem de tipo e tamanho (C39): o `MLAssert` virou aviso e retorno.** `setFiletransferInfoForHistoryId:` não grava mais tipo e tamanho quando a mensagem já não é arquivo, e a resposta do HEAD relê a mensagem do banco antes de gravar.

## 0.0.1 (build 132) — 25/11/2026

Enviado ao TestFlight às 12:42 (bolinha de atualização no título, PR 95, testada nos simuladores; correções do canal leve, PR 94 e servidor, testadas no `.dev`).

### Adicionado
- **Bolinha de atualização no título "Conversas".**
  - **O que é:** uma bolinha rosa pequena, pulsando, logo depois do título, em posição de sobrescrito. Ela aparece enquanto alguma conta ativa conecta ou faz o catchup, e isso inclui a busca dos canais leves: `xmpp.isaCloudCatchingUp` é `kStateBound` com `!_catchupDone` ou `inCatchup` não vazio.
  - **Sem piscar:** só aparece se isso durar 0,5 s e, depois de aparecer, fica pelo menos 0,8 s (`isaCloudCatchupDotTick:` no `MonalAppDelegate`, chamado pelo `handleSpinner` e por um timer de 0,25 s só enquanto ela é necessária).
  - **Spinner:** o de "não conecta" (5 s) a substitui.
  - **Acessibilidade:** com "Reduzir movimento" ela fica parada, e o VoiceOver lê "Conversas, atualizando".
  - **O título:** vira um `titleView` do tamanho do texto, com a bolinha fora dele, então não sai do centro.

### Corrigido
- **Canal leve: um despertar em segundo plano com a lacuna aberta não dispara mais uma segunda busca.** `isaCloudNoteClientInactive` só guarda o momento do inativo (`_isaCloudInactiveDuringGap`) quando uma busca já começou na lacuna (`_isaCloudGapStartedRooms` ou `_isaCloudGapDoneRooms` não vazios); sem busca, o início da lacuna no banco já cobre o momento. Antes, o fim da próxima busca abria uma lacuna nova desde esse despertar (visto no log de produção: às 08:16 uma segunda busca desde 04:22). Log novo: "inactive with a gap already open ... and no fill running, the gap start covers it".
- **Servidor: o `<markable/>` (XEP-0333) não torna mais importante a mensagem comum de canal leve.**
  - **Antes:** Conversations e Gajim põem o marcador em toda mensagem de canal, e o `is_important` o considerava antes da regra de `groupchat`. Essas mensagens escapavam do descarte e acordavam o aparelho por push: 57 de 57 das que vazaram na noite de 24→25/11.
  - **Agora:** a sala leve tem regra própria (`is_light_important`). Só passam assunto, convite, mensagem cifrada e menção. Marcadores e digitação sem corpo são descartados sem contar.
  - Mudança no `mod_csi_battery_saver`, no repo `isacloud-custom-plugins`.
- **Servidor: o reload do `mod_csi_battery_saver` não deixa mais sessões inativas sem filtro.**
  - **Antes:** o `module.unload` tira o filtro de todas as sessões. O módulo recarregado só o recolocava quando o cliente mandava `<inactive/>` de novo. Uma sessão hibernada em canais grandes ficava recebendo tudo e podia estourar a fila do smacks ("Too many unacked stanzas").
  - **Agora:** ao carregar, o módulo chama o mesmo `client_inactive` para cada sessão com `session.state == "inactive"` (o estado do `mod_csi`). A lista de salas leves da sessão sobrevive ao reload. O log mostra "filter re-armed on N inactive session(s) at load".

## 0.0.1 (build 131) — 24/11/2026

Enviado ao TestFlight às 16:44 (canal leve, fase A, PR 92, e a opção "Abrir isaCloud Meet", PR 93; o canal leve foi testado no `.dev` e a opção do Meet nos simuladores).

### Adicionado
- **Canal leve (fase A do app; servidor com a extensão `urn:xmpp:isacloud:muc-light:0` no `mod_csi_battery_saver`).** Com o app inativo, o servidor deixa de mandar ao celular as mensagens comuns dos canais leves (só chegam menções e mensagens da própria sala); quando o app volta a ficar ativo, ele busca o intervalo no MAM de cada canal leve. Canal é leve por padrão e grupo não; o interruptor "Canal leve" nos detalhes de qualquer sala troca isso (coluna `buddylist.isacloud_muc_light`, migração isaCloud 10, que também cria `account.isacloud_muc_light_gap_start`). A lista de salas leves com MAM vai ao servidor num `enable` (coalescido em 1 s) depois do disco da conta, de cada entrada em sala, da troca do interruptor e da saída de uma sala. O início do intervalo é gravado no `csi inactive`; se o app fica inativo de novo durante a busca, o fim da busca abre um intervalo novo a partir desse momento, em vez de apagar. Salas que não entram logo depois de uma sessão nova (2 min) não seguram o intervalo para sempre. Depois da busca, as mensagens ao vivo recebidas durante o intervalo (as menções) vão para o fim, com ids novos (`isaCloudMoveLiveMessagesAfterGapFillInChat:`: arquivos, reações e índice de busca acompanham; respostas não quebram, porque o vínculo é o id da mensagem), para a ordem ficar certa; o chat aberto troca as linhas e os banners dessas menções saem da central. Apps sem a extensão (Web, Android, outros) não mudam nada. Análise em `docs/analise-canal-leve.md`.
- **Opção "Abrir isaCloud Meet" (No app / No navegador).** Em Configurações › Interface, abaixo de "Abrir URLs no Safari integrado"; chave `isaCloudMeetOpenExternally` (padrão SIM, em `MLXMPPManager`). Todo link `https://meet.isacloud.cc` (o `/join/<id>` com desvio para o `hostURL` do Keychain e o `hostURL` da nota local) segue essa opção no `ExternalLinkViewModifier`, não mais o `useInlineSafari`. No navegador (`UIApplication.shared.open`) dá para alternar às mensagens durante a chamada; o fechamento automático da aba depende do `window.close()` no `galene.js` (servidor). Testado nos simuladores iOS 18.6 (XR) e iOS 27: a opção aparece com o padrão No navegador, a troca é gravada, No app abre o SFSafariViewController e No navegador abre o Safari (com o "◀ isaCloud" para voltar). Falta o teste no iPhone (microfone com o Safari em segundo plano).

### Corrigido
- **Abertura a frio deixava o app "inativo" para o servidor.** Na abertura a frio o estado do app é "background" durante o `didFinishLaunching`, então as contas nasciam com CSI inativo, e o atalho `nowForegroundedAtLaunch` (builds 6-9 e 98) só trocava as flags: o servidor tratava o app como inativo durante todo o primeiro uso, até ir para o fundo e voltar (com o canal leve, os canais ficariam parados com o app aberto). Agora o atalho também chama `setClientActive` em cada conta, que só despacha para a fila de recebimento, sem esperar por ela. A busca do intervalo do canal leve roda também no fim da retomada (smacks resume), porque o app costuma ficar ativo antes de a conexão voltar.

## 0.0.1 (build 130) — 24/11/2026

Enviado ao TestFlight às 14:05 (nota local com o link de anfitrião ao criar uma conferência e aviso com "Ver", PR 91; testado no `.dev`).

### Adicionado
- **Nota local com o link de anfitrião ao criar uma conferência.** Ao criar a sala pelo clipe, o app grava nas notas para mim mesmo da conta, só neste aparelho, "Este é o link para acessar sua nova conferência:" e o `hostURL`. A nota é criada junto com a sala, mesmo que o link do campo não seja enviado. É gravada como mensagem recebida e não lida (`DataLayer isaCloudAddLocalUnreadNote:toSelfChat:forAccount:`, `inbound=1`, `unread=1`), então conta na lista, nos selos e no ícone e sobe as notas para o topo. Notas arquivadas são desarquivadas (`addActiveBuddies`), e silenciadas continuam sem contar. Nunca vai pelo XMPP, porque o `hostURL` é credencial, e o texto não entra no log. Aviso de mensagem nova sem banner (`showAlert` falso). O `MLNotificationManager` agora confere o `showAlert` antes de registrar o texto da mensagem no log. Quando a mensagem com o link de convidado é enviada, um aviso acima da caixa de texto diz "Link de anfitrião enviado para você mesmo!" por 5 s, com "Ver" em rosa que abre as notas para mim mesmo (`ChatInputModel.showNotice` com `actionTitle`/`action`). Uma vez por sala, e não aparece se a sala foi criada nas próprias notas.

## 0.0.1 (build 129) — 23/11/2026

Enviado ao TestFlight às 14:35 (brilho da original no pulo e citação sem vínculo com balão, PR 90 e PR 25 do fork; testado no `.dev`).

### Adicionado
- **A mensagem de destino de um pulo brilha por um instante.** Depois do toque numa citação (ou de abrir a conversa por um resultado da busca), a linha da mensagem ganha uma faixa rosa (`isaCloudPink` a 25%) na largura toda, atrás do balão, quando a lista para nela (no fim de `scrollToSearchedMessage`, cerca de 0,7 s depois do toque, mesmo se a original já estava na tela): entra em 0,15 s, fica até 1,15 s e some em 0,8 s; sem animação com "Reduzir movimento". Cobre texto, foto, vídeo, GIF, figurinha e enquete, porque fica no `messageBuilder` do `ChatView.swift` (`JumpHighlightBand`, observando o `JumpHighlight`), sem mexer no fork; a linha "Lido até aqui" fica fora da faixa, e a abertura na primeira não lida não brilha. Um toque novo substitui o brilho anterior (contador `generation`). Igual ao que o Android e o Web já fazem.
- **Citação sem vínculo com a original ganha um ícone e um aviso.** Quando a mensagem começa com uma citação mas não tem o id da original (resposta de um app sem XEP-0461, resposta antiga ou citação digitada à mão), a primeira citação mostra um `info.circle` pequeno no canto, na cor da barra; tocar nela abre, por 3 s, um balão nativo (popover) preso à própria citação com "Esta citação não está ligada à mensagem original" (texto novo, com tradução pt-BR), em vez de não fazer nada (a cápsula no topo do chat ficava discreta demais). O fork do ExyteChat ganhou os parâmetros `isLinked` e `unlinkedHint` no `onQuoteTap` (branch `feat/citacao-sem-vinculo`); no app, o aviso "Mensagem original indisponível" virou `QuoteNotice`, e um aviso novo não é escondido pelo temporizador do anterior.

## 0.0.1 (build 128) — 23/11/2026

Enviado ao TestFlight às 11:54 (reply XEP-0461, fases 1 e 2; testado no `.dev` e conferido no Gajim).

### Adicionado
- **Toque na citação leva à mensagem original (XEP-0461, fase 2).** Tocar no primeiro bloco citado de uma resposta abre a conversa na mensagem citada (`ChatView.onQuoteTap` no fork do ExyteChat, `jumpToQuotedMessage` em `Monal/Classes/ChatView.swift`). A original é achada pelo `isacloud_quote_id` (a mesma busca da miniatura) e o pulo é o da busca (`jumpToSearchedMessage`, que agora devolve se o pulo vai acontecer), mas **com a lista visível** (`jumpKeepsListVisible`): esconder a lista, como na abertura pela busca, deixava a conversa em branco por cerca de 1 s. Quando não há id (citação antiga, só texto), não faz nada; quando a original não está no banco, foi retratada ou está longe demais, aparece por 2,5 s o aviso "Mensagem original indisponível" (texto novo, com tradução pt-BR no override do isaCloud). Sem destaque da mensagem depois do pulo: a fila de pulo não tem esse recurso. Fork do ExyteChat na revisão `3c09327` (PR 24). PR 89.
- **Resposta no padrão XEP-0461, fase 1 (só protocolo; a tela não muda).** Toda resposta com id conhecido leva `<reply xmlns='urn:xmpp:reply:0'>` (o `id` é o `messageid` em 1:1 e o `stanza-id` em grupo e canal; o `to` é o autor da original, achado no banco, e sai sem `to` quando a original não está lá) e o `<fallback xmlns='urn:xmpp:fallback:0'>`, quando o corpo começa com a citação. O `end` é contado em pontos de código (`QuoteFormatting.replyFallbackEnd`), nunca em UTF-16 nem em caracteres visíveis. Resposta a foto, GIF ou figurinha continua levando `<isacloud-quote>`, com o mesmo id. Com OMEMO, os elementos ficam fora da criptografia, como o `isacloud-quote`. Leitura: `<reply>` tem precedência sobre `isacloud-quote`, ao vivo, MAM e carbons. A coluna `isacloud_quote_id` passa a guardar o id da mensagem respondida de qualquer tipo (sem migração nova). O disco anuncia `urn:xmpp:reply:0`. Não muda a exibição: a citação continua em texto, com a miniatura de sempre. Contrato em `docs/contrato-reply-xep0461.md`; testes em `QuoteFormattingTests` (os 4 casos da tabela 3.1 e os de corpo sem citação ou com citação no meio); pontes em `ReplyFormatting.swift`.

## 0.0.1 (build 127) — 23/11/2026

Enviado ao TestFlight às 10:12 (C38: extensão de notificação morta com `0xdead10cc` no fim do prazo e "New Message?" com o app principal rodando; compilado no simulador e instalado no `.dev`, que não recebe push: a validar no TestFlight).

### Corrigido
- **C38: extensão de notificação morta com `0xdead10cc` e "New Message?" (23/11/2026 07:47:44, build 126).** A conta do xmpp.social.br ficou com a escrita no banco aberta esperando a confirmação de uma escrita na rede (`freezeSendQueue` dentro de `createTransaction`, `sendQueue` em `isaCloudWaitForWriteCompletion`), e no fim do prazo o `serviceExtensionTimeWillExpire` travou ao entregar o conteúdo, porque a fila do UserNotifications estava presa numa remoção de aviso de sync error. Agora: na extensão a espera da confirmação de escrita é de 5 s (15 s no app); a extensão não chama mais o `updateSyncErrors` (os avisos de sync error estão desligados, `ISACLOUD_SHOW_SYNC_ERROR_NOTIFICATIONS 0`, e o app principal continua removendo os antigos); e o `serviceExtensionTimeWillExpire` entrega o conteúdo noutra thread e espera no máximo 1 s antes do `_exit`, que solta banco e lock.
- **"New Message?" com o app principal rodando (23/11/2026 08:08:33, sem crash).** Com o app acordado em segundo plano, a extensão alimentava o handler e dava `_exit` na própria fila XPC; um segundo push chegou 5 ms depois, ficou atrás dessa fila e morreu sem resposta. Agora, nesse caminho e no IPC `Monal.disconnectAll`, a extensão sai da fila XPC e só se encerra 0,5 s depois, se não chegou push novo; se chegou, alimenta também esse (app ainda rodando) ou trata como primeiro push (app saiu). Registro em `docs/analises-crashes.md` (C38).

## 0.0.1 (build 126) — 22/11/2026

Enviado ao TestFlight às 20:11 (enquetes: correções 2 a 5 de `docs/correcoes-enquetes-web-ios.md`, PR 87; C37, reação em canal sem occupant-id próprio, PR 88; testado no `.dev`).

### Corrigido
- **C37: reagir num canal derrubava o app quando o occupant-id próprio estava vazio.** Numa sala com occupant-id, quando outra sessão do mesmo nick sai (ex.: Gajim, "Replaced by new connection"), a sala manda uma presença própria `type='unavailable'` com status 110 e sem `<occupant-id>`; o `MLMucProcessor` a trata como entrada na sala e gravava `nil` no occupant-id próprio. A reação seguinte nesse canal disparava o `MLAssert` de `DataLayer setReactions:...` (crash de 22/11/2026 12:08, `commteam@muc.xmpp.org`). Agora a presença sem o elemento não apaga o valor (só uma sala sem occupant-id limpa), e `sendReactions` não grava a cópia local quando não há chave: a reação já foi enviada e o reflexo da sala a grava com o occupant-id. Herdado do Monal (`upstream/develop` igual).
- **Enquete podia voltar a aparecer como aberta depois de encerrada.** `closePollAndAddToHistory:` enviava o `<poll-closed>` e só depois gravava o `closed_at` na original: um crash ou kill no meio deixava a enquete aberta e o "Encerrar" de novo no menu (no Android isso levou a quatro fechamentos da mesma enquete). Agora a original (e as cópias duplicadas da mesma enquete, `setPollClosedJSON:closedAt:forPollMessageId:inChat:forAccount:`) é marcada como encerrada **antes** do envio, e a marca é desfeita se o envio falhar. Correções 2 e 4 de `docs/correcoes-enquetes-web-ios.md`.
- **Tally congelado também na original.** Ao encerrar e ao receber um fechamento válido do criador, a original passa a guardar o JSON do fechamento (`isacloud_poll_closed`), e não só o `closed_at`. O cartão da original mostra o resultado congelado com o rodapé "Enquete encerrada · N votos" (`.closed`), com o voto próprio marcado; o fechamento sem original continua "Resultado final". `pollClosedJSONForOutboundMessageId:` ignora linhas com `isacloud_poll`, para que um reenvio da original não leve o `<poll-closed>` junto.
- **Um cartão por enquete: o fechamento não aparece mais como segundo cartão.** Um `<poll-closed>` recebido, válido e com a original no banco, é aplicado na original e a linha dele é apagada (`deleteMessageHistoryLocally`) antes de virar mensagem ou notificação; fechamento repetido também. O nosso fechamento continua no banco (o `xmpp.m` lê o JSON dele pelo messageid para enviar e reenviar), mas o `ChatView` não o desenha quando a original está no chat (`PollCardRules.hidesClosing`, aplicado na carga, no histórico, no salto, nas notificações e ao encerrar). A mesma regra esconde os fechamentos duplicados antigos. Quem entrou depois e não tem a original continua vendo "Resultado final". A paginação para trás conta as linhas do banco, não as desenhadas. Correção 3 de `docs/correcoes-enquetes-web-ios.md`.
- **Enquete que chegava depois do próprio fechamento ficava aberta.** Ao rolar o histórico para trás (MAM), o `<poll-closed>`, mais novo, chega antes da enquete e era gravado como "Resultado final"; a enquete aparecia aberta e votável. Agora, ao gravar uma enquete, `adoptEarlierPollClosingsForPollHistoryId:...` procura fechamentos dela já gravados no chat (`pollClosingHistoryIdsForPollMessageId:inChat:forAccount:`, por texto, conferindo o `messageId` decodificado), valida criador e título/emojis e adota o mais antigo válido; os recebidos de outras pessoas são apagados (`kMonalDeletedMessageNotice`) e o `ChatView` tira da tela o "Resultado final" que ficou redundante. A regra do criador saiu do `processPollClosedNode` para `PollRules.sameCreator` (com testes), usada pelos dois caminhos. Correção 5 de `docs/correcoes-enquetes-web-ios.md`.

## 0.0.1 (build 125) — 21/11/2026

Enviado ao TestFlight às 17:08 (correções do `0xdead10cc` C35 e C36; compilado no simulador, a validar no TestFlight e no `.dev`).

### Corrigido
- **C35: gravação adiada do estado ainda aberta na suspensão.** O timer de 1 s do limitador (`isaCloudFlushPendingPersist`) conferia o desligamento e o congelamento só antes de abrir a transação. No C35 (build 122, 21/11/2026 12:15:36) ele passou pela checagem, esperou a trava de escrita atrás das gravações da desconexão e ainda estava gravando quando o iOS suspendeu o app. Agora confere de novo dentro da transação, já com a trava; se o app está desligando ou congelado, a gravação fica pendente. Só nesse caminho: o `isaCloudShuttingDown` liga antes do `disconnectAll`, e as gravações do próprio desligamento não podem ser puladas.
- **C36: desligamento do despertar por push preso na escrita do último ack.** Com Wi-Fi bom (log do sistema do iPhone), a confirmação do `sendLastAck` não chegou nem depois do `force_cancel` do `close`, e o `cleanupSendQueue`, o congelamento e a liberação do `locks/MainApp` esperaram atrás dela até a suspensão (`0xdead10cc` no lock do processo, 21/11/2026 16:39:46, build 124). Agora cada escrita tem a própria condição (`IsaCloudWriteCondition`, com `completed`/`abandoned`): o `close` solta a escrita pendente, e a espera depois do `force_cancel` tem prazo de 2 s em vez de ser infinita. Também `WAKEUP_TIMEOUT` 20 s → 15 s: o iOS avisa em ~26 s, tira o tempo em ~31 s e suspende ~4 s depois.

## 0.0.1 (build 124) — 21/11/2026

Enviado ao TestFlight às 16:06 (correções de ligação: Jingle sem `name` no Rust e extensão que morria antes do CallKit; testado no `.dev`, com os simuladores desligados).

### Corrigido
- **Ligação com o app fechado nunca tocava no iOS (bug herdado do Monal).** Na extensão de notificação, `handleIncomingVoipCall` chamava `disconnectAndFeedAllWaitingHandlers`, que desde o commit upstream `8044d7c99` termina com `killAppex` (`_exit`): o processo morria antes de `reportNewIncomingVoIPPushPayload`, então o app principal nunca era acordado (log de 21/11/2026 15:36: "Got incoming VOIP call" e "Now killing appex process", sem "Dispatching voip call to mainapp"). Novo `disconnectAndFeedAllWaitingHandlersWithoutKilling`, usado só nesse caminho; a extensão morre no `completion` do `reportNewIncomingVoIPPushPayload`, como antes. Os outros chamadores não mudaram. **A validar no `.dev`** (o upstream pode ter o mesmo problema: vale avisar o Monal).
- **Ligação de áudio vinda do isaCloud Web caía depois de atendida no iOS.** O `session-initiate` da Web traz o codec `red` com `<parameter value='111/111'/>`, sem `name`; o leitor Jingle → SDP em Rust (`rust/sdp-to-jingle`, `JingleRtpSessionsPayloadTypeParam`) exigia `@name` (erro `missing field @name`), devolvia nada e o `MLCall.m` respondia `session-terminate` com `failed-application` ("Failed to convert jingle to raw sdp!", log de 21/11/2026 15:28, 13 s depois de atender). Agora o `name` é opcional e o parâmetro sem nome vira um token cru do `a=fmtp` (`a=fmtp:63 ...;111/111`). Teste Rust com o XML real da Web (`cargo test -p sdp-to-jingle`). O Android já atendia. A Web também vai deixar de mandar o parâmetro sem nome (XEP-0167 pede `name`). Pede recompilar o xcframework (`rust/LibMonalRustSwiftBridge`, ignorado pelo Git) antes do archive.

## 0.0.1 (build 123) — 21/11/2026

Enviado ao TestFlight às 13:52 (enquetes do Fluux, PR 86, e criar conferência pelo Galene, mesclada direto na `isaCloud` a partir da `feature/video-conferencia`; testado no simulador e no `.dev`).

### Alterado
- **Figurinhas saíram do menu do clipe.** O acesso fica só no atalho de figurinha dentro da caixa de texto (`ChatInputBar.swift`, o item "Stickers" do `Menu` foi removido; `onPickSticker` continua sendo usado pelo atalho). A string "Stickers" segue em uso no rótulo de acessibilidade do atalho.

### Adicionado
- **Criar conferência (vídeo chamada pelo Galene).** Item "Criar conferência" no menu de anexos do chat: `POST https://meet.isacloud.cc/meet-api/v1/rooms` (`IsaCloudConferenceApi`, 15 s, sem cookies, só aceita 201 e URLs https do host) e o texto "Acesse a vídeo conferência pelo link: <roomURL>" vai para o compositor, sem enviar. O `hostURL` (credencial de quem criou a sala), o `hostKey` e a validade ficam só no Keychain (`IsaCloudConferenceStore`, serviço `IsaCloudMeet`, `ThisDeviceOnly`), nunca no chat nem em log. Tocar no link `/join/<id>` (balão do chat, pelo `ExternalLinkViewModifier`, sem mexer no fork do ExyteChat) abre o `hostURL` se este aparelho criou a sala, senão a página pública. O card "Sua conferência está pronta" na lista de conversas foi retirado por ora: o anfitrião entra tocando no mesmo link enviado ao convidado. O convidado não precisa de nada no app: a página web `/join/<id>` faz a entrada. Textos em inglês e pt-BR no override do isaCloud. Guia e decisões em `docs/implementacao-video-conferencia-ios.md` e `docs/decisoes-conferencia-galene-ios.md`.
- **Enquetes em grupos e canais (`urn:fluux:poll:0`, compatível com o Fluux e com o app Android).** Item "Enquete" no clipe, só em sala com `urn:xmpp:occupant-id:0`: pergunta (obrigatória), descrição opcional, 2 a 9 opções com 1️⃣…9️⃣ por posição, múltipla escolha e ocultar resultados (sem prazo na v1). O `<poll>` vai no stanza externo com o `<fallback>` (também em OMEMO, em claro, decisão da v1). O cartão (`PollMessageBubble` em `PollViews.swift`) mostra o placar e o rodapé de estado; um toque numa opção vota: o conjunto completo de reações no stanza-id da enquete (XEP-0444), escolha única substitui o voto anterior, e a votação não entra nas reações recentes. Regras em `PollCardRules.swift`, que usa `Polls.swift`.
- **Encerrar enquete pelo menu da mensagem.** Só o criador, em enquete aberta, com confirmação antes: envia `<poll-closed>` com o tally das reações atuais (voters em nicks, sem JID) e marca a original com `isacloud_poll_closed_at`; o cartão da original e o do encerramento se redesenham na hora (`kMonalUpdatedMessageNotice` com `pollUpdate`, em `MLXMPPManager closePollAndAddToHistory` e em `MLMessageProcessor processPollClosedNode`). Recebimento só congela a original se o encerramento vier do criador, com título e emojis iguais. Enquete não é editável.
- **Banco:** migração 9 do isaCloud: colunas `isacloud_poll`, `isacloud_poll_closed` e `isacloud_poll_closed_at` em `message_history` (idempotente).

### Corrigido
- **Keycap (1️⃣) voltava malformada do banco.** `HelperTools createReactionsSetFromString` punha o VS16 no fim do cluster (`0031 20E3 FE0F`), então um voto em `1️⃣` não casava com a opção nem era reenviado certo. Agora o FE0F volta logo depois da base (`0031 FE0F 20E3`). Teste em `HelperToolsTest.swift`.
- **Chips de reação não repetem as opções da enquete.** Os emojis de opção saem do rodapé de reações (o voto já aparece no cartão); 👍 e as outras reações continuam.

Documentação: `docs/implementacao-enquetes-ios.md` (protocolo e fases) e `docs/decisoes-enquetes-fluux.md` (decisões). Testes: `PollsTests.swift`, `PollCardRulesTests.swift` e `ParserTest.m`.

## 0.0.1 (build 122) — 21/11/2026

Enviado ao TestFlight às 10:34 (PR 85, branch `fix/c34-desligamento-da-extensao`; compila no simulador; a extensão só se prova em produção).

### Corrigido
- **Extensão de notificação com folga para se desligar (C34).** Depois de entregar a última notificação, a extensão tem ~5 s até o iOS congelá-la, e o `pushExpired` gastava 1,5 s desses esperando algum push atrasado (`usleep(1500000)`). Com isso o `disconnectAll` (estado de cada conta salvo no banco) não coube para a segunda conta, e a extensão foi morta com a escrita aberta (`0xdead10cc`, 20/11 21:18:29, build 121). A espera passou para 500 ms, e a linha `isaCloud C34: disconnectAll took N ms` mede o desligamento.

## 0.0.1 (build 121) — 20/11/2026

Enviado ao TestFlight às 08:42 (PR 84, branch `fix/c33-gravacao-adiada-e-log-longo`; log longo testado no `.dev` antes do envio; o C33 só se prova em produção).

### Corrigido
- **Gravação adiada do estado não abre transação com o app congelando (C33).** `xmpp isaCloudFlushPendingPersist` (o `dispatch_after` de até 1 s do limitador de gravações, fila global utility) agora sai sem gravar quando `HelperTools isaCloudShuttingDown`, `isaCloudSuspendedFast` ou `parseQueueFrozen` estão ligados, deixando o pendente marcado: a queda da conexão já grava o estado inteiro (`isaCloudPersistStateNow`) e, depois de descongelar, o próximo `persistState` grava ou reagenda. O caminho imediato (`isaCloudPersistStateThrottled`) continua igual, porque roda no fim de uma transação já aberta. Log: `isaCloud C33: deferred state save of account N skipped`. Análise em `docs/analises-crashes.md` (C33).
- **Log longo voltou a gravar.** O `DDFileLogger` guarda numa variável `static` (uma vez por processo) se o gerenciador de arquivos implementa `shouldLockLogFile:`; o primeiro a gravar é o rawlog (`MLLogFileManager`, que implementa), então o logger longo, com o `DDLogFileManagerDefault`, recebia a chamada e lançava `unrecognized selector` a cada linha: os arquivos de `Library/logs-long` ficavam com 0 bytes desde o build 118. O `MLLongLog` passou a usar `MLLongLogFileManager`, que implementa o método (com trava, porque as duas extensões gravam na mesma pasta `appex`).

## 0.0.1 (build 120) — 19/11/2026

Enviado ao TestFlight às 17:27 (PR 83, branch `feature/espelhar-selfie`; testado no `.dev` antes do envio).

### Adicionado
- **Espelhar selfies (opção própria, ligada por padrão).** A câmera do iOS entrega a foto da frontal sem o espelho do ajuste "Espelhar câmera frontal" (EXIF orientation 6, só rotação), e não há API para o app ler esse ajuste. Por isso a opção `mirrorFrontCameraPhotos` (Ajustes → Anexos → "Espelhar selfies", padrão YES, migração no `MLXMPPManager` como a das outras chaves, C18) espelha na horizontal as fotos da câmera frontal antes do envio: `SwiftuiHelpers.swift` (`isaCloudPhotoData`, `UIImage.isaCloudMirroredHorizontally()`) e o caminho antigo `chatViewController.m` (`isaCloudMirroredIfSelfie`, alcançável pelo menu de debug `showNewChatView` desligado). O espelho vai nos pixels com orientação `.up`, não numa etiqueta EXIF. O vídeo não muda. Traduções pt-BR no override do isaCloud. Descrição em `docs/decisoes.md`, seção "Espelhar selfies".

## 0.0.1 (build 119) — 19/11/2026

Enviado ao TestFlight às 14:45 (PR 82, branch `feature/criar-figurinha-com-gif`; testado no simulador e no `.dev` antes do envio).

### Adicionado
- **Criar figurinha com GIF (atalho).** O botão "Criar" da folha de figurinhas pergunta antes, num cartão próprio (`createChoiceCard`, fora do `NavigationStack`, com fundo escurecido): "Com GIF" fecha a folha e abre o seletor de GIF com o interruptor "Figurinha" já ligado (`GifPickerView(startAsSticker:)`). "Com imagem" segue para o `StickerEditorView`, como antes. A opção "Com GIF" some quando a build não tem chave de GIPHY nem de KLIPY (`GifKeys.resolved(stored: nil) == nil`). O seletor de GIF do `ChatView` passou a ser uma folha por item (`gifPickerMode`: `.gif` do clipe, `.sticker` do atalho), de modo que o modo viaja junto com a apresentação; com uma flag separada lida só dentro da folha, a primeira abertura saía com o interruptor desligado. A abertura espera 0,4 s depois do fechamento da folha de figurinhas, para não empilhar duas folhas. O cartão próprio e o rosa (`isaCloudPink`) em "Criar" e "Cancelar" da folha existem porque o iOS 26 e o 27 pintam os botões da barra de preto e o diálogo do sistema de cinza, sem aplicar a cor do app. Traduções pt-BR "Com GIF" e "Com imagem" no override do isaCloud. Descrição em `docs/feature-enviar-gif-figurinha.md`, seção "Atalho: Criar com GIF".

## 0.0.1 (build 118) — 19/11/2026

Enviado ao TestFlight às 10:07 (PR 81, branch `fix/c32-timeouts-e-log-longo`; testado no `.dev` antes do envio). Análise do C32 em `docs/analises-crashes.md`.

### Corrigido
- **Timeouts de IQ param no início do desligamento (C32).** `xmpp isaCloudBeginShutdownAndWaitForTimeouts` liga a flag `isaCloudShuttingDown` antes do `disconnectAll` ("All accounts idle", os quatro caminhos de congelamento) e espera até 1 s pela transação de `updateIqHandlerTimeouts` que estiver em andamento. A flag é zerada ao conectar (`xmpp connect`, `MLXMPPManager connectIfNecessary`) e na volta para o primeiro plano (`signalResumption`, `applicationWillEnterForeground`).
- **Registro do C20 sem I/O no caminho do SQL (C32).** `isaCloudRecordDbAccessAfterFreeze:` só monta a linha (endereços de retorno, sem symbolicar) e a guarda em memória sob `os_unfair_lock`; uma gravação assíncrona numa fila serial de prioridade utility (`im.isacloud.c20rec`) escreve no mesmo arquivo. `isaCloudDumpDbAfterFreezeRecords` grava o que estiver pendente antes de despejar no log.
- **Limpeza de mensagens presas sai do launch (C31).** O `markStaleOutgoingMessagesAsFailedBefore:` roda 15 s depois da abertura, em segundo plano, e é reagendado por mais 15 s se o app estiver congelado.


Enviado ao TestFlight às 15:40: relatório de crash por XMPP para `reports@isacloud.im` (PR 80, branch `feature/relatorio-crash-xmpp`, testada no `.dev` em 17/11/2026), mais o registro do crash C31. Decisão de 17/11/2026 (`docs/analise-relatorio-de-crash.md`, seção 8): o XMPP vem primeiro e o Compartilhar só como plano B.

### Adicionado
- **Relatório de crash por XMPP para `reports@isacloud.im`.** Depois do "Enviar" no aviso, o `.mcrash.gz` sobe pelo HTTP Upload cifrado (XEP-0363, `MLFiletransfer uploadFile:onAccount:withEncryption:YES`) e o link `aesgcm://` vai por OMEMO no mesmo caminho do anexo da conversa (`sendMessageAndAddToHistory`). Antes de cifrar, a lista de aparelhos de `reports@` é buscada de novo (`queryOMEMODevices:withSubscribe:NO`, exposto em `MLOMEMO.h`), com espera pelas listas e chaves (`openDevicelistFetches`, `openBundleFetches`). Uma linha de texto (versão, build e data do crash) vai antes do arquivo.
- **Fila `crash-outbox/`** no App Group. O relatório é gravado nela antes de `kscrash_callCompletion` com sucesso, então o KSCrash só apaga a cópia dele depois. Nome: `crash_<epoch>_<versão>_<build>_<uuid>.mcrash.gz` (a data e a versão do crash vão no nome, porque o pipeline converte o relatório antes do último filtro). Limite de 5 arquivos e 7 dias. Na abertura seguinte, `reportPendingCrashes` reenvia o que sobrou sem perguntar de novo (o consentimento já foi dado); sem conexão, o arquivo fica na fila.
- **Filtro `KSCrashReportFilterMLCaptureMetadata`** (logo depois do aviso): guarda data, versão e build de cada relatório na ordem do pipeline.
- **Compartilhar como plano B** (`UIActivityViewController`, com cópias em pasta temporária que somem ao fechar): quando não há conta habilitada, a conta não conecta em 15 s, não há aparelho OMEMO confiável em `reports@`, o upload falha ou passa do limite de tamanho, o envio não termina em 60 s por arquivo, ou o servidor recusa o arquivo. Na abertura seguinte, o que está na fila não abre o Compartilhar sozinho.
- **Botão de depuração** "Crash e relatório real (teste do envio por XMPP)" em `CrashTestingView` (`DebugView.swift`): derruba o app com `fatalError` depois de gravar o log.
- Traduções pt-BR no override do isaCloud: aviso (título, texto, "Enviar", "Agora não"), texto da linha enviada, confirmação "Relatório enviado…" e o botão de depuração.
- **Confirmação depois do envio** agora convida a escrever no canal Guia XMPP, mencionando `@reports`, se a pessoa quiser dar mais informação sobre o ocorrido (sai o texto que mandava usar o Contato das Configurações). O alerta não aceita link, então "Guia XMPP" virou o botão "Abrir o Guia XMPP": abre o canal (da primeira conta conectada que o tem) com `reports: ` já na caixa de texto, via rascunho (`saveMessageDraft`); se já houver rascunho no canal, o `reports: ` vem na linha seguinte. Um `reports: ` sozinho não conta como rascunho (`DataLayer saveMessageDraft` guarda vazio): quem abre o canal e sai sem escrever mais nada não fica com "Rascunho: reports:" na lista; o que sobrou de teste é limpo quando o aviso aparece. O botão some se nenhuma conta conectada tiver o canal.
- **Nome legível no upload (teste):** o relatório sobe como `ios-b117-20261117-144750Z.mcrash.gz` (data e hora em UTC, marcadas com `Z`, porque quem envia está em fusos diferentes; cópia temporária com o prefixo `keepname.`, que `MLFiletransfer` respeita só nesse caso; os outros envios cifrados seguem com nome aleatório). Se o servidor de upload trocar o nome por um hash, nada muda e vale o script abaixo.
- **`scripts/crash-report-renomear.py`**: o servidor de upload troca o nome do arquivo por um hash (`zb2rh….gz`), então o nome legível (`ios-b117-20261117-1447Z-sigtrap.mcrash.gz`, também em UTC) é dado na pasta de recebidos, a partir do conteúdo; `--extrair` separa as partes e decodifica o log.
- **Log longo opcional (depuração), desligado por padrão.** Chave `IsaCloudLogLongo` no `defaultsDB` do grupo de apps (valor padrão registrado em `+[HelperTools defaultsDB]`, com o período `IsaCloudLogLongoHours`, padrão 12). Quando ligado na tela de Depuração ("Log longo"), cada processo (app e `.notificationService`) grava um segundo log em texto puro, legível por `grep`, em `Library/logs-long/{app,appex}/`: arquivos de 25 MB, rotação a cada 24 h, até 40 arquivos ou 1 GB (`MLLongLog`, `MLLongLogFormatter`). Linha: `data hora L [proc] [fila] [classe] mensagem`. Filtro: erro e aviso sempre passam; informação sai só o ruído da lista de descarte; depuração e verbose passam só se baterem na lista de manter; limite de 40 linhas por segundo por texto (`[suppressed N lines of ...]`); uma linha `LONGLOG 10s` a cada 10 s conta stanzas e gravações de transação descartadas. O rawlog não muda. Vale a partir da próxima abertura do app. Exportar em Depuração: "Compartilhar log longo" (últimas 2 a 24 h, comprimido). Desligado, nada muda.

### Mudado
- **O e-mail sai do relatório de crash.** `filterReports:onCompletion:` não abre mais o `MFMailComposeViewController` para `sysadmin@isacloud.cc`. Sai também o erro "This device is not configured to send email" e os delegates de e-mail do `MLCrashReporter` (o framework `MessageUI` não é mais importado). O `composeMail` das Configurações não mudou.
- O aviso ganhou texto mais leve ("🥺 O app fechou inesperadamente da última vez"), com os botões "Enviar" (rosa isaCloud, em negrito) e "Agora não" (cinza), sem "Compartilhar…". Para colorir os botões o aviso agora é próprio (`KSCrashReportFilterMLAlert`), no lugar do `KSCrashReportFilterAlert` do KSCrash; um alerta do sistema não deixa diminuir o tamanho do botão.

### Notas
- O envio considera "enviado" quando a mensagem sai para a conexão (`sendMessageAndAddToHistory` não nil). O app não espera o recibo do servidor para esse caminho. Verificar no `.dev` que `reports@` recebe e decifra.
- Com `allowMixedTrustInGroups` desligado, só contam aparelhos de `reports@` confiados explicitamente; caso contrário, cai no Compartilhar (a regra da seção 8.3).
- A conversa com `reports@` entra na lista pelo `addActiveBuddies` (entrada local, `kSubNotListedLocally`, igual a uma conversa com quem não é contato); o roster do servidor não é alterado.
- Pendência de decisão: a seção 8.2 da análise diz que quem fecha o app no meio recebe o aviso de novo, e a seção 2.2 diz que a fila é reenviada sem perguntar. Este build segue a 2.2.
- Não verificado: formato exato do carimbo de data no relatório do KSCrash (`yyyy-MM-dd'T'HH:mm:ss.SSSSSS'Z'`, sem data, o nome usa a hora atual) e o comportamento do `fatalError` com o depurador anexado (no `.dev` sem depurador).

## 0.0.1 (build 116) — 17/11/2026

Enviado ao TestFlight às 12:47: figurinha a partir de GIF (branch `feature/gif-como-figurinha`, testada no `.dev` em 17/11/2026) e vídeo sem tela cinza no iOS 27. Análise em `docs/feature-enviar-gif-figurinha.md`; guia para o Android em `docs/figurinha-de-gif-android.md`.

### Adicionado
- **GIF como figurinha.** Interruptor "Figurinha" (`GifPickerView.swift`, começa desligado a cada abertura, não é guardado). Ligado, o toque no GIF baixa a **menor versão animada** (`GiphyGif.stickerURL`: GIPHY `fixed_width_small`, depois `fixed_width`, nunca a `_still`; KLIPY `xs`, depois `sm`; `GiphySearch.downloadSticker`), guarda na biblioteca e envia na hora como figurinha (`isSticker`, sem compressão, `image/gif`). Se o GIF não tiver versão pequena animada, vai a versão normal, ainda GIF.
- **A biblioteca de figurinhas guarda PNG e GIF** (`Stickers.swift`). O formato vem dos bytes (`GIF8` ou assinatura PNG), nunca do nome; `index.json` ganhou `format` opcional (ausente = PNG, sem migração). `StickerImageView` anima o GIF na conversa e na grade da folha (`AnimatedGifView`).
- Traduções: "Send as sticker" (pt-BR no override).

### Corrigido
- **"Salvar figurinha" gravava qualquer arquivo como `.png`.** Agora o formato é detectado pelos bytes, e um GIF recebido continua animado.
- **Vídeo ficava cinza no visualizador até tocar na tela (iOS 27).** O `AVPlayerViewController` dentro do `TabView` paginado do visualizador do ExyteChat toca, mas a camada de vídeo não é composta no iOS 27 (no iPhone 12 Pro e no simulador a tela ficava em RGB 153 liso). No fork, com `fullscreenSingleAttachment` ligado, o anexo único é mostrado sem o `TabView` (PR 23 do fork, `80602dd`). Medido no simulador iOS 27 (antes cinza por 6 s, depois quadros variando) e no iPhone 12 Pro.

### Notas
- O cache de "em alta" passou a `<provedor>-v3.json` (as listas antigas não têm `stickerURL`).
- Builds anteriores mostram a figurinha GIF parada. Um `index.json` com `format: "gif"` lido por um build antigo perde essas entradas (não acha o `.png`).
- `StickerFormatTests.swift` está fora do alvo de testes (`Stickers.swift` não faz parte dele); os testes de `StickerLibrary` ainda não foram escritos.

## 0.0.1 (build 115) — 17/11/2026

Enviado ao TestFlight às 10:44: freio das gravações de estado na sessão retomada e medições de desempenho (branch `perf/freio-persiststate-retomada`). Análise em `docs/analise-trafego-canais.md`.

### Corrigido
- **Spinner de muitos segundos ao mandar mensagem ou foto logo depois de abrir o app.** Na sessão retomada (Stream Management), o servidor reenvia tudo o que guardou enquanto o app estava suspenso (em 17/11/2026, milhares de presenças de canais federados). Cada stanza fazia duas gravações completas do estado da conta (`realPersistState`, ~60 ms e 111 KB cada), então a fila de entrada processava ~7 stanzas/s e ficava cheia (~257) por mais de 35 s; a resposta do pedido de upload (XEP-0363) e a confirmação `<a/>` das mensagens esperavam atrás dela. O freio do build 109 (`isaCloudPersistStateThrottled`, no máximo uma gravação por segundo) só ligava com `inCatchup` não vazio, o que só acontece no catch-up por MAM. Agora liga enquanto `_catchupDone` é `NO` ou há mais de 4 stanzas na fila de parse (`xmpp.m`). As gravações forçadas (desconexão, suspensão, fim do catch-up) e o timer de 1 s continuam. No `.dev` (17/11/2026): fila esvaziando em 0,0–0,3 s, pedido de upload respondido em 45–113 ms e mensagens confirmadas em 115–502 ms. Risco: se o app morrer entre gravações, o servidor reenvia até ~1 s de stanzas (presença repetida é inofensiva, mensagem repetida é descartada pelo id).

### Adicionado
- **Medições de desempenho (`isaCloud SPIN:`).** `+[HelperTools isaCloudSpin:]` grava no log normal e em `Library/isacloud-spin.log` no grupo de apps (até 2 MB, roda para `isacloud-spin.old.log`; o `devicectl` só lê `Library`, `Documents` e `tmp`). Registra: início e fim de cada fila acumulada, resumo a cada 2 s (stanzas, tempo médio e máximo, gravações feitas e puladas, tamanho da fila), freio ligado/desligado, tempo de resposta dos IQs próprios (sempre o upload, os demais acima de 300 ms) e da confirmação do servidor para mensagens com corpo, sessão retomada, fim do catch-up, app ativo/em segundo plano e push silencioso que acordou o app. Sem conteúdo, JID ou nome de sala.
- **Depuração → Logfiles → "Medições de desempenho" → "Compartilhar medições"** (`DebugView.swift`): junta os dois arquivos num `.txt` com cabeçalho (build, aparelho, iOS) e abre a folha de compartilhar. Traduções no override pt-BR.

## 0.0.1 (build 114) — 17/11/2026

Enviado ao TestFlight às 09:34: instrumentação do C30 (branch `fix/c30-pilha-na-expiracao`). O texto do build 114 em `CHANGELOG-USERS.md` saiu antes da regra de tom (sem emoji); a regra vale a partir do 115.

### Adicionado
- **Pilha de todas as threads quando a principal trava em segundo plano (C30).** Em 17/11/2026 o app travou ~31 s ao ir para segundo plano e o iOS o matou por não soltar o background task (`runningboardd`: "Timed-out waiting for process to invalidate assertion"), sem relatório de crash. Enquanto o background task do UIKit está ativo (`addBackgroundTask`, `MonalAppDelegate.m`), `+[HelperTools isaCloudStartHangWatchdogWhile:]` roda numa fila própria (`im.isacloud.hangwatch`): a cada 10 s pede à fila principal que responda; se ela não responder em 3 s, `isaCloudRecordAllThreadStacks` suspende uma thread por vez, lê os registradores (`thread_get_state`) e percorre a cadeia de frames, grava só endereços (28 frames por thread) em `isacloud-hang.log` no grupo de apps (até 256 KB) e no `os_log`, e `isaCloudDumpHangRecords` leva as linhas ao log normal (`isaCloud C30:`) na próxima abertura. No máximo 5 despejos por execução e uma vez por background task. Os endereços são simbolizados depois, com a linha de endereços-base no fim de cada linha (como no C20). Não corrige o travamento: só mostra onde ele está.

## 0.0.1 (build 113) — 16/11/2026

Enviado ao TestFlight às 19:20: figurinhas XEP-0449 e a correção da figurinha ao vivo (já na `isaCloud`), mais a reversão do teste do C20 e o conserto do C27 (branch `fix/c25-reverter-fechamento-conexoes`, ainda sem commit).

### Corrigido
- **Fechamento das conexões do banco ao congelar removido (C25, C26).** O teste do C20 (builds 109 a 112) fechava as conexões SQLite quando o app congelava; fechar a última conexão a um banco em WAL faz o SQLite gravar o WAL inteiro e dar `fsync` segurando trava de escrita, e o iOS suspendia o app no meio, causando `0xdead10cc` (três relatórios nos builds 110 e 111). `MLSQLite.m`, `MLSQLite.h` e `HelperTools.m` voltam ao estado do build 108 (sem a correção do `enableWAL` do C23, que só existia por causa do teste); o registro de acesso ao banco depois do congelamento (build 100) continua. O `SQLite3Exception` "out of memory" do build 111 (C26) deve sumir junto. O C20 clássico segue em aberto.
- **Criar conta não derruba mais o app (C27).** Os retornos do cadastro (`requestRegForm`, `submitRegToken`, `submitRegForm` em `xmpp.m`) eram chamados numa fila de fundo, e as telas Swift de cadastro conferem o isolamento da thread principal na entrada do bloco (SIGTRAP no iOS 26.6, build 108). Agora os 6 retornos usam a fila principal, como no C22. Vale também para o cadastro de um clique.
- **Figurinha recebida com a conversa aberta ficava como imagem comum** (`ChatView.swift`). O ExyteChat só redesenha uma linha quando id, posição, status, reações ou `triggerRedraw` mudam, comparando os objetos da lista; o download terminar não muda nada disso, e o ramo "figurinha sem balão" só vale com a imagem baixada. Ao terminar o download de uma figurinha, a conversa troca a mensagem por um `ChatViewMessage` novo com `triggerRedraw` novo (`kMonalMessageFiletransferUpdateNotice`). Aprovado no `.dev` (16/11/2026). A primeira tentativa, mudar o `triggerRedraw` do mesmo objeto, não funciona pelo mesmo motivo.

### Mudado
- **Figurinhas em conformidade com a XEP-0449 (roadmap 155, lado iOS).** O envio acrescenta o `<file-sharing/>` (XEP-0447, `disposition='inline'`) com `media-type`, `size`, `dimensions` e `width`/`height`, `hash` SHA-256 em base64 e `url-data` com a URL do upload. Os metadados saem do PNG em cache (`MLFiletransfer.m`, `isaCloudFileSharingNodeForUrl:`); a consulta do tipo MIME está em `DataLayer.m` (`mimeTypeOfOutboundFiletransferMessageId:`). Só fora de OMEMO (`xmpp.m`, `sendMessage:...withLMCId:`). Corpo e OOB continuam; sem marcador `fallback` por enquanto.
- **Recebimento de figurinha sem OOB.** Mensagem com `<sticker/>` e `url-data` https em `<file-sharing/>` vira arquivo, com a URL como corpo (`MLMessageProcessor.m`). Fora de OMEMO; fonte que não é https ou de outro tipo é ignorada. Testes em `StickerFileSharingTests.swift`. Análise em `docs/analise-xep0449-conformidade.md`, seção 8.

## 0.0.1 (build 112) — 16/11/2026

Ainda não enviado ao TestFlight: branch `fix/omemo-aceitar-aparelho-conhecido`, a ser mesclada na `isaCloud`.

### Corrigido
- **Aparelho conhecido removido da lista é aceito como no Android.** O build 111 só aceitava o caso PreKeyMessage + ToFU + `allowMixedTrustInGroups`, e em 16/11/2026 ainda descartou uma mensagem genuína. Agora um aparelho conhecido (identidade gravada) marcado como removido da lista é decifrado sem exigir PreKeyMessage nem a opção de grupos. Continuam bloqueados: aparelho marcado como não confiável pela usuária ("você não confiou") e remetente com confiança explícita ativada (aparelho removido não é aceito automaticamente). Aceitar limpa a marca e pede a lista de novo. Toda aceitação e recusa grava o motivo exato no log (`MLOMEMO.m`, `decryptOmemoEnvelope:`). Análise em `docs/analise-omemo-aparelho-removido.md`; decisão em `docs/decisoes.md`. Mensagens já descartadas não são recuperadas (frente à parte).

## 0.0.1 (build 111) — 15/11/2026

Ainda não enviado ao TestFlight: branch `fix/omemo-aparelho-removido`, a ser mesclada na `isaCloud`.

### Corrigido
- **Mensagens de aparelho OMEMO removido da lista não são mais descartadas.** Um aparelho conhecido, marcado como removido da lista de dispositivos do contato, mas ainda em uso, passa a ser aceito quando é só ToFU e a mensagem é PreKeyMessage para o nosso aparelho (com `allowMixedTrustInGroups`). Ao aceitar, o app limpa a marca e pede a lista de novo. Os demais casos mostram "foi removido da lista de dispositivos" em vez de "você não confiou" (`MLOMEMO.m`, `decryptOmemoEnvelope:`). Análise em `docs/analise-omemo-aparelho-removido.md`; decisão em `docs/decisoes.md`.

## 0.0.1 (build 110) — 15/11/2026

Enviado ao TestFlight às 15:36. Branch `fix/omemo-reparo-antecipado`, mesclada na `isaCloud` (`999af8f36`). `.dev` no iPhone com este build.

### Mudado
- **Reparo de sessão OMEMO com limite.** Quando uma mensagem OMEMO falha por sessão fora de sincronia, o app tenta reparar a sessão no máximo uma vez a cada 5 minutos por aparelho do contato (`sessionRepairAttempts` em `MLOMEMO.m`). Evita KeyTransportElements em laço. O reparo antecipado (antes do fim do catch-up) ficou de fora por falta de critério seguro; ver `docs/decisoes.md`. Análise em `docs/analise-omemo-invalid-message.md`.

## 0.0.1 (build 109) — 15/11/2026

Ainda não enviado ao TestFlight: aguarda o commit e a decisão sobre o teste do C20 (que vai junto no build, ver abaixo).

### Corrigido
- **Crash no `.dev` com o teste do C20 (C23).** `-[MLSQLite enableWAL]` instalava o hook de WAL com a conexão já fechada pelo congelamento; agora instala só com a conexão aberta, sob `_isaCloudConnLock` (`MLSQLite.m`). Branch `fix/catchup-persist-c20`.

### Mudado
- **Catch-up MAM mais rápido.** Durante o catch-up, o estado da conta é salvo no máximo uma vez por segundo, com um salvamento adiado para o fim do intervalo (`isaCloudPersistStateThrottled` em `xmpp.m`), em vez de depois de cada stanza. O fim do catch-up, a desconexão (`disconnectWithStreamError:`, `closeSocket`) e o app congelado salvam sem adiar. Medição antes da correção: catch-up de 493 stanzas levou 80 s, e 67 s foram `persistState` (118 a 220 KB por gravação, cerca de 60 ms cada).
- **Teste do C20 entra neste build.** `+[MLSQLite isaCloudCloseIdleConnections]` fecha as conexões SQLite ociosas ao congelar e reabre no próximo uso (branch `teste/c20-fechar-conexoes`, trazido para esta branch sem commit próprio). Não tem chave de compilação: vai para o TestFlight junto. Logs `isaCloud C20 test:` de reabertura viraram `DDLogVerbose`; o `closed N idle database connection(s)` continua em `DDLogInfo`.

## 0.0.1 (build 108) — 12/11/2026

Enviado ao TestFlight às 15:05. PRs 70, 71 e 72 do app (ExyteChat sem mudança, `3eb0aa1`). Três mudanças de cara nova, todas testadas no `.dev` em 12/11/2026.

### Adicionado
- **Bolinhas de "digitando" na conversa 1:1** (PR 71). Enquanto o contato digita (`contact.isTyping`, o mesmo do "Digitando..." do cabeçalho, que continua), um balão com três bolinhas animadas (`TypingBubble`, em `ChatView.swift`) aparece no canto inferior esquerdo da lista, logo acima da barra de digitação. Ele fica num `betweenListAndInputViewBuilder` de altura zero, por cima da lista; grupos e canais não mostram. Enquanto ele aparece, a lista ganha 40 pt embaixo (`contentInsets`) e, se a mensagem mais nova estava à vista, rola junto (`ScrollToParams(offset:)`, instantâneo: a rolagem suave pediria mudança no fork); lendo o histórico, a lista não se mexe. Com "Reduzir movimento", as bolinhas ficam paradas; o VoiceOver lê "Digitando...". Branch `feature/digitando-bolinhas`.
- **Atalho de figurinhas na caixa de texto** (PR 72). Com o campo vazio, um ícone de figurinha rosa (`isaCloudPink`) à direita, dentro da caixa e centralizado nela, abre a folha de figurinhas (`onPickSticker`, a mesma do item "Stickers" do menu do clipe, que continua). Ele some ao digitar (o X de limpar ocupa o lugar), ao editar mensagem e com anexos na fila; a troca tem fade curto (`ChatInputBar.swift`, `stickerShortcutButton`). Com o campo vazio, a linha alinha pelo centro; com texto, pela base, para o X ficar na última linha. O ícone é desenho nosso (`Images.xcassets/StickerIcon`, SVG em modo template, 26 pt no atalho: quadrado arredondado com sorriso e o canto dobrado, porque o SF Symbols não tem figurinha) e substitui o `face.smiling` também no item do clipe. Branch `feature/atalho-figurinhas`.

### Mudado
- **Logo novo no splash e nas telas de conta** (PR 70). O splash (`Launch Screen.storyboard`) usa o logo "gordinho" do ícone (`docs/logo-isacloud-im-liquidglass-1024.png`, fundo transparente) num asset próprio, `SplashLogo`, em @1x/@2x/@3x de 140 pt com perfil sRGB: o PNG de 1024 px só em @3x não aparecia no splash do iPhone XR. "Adicionar uma conta" (`WelcomeLogIn`, antes "Boas vindas") e "Registrar" (`RegisterAccount`, que ganhou o logo ao lado do texto) usam o mesmo logo, com o texto alinhado ao topo e frases mais curtas; o título de "Registrar" ficou pequeno na barra, para a tela começar no topo como a de adicionar conta. O `AppLogo` antigo continua no topo das Configurações. Branch `feature/splash-logo-gordinho`.

## 0.0.1 (build 107) — 12/11/2026

Enviado ao TestFlight às 12:14. PR 69 do app (ExyteChat sem mudança, `3eb0aa1`).

### Mudado
- **Contatos abrem sem animação.** O botão de contatos da tela inicial apresenta a lista com `animated:NO` (`-[ActiveChatsViewController showContacts]`), sem a folha crescendo a partir do botão; fechar continua animado. Testado no `.dev` em 12/11/2026. Branch `feature/contatos-sem-animacao`.

## 0.0.1 (build 106) — 12/11/2026

Enviado ao TestFlight às 11:51. PR 68 do app (ExyteChat sem mudança, `3eb0aa1`).

### Corrigido
- **Pedidos de contato repetidos entre duas contas.** O pedido de volta (quem aceita manda `subscribed` + `subscribe`) virava pedido novo com notificação para quem tinha adicionado primeiro: em `xmpp.m`, o primeiro `if` do ramo `subscribe` também pegava `subscription=to`, e o aceite automático do Monal nunca rodava. Agora, com `to` ou `ask=subscribe`, o pedido é aceito sozinho (só `subscribed`, sem notificação). Descartar a notificação de pedido não conta mais como Recusar (antes chamava `removeContact:` e apagava o contato do roster), e Recusar (`-[MLXMPPManager rejectContactRequest:]`) só manda `unsubscribed` quando já adicionamos a pessoa. Novo selo "Aguardando aceite" na lista de contatos para quem ainda não aceitou o nosso pedido. Visto entre `poli2` (`.dev`) e `isadora@im` (produção) em 11 e 12/11/2026.

## 0.0.1 (build 105) — 11/11/2026

Enviado ao TestFlight às 20:14. PRs 66 e 67 do app (ExyteChat sem mudança, `3eb0aa1`).

### Adicionado
- **Novidades do isaCloud no topo da lista de conversas** (roadmap 170, como no Android). Depois de uma atualização, um item no `tableHeaderView` da lista mostra o que mudou nos builds desde a última abertura (instalação nova: só o build atual), com o balão 3D, selo "Novo", data, prévia e botão de arquivar com alerta de confirmação; some com filtro, conta oculta ou busca. Arquivar vale até o próximo build. A tela (SwiftUI) marca como lido, tem "Mostrar na lista de conversas" quando arquivado e link para o `CHANGELOG-USERS.md`; Configurações → Sobre → Novidades do isaCloud mostra todos os builds. O texto vem de `Monal/isaCloud-changelog.json`, gerado do `CHANGELOG-USERS.md` por `scripts/isacloud-generate-changelog-json.py` no `archive-testflight.sh` e no `isacloud-dev-device.sh` ("Próximo build" vira o `CURRENT_PROJECT_VERSION`). Estado em `UserDefaults.standard` (`IsaCloudChangelog.swift`). PR 67; análise em `docs/analise-novidades-na-lista.md`.
- **Convites de grupos e canais como solicitações pendentes** (roadmap 168, como no Android). O convite não faz mais o app entrar sozinho na sala: vira uma pendência com "Ingressar", "Recusar" e "Recusar e Bloquear", numa seção de Contatos depois dos pedidos de contato, e entra no selo do botão de contatos. Tabela própria `isacloud_pending_invites` no passo 8 da escada do isaCloud (escada do Monal intacta). Regras do recebimento (`-[MLMucProcessor isaCloudHandleInviteToRoom:...]`, roda também na NSE): ignora convites com mais de 30 dias, de bloqueados, da própria conta e de salas que estão nos favoritos; convite de quem não é contato só aparece com a opção nova **"Mostrar convites de desconhecidos"** (Privacidade, desligada por padrão); convite mediado com JID de ocupante conta como desconhecido; até 50 pendências por conta. Nome e tipo da sala vêm de um `disco#info` ao mostrar a linha. Recusar um convite mediado manda `<decline>` para a sala. PR 66. Análise em `docs/analise-solicitacoes-pendentes.md`.

### Corrigido
- **C22: convidar alguém para um canal (ou adicionar membro a um grupo) derrubava o app no iOS 27.** `promisifyMucAction` (código do Monal) rodava numa fila de fundo um bloco isolado à thread principal; agora roda na fila principal. Detalhes em `docs/analises-crashes.md`.

## 0.0.1 (build 104) — 11/11/2026

Enviado ao TestFlight às 15:20. PR 65 do app (ExyteChat sem mudança, `3eb0aa1`).

### Adicionado
- **Sair do grupo/canal mantendo na lista.** Sair nos detalhes pergunta, como no Android: "Remover da lista", "Manter na lista" ou "Cancelar". "Manter na lista" sai da sala (`leave:withBookmarksUpdate:NO keepBuddylistEntry:YES`), mantém a linha na buddylist e republica o bookmark com `autojoin="false"` (`-[MLMucProcessor leaveKeepingBookmark:]`, `keepBookmarkFetched`/`keepBookmarkPublished` em `MLPubSubProcessor`; `_keepBookmarkPending` impede que um `updateBookmarks` simultâneo retraia o item). Uma sala mantida na lista mostra "Ingressar" e "Remover da lista" nos detalhes; remover retrai o bookmark explicitamente (`removeKeptMuc:`), já que o `updateBookmarks` nunca retrai itens com `autojoin=false`. Um bookmark com `autojoin=false` desconhecido (outro aparelho, reinstalação) entra na lista sem join (disco com `withJoin:NO`). Branch `feature/sair-mantendo-na-lista`.
- **Estado de participação na lista de contatos.** Selos à direita, com os textos e as cores do Android: canal "Participante" (rosa) ou "Ingressar" (cinza), grupo de que a pessoa saiu "Não participando" (cinza); "Arquivado" passa a cinza. O endereço do canal fica em uma linha, cortado no meio.

### Corrigido
- **Contatos:** grupos e canais aparecem mesmo sem participar (o filtro de assinatura escondia salas fora de `muc_favorites`).
- **Contatos:** a ordem do mesmo contato ou sala em várias contas é estável; a conta desempata (antes alternava a cada atualização, porque a lista vem de um `Set`).

## 0.0.1 (build 103) — 11/11/2026

Enviado ao TestFlight às 10:20. PR 64 do app (ExyteChat sem mudança, `3eb0aa1`).

### Mudado
- **GIF enviado na maior versão de até 2 MB.** Antes ia sempre a maior (GIPHY `original`, até ~10 MB; KLIPY `hd`, até ~20 MB). Agora vale a primeira versão de até 2 MB pelo tamanho que a API informa (GIPHY: `original`, `downsized_large`, `downsized_medium`, `downsized`, `fixed_width`; KLIPY: `hd`, `md`, `sm`, `xs`); se nenhuma couber, vai a menor. Continua `.gif`. As listas de "em alta" salvas antes são ignoradas (arquivo `<provedor>-v2.json`).

## 0.0.1 (build 102) — 11/11/2026

Enviado ao TestFlight às 09:24. Hotfix do build 101 (ExyteChat sem mudança, `3eb0aa1`).

(O KLIPY e o cache da busca de GIF, PR 62, já estavam neste build; só a seção do changelog ficou para trás.)

### Adicionado
- **KLIPY como segundo provedor de GIF.** O GIPHY continua o padrão; o KLIPY aparece como opção quando o build tem a chave. Troca pelo menu da própria busca de GIFs ou em Anexos → GIFs (preferência `gifProvider`: `giphy` ou `klipy`, migrada em `MLXMPPManager` com padrão `giphy`). A chave vem de `isaCloud/local/klipy-api-key.txt` pelos scripts `archive-testflight.sh` e `isacloud-dev-device.sh`, que passam `KLIPY_API_KEY` ao build (`KlipyAPIKey` no `Monal-Info.plist`). Sem chave, a opção não aparece. Anúncios do KLIPY desligados no Partner Panel. Análise em `docs/analise-gif-klipy.md`. Branch `feature/gif-klipy`.
- **Cache da busca de GIF.** As duas chaves têm limite de 100 chamadas por hora. Cache HTTP próprio (`GifNetwork`, 100 MB em `Caches/gif-http-cache`) que segue os cabeçalhos dos servidores (API do KLIPY 6 h, prévias 1 a 7 dias), e o "em alta" de cada provedor salvo em `Caches/gif-trending` (página de 50, 6 h no KLIPY e 1 h no GIPHY, embaralhado a cada abertura). Logs com o prefixo `GIF cache:` para avaliar no `.dev`. A rolagem para em 3 páginas (`GifSearch.maxPages`). Validado no `.dev` em 10/11/2026: o KLIPY fez 6 chamadas em cerca de 16 aberturas e o GIPHY 1 em 6.

### Corrigido
- **App morto em segundo plano ao perder o sinal (C21, `0xdead10cc`).** Sem rede, a escrita do último ack ficava esperando para sempre o `nw_connection_send`; `-[MLStream close]` não cancelava a conexão e `cleanupSendQueue` esperava a escrita sem prazo, então o `disconnectAll` da tarefa de segundo plano nunca terminava e o app era suspenso com a trava de processo (crashes de 08/11, iPhone12,8, e 10/11, iPhone13,3, no elevador). Agora `-[MLOutputStream close]` cancela a conexão à força quando há escrita pendente, e a espera da escrita tem prazo de 15 s (depois disso cancela a conexão e segue). Branch `fix/c21-escrita-sem-prazo`. Detalhes em `docs/analises-crashes.md` (C21).

### Técnico
- **Registro do C20 liga mais cedo.** Passa a ligar no `kMonalWillBeFreezed` (`+[HelperTools isaCloudArmDbAccessRecording]`) em vez de só depois do `flushLogs` da suspensão, e desliga ao descongelar (`isaCloudDisarmDbAccessRecording`), inclusive quando o app volta sem ter sido suspenso. Segunda ocorrência do C20 (10/11 22:48) em `docs/analises-crashes.md`.
- **dSYM guardado a cada build** (`scripts/archive-testflight.sh`) em `~/Library/Developer/Xcode/Archives/isacloud-dsyms/build-N/`, para symbolicar os endereços das linhas `isaCloud C20:`.

## 0.0.1 (build 101) — 10/11/2026

Enviado ao TestFlight às 09:29. Hotfix do build 100 (ExyteChat sem mudança, `3eb0aa1`).

### Corrigido
- **App morto em segundo plano pelo próprio registro do C20 (`0xdead10cc`).** O registro de acesso ao banco com o app congelado montava a pilha com `callStackSymbols`, que symbolica (lento) e rodava dentro de transações do banco; o iOS suspendia o app com a trava na mão (crash de 10/11 08:56, iPhone14,7). Agora grava só os endereços de retorno e os endereços de carga do `monalxmpp` e do app, para symbolicar depois com `atos`. As duas fontes vistas no crash deixam de tocar no banco com o app congelado: `+[MLFiletransfer storeState]` (download em segundo plano terminando) grava o estado ao descongelar, e `updateAccountAvatar` da lista de conversas se atualiza ao descongelar. Branch `fix/c20-registro-sem-simbolos`. Detalhes em `docs/analises-crashes.md` (C20).

## 0.0.1 (build 100) — 09/11/2026

Enviado ao TestFlight às 17:15. PRs 56, 57, 58, 59 e 60 do app (ExyteChat sem mudança, `3eb0aa1`).

### Adicionado
- **Arquivamento duradouro de conversas, como no Android** (PR 1 do roadmap 134). Arquivar (swipe "Arquivar" ou o menu do Mac) passa a gravar `buddylist.archived` (migração 7 da escada do isaCloud, com `archived_updated` e `archived_pending` para a futura sincronização pelo PEP) em vez de apagar `activechats`. Por isso não marca mais as mensagens como lidas e a conversa fixada continua fixada. A lista de conversas, o badge, o contador por conversa e as não lidas ignoram as arquivadas. Grupo/canal arquivado fica totalmente mudo (nem a @ notifica, nem reações), continua na sala e não volta com mensagem nova nem ao entrar na sala; só volta pelo "Desarquivar" nos detalhes. Conversa 1:1 arquivada volta ao receber, abrir ou enviar (`addActiveBuddies`). Rótulo "Arquivado" com ícone na lista de Contatos, abaixo da conta; nos detalhes, a linha "Arquivado", o botão "Desarquivar" e as notificações mostradas como desativadas enquanto arquivado (o ajuste próprio volta ao desarquivar). Arquivar também apaga as notificações entregues da conversa. Conversas arquivadas antes desta versão voltam do jeito antigo e precisam ser arquivadas de novo uma vez. Testado pela Isadora no `.dev`. Decisões em `docs/decisoes-sincronizacao-arquivados.md`.
- **Olho para esconder as conversas de uma conta.** Na tela de contas (Configurações), cada conta ativa ganha um olho cinza antes da bolinha de status; tocar alterna entre visível (`eye`) e oculta (`eye.slash`). A lista de conversas, com ou sem os chips, mostra só as conversas das contas visíveis: a regra entra em `contactPassesChatListFilter` (vale também para mensagem nova) e, com conta oculta, a lista vazia diz "Nenhuma conversa nas contas visíveis". O estado fica só em memória de propósito (`+[ActiveChatsViewController setChatListAccount:hidden:]`): ao reabrir o app, todas voltam visíveis. Contador de não lidas, notificações e busca não mudam. A bolinha verde e o alerta laranja de reconexão ficaram menores (20 pt e símbolo 15), sem esticar. Branch `feature/olho-visibilidade-contas`; testado pela Isadora no `.dev`.
- **Busca por nomes mostra a conta de cada resultado.** Com mais de uma conta ativa, os resultados da aba "Nomes" da busca da tela inicial ganham a linha da conta (ícone + JID), como a aba "Mensagens" e a lista de Contatos; antes, o mesmo canal em duas contas aparecia duas vezes igual.
- **Merge do Monal/develop (24 commits, `8e30e1696`)**, branch `merge/monal-develop-2026-11`. Entram: correção de crash no catchup do MAM; bookmarks2 com o nome da sala (`name`); regra nova de identidade OMEMO (chave diferente para um aparelho já conhecido é recusada e o chat mostra um aviso, traduzido sem a palavra "ataque"); leitura de arquivos escolhidos no app Arquivos (acesso security-scoped); backscroll do MAM na versão do Monal (`markReachedMamArchiveTop` no `MLIQProcessor`); template do banco em 7.013 (igual ao piso da escada do isaCloud); flags novas de Swift. A compressão de mídia do Monal ficou de fora (fica a nossa). Nada do isaCloud foi desfeito. Testado pela Isadora no `.dev` (reconexões e modo avião).

### Corrigido
- **Crash ao voltar a conexão (C16, quarta ocorrência).** Ao desligar o modo avião com o app aberto, o evento de abertura da conexão que acabara de ser fechada podia rodar o bloco de login da conexão nova, ainda abrindo, e a asserção `Stream must be open` em `-[MLStream tlsVersion]` derrubava o app. O bloco do `NSStreamEventOpenCompleted` em `xmpp.m` agora só segue se o evento for do stream atual e ele estiver aberto; os outros são ignorados e o bloco espera o evento verdadeiro. Branch `fix/c16-open-completed-conexao-antiga`. Detalhes em `docs/analises-crashes.md` (C16).
- **Checagem de FTS5 com alarme falso em build para qualquer simulador.** `scripts/isacloud-check-fts5.sh` exigia exatamente uma ocorrência de `ENABLE_FTS5`, mas um binário com duas arquiteturas (x86_64 e arm64) tem duas; agora aceita uma ou mais.

### Técnico
- **Registro C20 de acesso ao banco depois do congelamento, e limpeza automática pausada com o app suspenso.** `MLSQLite` (`prepareQuery`, ponto comum de todo SQL, BEGIN incluído) grava em `isacloud-db-after-freeze.log` (grupo de apps), sem passar pelo log suspenso, até 30 linhas por suspensão e 64 KB: data, processo, fila, 80 caracteres do SQL (sem argumentos) e 12 frames. `signalResumption` e a inicialização despejam as linhas no log normal como `isaCloud C20:`. A flag `isaCloudSuspendedFast` não usa trava. A thread `im.monal.timeouts` não apaga mensagens por intervalo enquanto o app está congelado. Ver `docs/analises-crashes.md` (C20).

## 0.0.1 (build 99) — 09/11/2026

Enviado ao TestFlight às 12:51. PRs 53, 54 e 55 do app e PR 22 do fork do ExyteChat (`3eb0aa1`).

### Adicionado
- **Tamanho do arquivo nas fotos, vídeos e áudios da conversa.** Pílula no canto inferior esquerdo de fotos e vídeos (também no álbum), escondida durante o upload, e "0:42 · 120 KB" no balão de áudio, também depois de baixados ou enviados (`Attachment.size` e `Recording.size` no fork; `MLFiletransferInfo.size` no app). GIFs e figurinhas ficam sem (no GIF a pílula tapava a legenda). Análise em `docs/analise-tamanho-de-midias.md`; roadmap 162.
- **Fileira de reações do menu com os 6 últimos emojis usados (LRU).** Começa por ❤️ 👍 👎 😂 😨 🥲; adicionar uma reação move o emoji para o início (remover não muda a lista); o botão de outro emoji continua no fim; reações já postas que saíram da lista vão para o fim da fileira. Lista local ao aparelho, nas preferências (`RecentReactions.swift`, sem `@defaultsDB`); roadmap 163.
- **Compressão de vídeos da galeria (480p).** Vídeo escolhido na galeria acima de 512 KB vai em MP4 H.264 + AAC 480p (`AVAssetExportPreset640x480`), sem a localização (filtro de compartilhamento). Opção "Compressão de vídeos" em Anexos (Original ou 480p, padrão 480p). Sem duração máxima fixa: vale o limite de upload da conta (XEP-0363 `max-file-size`, lido do formulário do disco no Prosody e no ejabberd e guardado no estado da conexão). Vídeo da galeria que não cabe pela estimativa (480 kB/s em 480p) não é anexado, com alerta "Este vídeo passa do limite de X MiB do servidor". Antes de subir qualquer arquivo, o tamanho real é comparado com o limite (cobre o modo Original e um 480p maior que a estimativa). Recusa do servidor por tamanho (`not-acceptable`/"too large") mostra o limite em vez de "tente de novo". Vídeo gravado pela câmera também é convertido, e a gravação para sozinha no tempo que cabe no limite (`videoMaximumDuration`). Vídeo compartilhado de outro app é conferido pelo tamanho do arquivo antes de subir. A conversão só roda com o app aberto. Análise em `docs/analise-comprimir-videos.md`; roadmap 161. Em Anexos, os seletores de fotos e vídeo ficam na linha de baixo do título, e o padrão de fotos numa instalação nova passa a ser "Sempre". Testado no `.dev` (galeria, câmera curta, compartilhar); a parada automática da câmera ficou para depois.

## 0.0.1 (build 98) — 07/11/2026

Enviado ao TestFlight às 08:25. Branch `fix/primeiro-plano-apos-segundo-plano`.

### Técnico
- **Documentação de build e branches** (`docs/build-e-branches.md`): como criar branches de feature e de correção, inclusive em worktree separada (o que copiar do checkout principal: `Monal/Pods`, `rust/LibMonalRustSwiftBridge`, `rust/target`, chave do Giphy), e os problemas de build conhecidos (Rust, `Package.resolved`, SQLite/FTS5, `pod install`, assinatura).

### Correções
- **Contas não ficam mais congeladas ao abrir o app depois de uma noite em segundo plano (C19).** O primeiro primeiro plano de um processo que já vivia em segundo plano era tratado como abertura a frio (`SceneDelegate.sceneWillEnterForeground`): só as flags mudavam, sem descongelar nem reconectar, e as contas ficaram ~96 s paradas até a Isadora encerrar o app (07/11/2026, produção, build 96). Agora o atalho de abertura a frio só vale se o processo nunca foi congelado (`MonalAppDelegate.isaCloudWasFrozen`, `SwiftuiHelpers.swift`); depois disso a abertura segue o caminho normal de volta ao primeiro plano. Análise em `docs/analises-crashes.md`.

## 0.0.1 (build 97) — 06/11/2026

Enviado ao TestFlight às 14:20. Merge do PR 50 (`feature/encaminhar-busca-sem-x`).

### Melhorias
- **Caixa de escrever com UITextView: 6 linhas e rolagem até o cursor** (`ChatTextInput.swift` novo, `ChatInputBar.swift`, `ChatView.swift`): o campo cresce até 6 linhas e depois rola, mantendo o cursor visível enquanto a pessoa digita. Antes, com `TextField(axis: .vertical)` e `lineLimit(1...8)`, o cursor e a linha digitada podiam sumir da área visível. Placeholder próprio (`UILabel`) e `accessibilityValue` igual ao placeholder quando vazio e ao texto quando não. Texto de fora (limpar, enviar, editar, menção) não mexe no cursor quando veio da digitação; ditado e acentos não são interrompidos. Testes de UI (`ChatInputBaselineTests`) não rodados nos simuladores.

### Correções
- **Encaminhar: ao marcar um contato com a busca aberta, a busca sai do foco e o botão Encaminhar aparece sem precisar tocar no X; o texto da busca continua filtrando** (`MessageForwardPicker.swift`, `isSearching` no `.searchable`). Testado no isaCloud.dev (iPhone).
- **OMEMO: contato que ainda não aceitou não mostra mais o alerta "No OMEMO keys found"** (`ChatView.swift`): sem alerta e sem busca de chaves para contato pendente (a busca reenviaria a solicitação). Uma linha discreta acima da caixa diz que a criptografia começa quando o contato aceitar ou as chaves chegarem. Ao enviar para contato pendente (texto, foto, arquivo, figurinha, áudio, localização ou encaminhamento), um alerta pergunta "Enviar sem criptografia só desta vez" ou "Cancelar"; cancelar mantém o texto e os anexos na caixa. O aviso roda antes de gravar a mensagem no histórico. Motivo: sem chaves, o envio criptografado saía com o corpo "[This message is OMEMO encrypted]" e sem conteúdo. Decisão em `docs/decisoes.md`.

## 0.0.1 (build 96) — 06/11/2026

Enviado ao TestFlight às 12:48. PRs 46 (`feature/citacao-com-miniatura`) e 47 (`fix/c17-wakeup-deadlock`); fork ExyteChat PR 21 (`7d3292b`).

### Novidades
- **Citação de foto, GIF e figurinha com miniatura** (roadmap 157, PR 46): ao responder a uma dessas mídias, a citação mostra uma miniatura (200 × 80 pt, gerada em 240 px, com cache) abaixo do autor e do rótulo, se a mídia já estiver no aparelho. Entre clientes isaCloud a resposta leva `<isacloud-quote xmlns='urn:isacloud:quote:0' id='…'/>` com o ID da citada (`stanza-id` em grupo, ID do stanza em 1:1); o corpo não muda, então os outros clientes continuam vendo o rótulo. ID guardado em `isacloud_quote_id` (migração 6 de `+migrateISACloudDB:`, idempotente). A mensagem pendente recalcula a miniatura quando o envio termina. Depende do PR 21 do fork ExyteChat (`Message.quotePreview`, `MessageTextView.quoteView`). Guia para o Android em `docs/citacao-com-miniatura-android.md`; decisão em `docs/decisoes.md`.

### Correções
- **O app não é mais morto em segundo plano ao receber um push enquanto o timer de um wakeup anterior termina (C17, PR 47).** O timer, rodando no fallback de fundo de `runOnMainQueue:withTimeout:`, segurava `@synchronized(self)` enquanto esperava a principal no `scheduleBackgroundTask`, e a principal esperava o mesmo lock num push novo (`0x8BADF00D`, build 95). Agora o lock só decide o estado; sincronizar erros, desconectar e congelar ficam fora dele, com uma reconferência no lock logo antes de desligar (para não congelar contas que um push novo ou a volta para a frente acabaram de reconectar), e o `scheduleBackgroundTask` é assíncrono nesse ponto (`MonalAppDelegate.m`). Análise e revisão em `docs/analises-crashes.md`.

## 0.0.1 (build 95) — 05/11/2026

Enviado ao TestFlight às 13:35. PR 45 (`fix/c16-bloco-tls-stream-em-erro`).

### Técnico
- **"Limpar outros aparelhos OMEMO…" na Depuração** (Extra Settings, roadmap 105): um botão por conta conectada, com a contagem de aparelhos próprios, tira da lista OMEMO todos os aparelhos da conta menos o atual e publica a lista nova; os que estão em uso voltam sozinhos ao conectar. Mesma ideia do "Clear devices" do Conversations (`wipeOtherPepDevices`). Métodos novos `isaCloudClearOtherOwnDevices` e `isaCloudOwnDeviceCount` em `MLOMEMO.m`, sem mudar métodos do Monal; textos no `Localizable.strings` do isaCloud. Testado no simulador iOS 27 (poli2: 17 → 1; o aparelho do iOS 18.6 voltou sozinho em ~40 s). Decisão em `docs/decisoes.md`.

### Melhorias
- **Conexão mais rápida na abertura e na volta da rede (roadmap 156):** a conta que ainda está logando só é reconectada quando a rede muda de verdade, pela assinatura do caminho em `isaCloudPathSignature()` (status, Wi-Fi/celular/cabo, rede cara ou limitada, IPv4/IPv6). Antes, os avisos de rede repetidos do iOS e o primeiro aviso depois da abertura derrubavam logins que estavam andando, e a abertura a frio no iPhone chegou a ~22 s (`isacloud.im`) e ~31 s (`autozona.cc`). A pausa de 5 s (`ISACLOUD_NETWORK_RECONNECT_COOLDOWN`) saiu, porque passou a segurar só mudanças reais: a troca de celular para Wi-Fi ficava presa até o prazo de 12 s do login. Medido no `.dev`: abertura a frio de 0,7 s e 3,2 s, e contas prontas em 0,55 a 2,3 s quando a rede volta. Só `MLXMPPManager.m`, dentro da trava `ISACLOUD_RECONNECT_UNBOUND_ON_NETWORK_CHANGE`. Decisão em `docs/decisoes.md`.

### Correções
- **O app não cai mais quando a conexão cai entre a abertura do socket e o login (C16, terceira ocorrência).** O crash `Stream must be open` em `-[MLStream tlsVersion]` voltou no build 92 (05/11/2026 10:38, iPhone14,7, iOS 27.2) por outro caminho. O `NSStreamEventOpenCompleted` deixa o bloco do login com TLS (`_blockToCallOnTCPOpen`) esperando na fila de recebimento e, quando ele roda, o stream já está em erro. A guarda de 04/11, no começo de `handleFeaturesBeforeAuth`, não chega até ali. Agora o próprio bloco e o ramo do desafio SASL2 (`processInput`), que também lê o channel binding, ignoram o stream nunca aberto ou já fechado/em erro, com um aviso no log, e a reconexão segue. "Abrindo" continua passando, para não voltar a espera de 12 s na abertura a frio. Channel binding e proteção contra MITM sem mudança (`xmpp.m`). Registrado no C16 em `docs/analises-crashes.md`.

## 0.0.1 (build 94) — 05/11/2026

Enviado ao TestFlight às 10:56. PR 44 (`feature/linha-lido-ate-aqui`).

### Novidades
- **Linha "Lido até este ponto"** (roadmap 153, PR 44): quando um grupo ou canal abre na primeira não lida, uma linha cinza clara com "Lido até este ponto" aparece logo acima dela e fica enquanto o chat estiver aberto. Não aparece com mais de 200 não lidas (o chat abre em outro ponto; uma segunda consulta sem limite confirma a primeira não lida verdadeira, ~0,3 ms). O segundo scroll do salto deixa 220 pt de folga acima da mensagem, para a linha caber na tela mesmo quando a não lida é uma foto; os scrolls e os tempos do salto continuam os mesmos. Só `ChatView.swift` e o `Localizable.strings` do isaCloud, sem mudar o fork do ExyteChat nem o banco. Documentação em `docs/feature-marcacao-leitura.md`; decisão em `docs/decisoes.md`.

## 0.0.1 (build 93) — 05/11/2026

Enviado ao TestFlight às 10:09. PRs 42 (`feature/canal-escolher-conta`) e 43 (`feature/compartilhar-pela-sugestao`).

### Melhorias
- **Canais públicos com várias contas** (roadmap 151, PR 42): a lista junta os canais dos servidores de todas as contas conectadas (antes só os da conta mais antiga); com mais de uma conta, tocar num canal abre uma folha com o nome do canal e o menu suspenso "Ingressar com…" (só as contas que ainda não estão no canal, as do servidor do canal primeiro); a linha mostra, uma por linha, quais contas já estão no canal. Só `PublicChannelsView.swift`. Análise em `docs/analise-ingressar-canal-escolhendo-conta.md`.
- **Compartilhar tocando no contato sugerido pelo iOS** (roadmap 152, PR 43): quando o compartilhamento vem de um contato da fileira de sugestões da folha do iOS, a extensão abre a lista já filtrada por aquele endereço, uma linha por conta em que ele existe, com a conta da sugestão marcada; "Mostrar todos" (ou a busca) volta para a lista inteira, rolada até a linha marcada. Se o contato não está na lista ou não dá para escrever nele, abre a lista inteira sem nada marcado. Só `SharePickerView.swift` e `ShareSheet.strings` (decisão em `docs/decisoes.md`, análise em `docs/analise-compartilhar-pela-sugestao.md`).

## 0.0.1 (build 92) — 04/11/2026

Enviado ao TestFlight às 20:41. PR 41 (`feature/conexao-rapida`).

### Melhorias
- **Spinner só quando o app não consegue conectar:** o indicador da lista de conversas aparece só quando alguma conta fica mais de 5 s sem conectar com o app em primeiro plano. Catchup, processamento de mensagens e transferências de arquivo não acendem mais o spinner (têm indicadores próprios). O rótulo de acessibilidade passa a ser "Conectando...". Trava `ISACLOUD_SYNC_INDICATOR_ONLY_WHEN_CONNECTING` em `MonalAppDelegate.m` e `ActiveChatsViewController.m` (decisão em `docs/decisoes.md`).
- **Rodapé da tela de abertura com o nome isaCloud:** "Copyright © 2026 isaCloud. Todos os direitos reservados." no `Launch Screen.storyboard`, em português fixo (a tela de abertura não passa pelo Localizable; decisão em `docs/decisoes.md`).

### Técnico
- **Tempo de conexão por conta:** cada tentativa de conexão grava uma linha em `connects-*.jsonl` (DNS, socket, TLS, login, bind, catchup e ocioso, em ms). Só medição, sem mudança de comportamento; a gravação usa fila serial, para duas contas terminando juntas não corromperem uma linha (`MLConnectTiming`, `docs/decisoes.md`).

### Correções
- **Login antecipado na abertura a frio:** a guarda do C16 em `handleFeaturesBeforeAuth` descartava também o stream em "abrindo", e toda abertura com recursos guardados esperava os 12 s do prazo de login. Agora só descarta o stream não aberto, fechado ou em erro (`docs/analises-crashes.md`, C16).
- **Reconexão quando a rede volta:** as contas ainda não vinculadas reconectam na hora (`reconnect:0`) quando a rede volta ou muda, em vez de receber um ping que o `xmpp.m` ignora antes do bind. Antes, a tentativa começada sem rede só destravava no prazo de login de 12 s (~15 s depois de sair do modo avião). Contas já conectadas continuam com o ping. Depois de uma reconexão pela rede, os avisos seguintes de mudança de rede respeitam uma pausa de 5 s por conta (`ISACLOUD_NETWORK_RECONNECT_COOLDOWN`), senão uma conta lenta como a do `autozona.cc` era derrubada a cada aviso e não terminava o login. Trava `ISACLOUD_RECONNECT_UNBOUND_ON_NETWORK_CHANGE` em `MLXMPPManager.m` (decisão em `docs/decisoes.md`).

## 0.0.1 (build 91) — 04/11/2026

### Alterado
- **Busca de GIF:** mais GIFs carregam ao rolar a lista, e os "em alta" (trending) mudam a cada vez que a busca é aberta (`GiphySearch.swift`, `GifPickerView.swift`; testes em `GiphySearchTests.swift`). Mesclado da branch `feature/gif-paginacao-variedade` (commits `3a692d86f` e `f9baf20d5`).

### Documentação
- Roadmap: abrir na primeira não lida (136) e preview de link de altura fixa (137) aprovados pela Isadora; dados do salvamento de estado (131) colhidos e analisados em `docs/analise-salvamento-do-estado.md`.
- Figurinhas: a conformidade com a XEP-0449 (`<file-sharing/>` junto com `<sticker/>`) está registrada como pendente em `docs/decisoes.md` e `docs/analise-figurinhas.md`, sem implementação.

## 0.0.1 (build 90) — 04/11/2026

### Adicionado
- **Compressão de fotos no envio.** Em Anexos, "Compressão de fotos" tem três modos: Nunca (envia a original, intacta), Apenas grandes (padrão; reduz fotos acima de 2 MB ou com orientação gravada nos metadados) e Sempre. A foto reduzida tem no máximo 1920 px no lado mais longo, sai em JPEG no nível do slider de qualidade, e GIF nunca é reduzido. A redução vale também para o envio pela folha de compartilhar (feito na outbox do app principal) e para o encaminhar (uma redução por encaminhamento, para todos os destinos). Enquanto prepara, a barra mostra "Preparando foto…" ou "Preparando foto N de M…". Análise em `docs/analise-comprimir-imagens.md`. Testes unitários em `HelperToolsTest.swift` (`ImageCompressionTests`).
- Log de cada foto: antes e depois (tamanho e pixels), o modo e a orientação aplicada, e a limpeza das cópias temporárias da outbox depois do envio.

### Alterado
- **Orientação normalizada na redução.** Toda foto reduzida sai com a orientação real aplicada aos pixels e sem a tag EXIF de rotação (antes, o iOS gravava a foto deitada com a tag, e alguns apps mostravam de lado). No modo Nunca, a original vai intacta.
- Preferência antiga "Enviar imagens originais" migrada para o novo seletor (ligada vira Nunca; desligada vira Apenas grandes).

### Corrigido
- Nada nesta versão além da compressão acima.

### Pendente
- Cor P3: a redução converte para RGB genérico, e fotos em Display P3 podem perder cor (roadmap 148).
- Android: a leitura da rotação (`FileBackend.getRotation`) ignora os valores 2, 4, 5 e 7 da tag EXIF. Fica com outro agente.

## 0.0.1 (build 89) — 04/11/2026 (enviado ao TestFlight às 10:43)

### Adicionado
- **Tocar numa figurinha na conversa abre o visualizador de mídia.** `GifMessageBubble` ganhou `onSelect` (só a figurinha o usa; o GIF continua reiniciando) e o `messageBuilder` passa `params.showAttachmentClosure`.

### Alterado
- **Visualizador de imagens mostra só a foto tocada**, sem contador nem miniaturas, com X e compartilhar fixos em círculos translúcidos e o toque na foto sem efeito. Opção nova do fork (`fullscreenSingleAttachment`, desligada por padrão; mudança nº 21 do fork, PR 20, `e168ed8`). Análise em `docs/feature-visualizador-mostra-foto-unica.md`. Figurinha e GIF não abriam esse visualizador (agora só a figurinha abre).
- **Folha de figurinhas:** "Cancelar" à esquerda e "Criar" (ícone de carinha e texto, na cor primária) à direita, no lugar do "+". O recorte livre foi feito e descartado no mesmo dia (04/11/2026): o recorte volta a ser sempre quadrado e o seletor Quadrado/Retângulo saiu (strings "Square", "Rectangle" e "Shape" removidas; entrou "Create").

### Corrigido
- **Quando o envio de um arquivo falha, o app avisa.** Se o upload de uma figurinha, foto, vídeo, áudio ou documento falhava (conexão caindo, como numa garagem ou elevador), nada aparecia: o erro só ia para o log, e como o balão só nasce depois do upload, a mensagem sumia sem "!" nem "Reenviar". Agora a cápsula acima da caixa de texto mostra, por 4 s, "Não foi possível enviar 😞 Tente de novo!", em vermelho (`uploadAndSendFile` no `ChatView.swift`, `showNotice(isError:)`). O "Enviando…" também passou a ser um contador: com dois uploads ao mesmo tempo, o primeiro a terminar não apaga mais o aviso do outro (`ChatInputModel.beginUpload/endUpload`). Alternativa mais completa, deixada para depois: criar o balão antes do upload, com spinner e "Reenviar" se falhar. Falta provocar a falha real num aparelho.
- **O app não cai mais quando a conexão de uma conta cai bem na hora do login.** O iOS derruba as conexões quando congela o app em segundo plano. Ao descongelar, a fila ainda processava os recursos de login (SASL2) de uma conexão já em erro, e a escolha do channel binding consultava o TLS desse stream, disparando a asserção `Stream must be open` em `-[MLStream tlsVersion]` (relatório de usuário, build 88, 03/11/2026 22:30). Agora `handleFeaturesBeforeAuth:withForceSasl2:` ignora os recursos quando o stream não está mais aberto, e a reconexão normal segue. A lógica de channel binding e de proteção contra MITM não mudou (`xmpp.m`). Registrado como C16 em `docs/analises-crashes.md`.

## 0.0.1 (build 88) — 03/11/2026 (enviado ao TestFlight às 16:57)

### Adicionado
- **Figurinhas.** Novo item "Figurinhas" no clipe abre uma folha com "Favoritas" e "Todas" e um botão para criar. Para criar: o seletor de fotos abre direto; escolher uma foto, recortar em quadrado ou retângulo, remover o fundo (Vision, no aparelho) e escrever textos com contorno, inclusive fora da foto, sobre a margem transparente. A figurinha é salva num PNG 512×512 numa biblioteca local; o toque longo favorita ou exclui. Tocar na figurinha envia na hora: ela vai como uma imagem pelo upload, com o marcador XEP-0449 (`<sticker xmlns='urn:xmpp:stickers:0'/>`). No isaCloud ela aparece sem balão, com 128 pt e o nome de quem mandou acima nos grupos; os outros apps (Conversations, Monal) veem uma imagem comum. O toque longo numa figurinha recebida oferece "Salvar figurinha", que confirma com um aviso passageiro "Figurinha salva" acima da caixa de texto, no lugar do "Enviando…" (sem janela para fechar). Migração 5 da escada do isaCloud (`message_history.isacloud_sticker`). Testado nos simuladores iOS 18.6 e 27 (inclusive a figurinha chegando pelo histórico no outro simulador); a remoção de fundo não funciona no simulador, mas funcionou no iPhone. Guia para o Android em `docs/ferramenta-de-figurinhas.md`. Análise em `docs/analise-figurinhas.md`.

### Alterado
- **O menu da mensagem abre em 0,4 s no total, contando do toque até o menu aberto.** Antes eram cerca de 250 ms. O toque longo continua em 0,15 s e a animação do menu passou de 0,1 s para 0,25 s (`.messageMenuAnimationDuration` no `ChatView.swift`, sem mudar o fork). GIFs e figurinhas usavam 0,1 s de toque longo e agora usam os mesmos 0,15 s das outras mensagens.

### Corrigido
- **Compartilhar com o isaCloud não apaga mais as chaves OMEMO nem o estado das contas.** A extensão de compartilhar não tinha o grupo de keychain do app (`keychain-access-groups`). Por isso lia um "device id" diferente do do app, e a cada vez que um dos dois abria depois do outro, a verificação do Monal ("Device id has changed") apagava todas as chaves OMEMO (`signalIdentity`, sessões, pre-keys) e invalidava o estado das contas. Isso explica: identidade OMEMO nova a cada abertura ("Novo dispositivo OMEMO detectado" para os contatos), reconexão completa e upload lento depois de compartilhar, e o crash na abertura de 03/11/2026 16:38 (SIGSEGV gerando chaves novas em `createLocalIdentiyKeyPairIfNeeded`). Afetava também a produção. Agora a extensão usa o mesmo grupo do app e da extensão de notificação (`Monal/shareSheet.entitlements` e `isaCloud/dev-entitlements/shareSheet.entitlements`).
- **"Reenviar" reenvia direto, sem perguntar.** Antes abria a pergunta "Tentar enviar mensagem novamente?" numa folha de ações que, no iOS 26 ou mais novo, aparecia cortada numa linha na barra de navegação, sem dar para ler nem tocar (`ChatView.swift`, caso `.resend`). Testado no simulador do iOS 27.
- **"Enviando…" também ao compartilhar de outro app.** A foto compartilhada pela folha do iOS sobe logo depois de a conversa abrir, e o aviso de upload chegava antes de a conversa escutar. Agora a conversa pergunta ao abrir se há algo dela na fila de compartilhamento (`DataLayer hasShareSheetUploadForJid:onAccount:`, só leitura) e mostra "Enviando…" até o envio terminar. Falta ver no iPhone (no simulador o upload é rápido demais para ver).
- **O app não congela mais ao enviar uma mensagem criptografada (OMEMO) enquanto chegam chaves OMEMO.** Visto ao compartilhar uma foto para um contato pela folha de compartilhar: o app abria a conversa e a tela ficava congelada para sempre. Era um deadlock do Monal. O envio criptografava na thread principal, pegava a trava do Signal e esperava o banco para gravar a sessão. Ao mesmo tempo, a thread de recebimento segurava o banco processando um pacote de chaves OMEMO e esperava a trava do Signal. Agora o envio abre a transação do banco antes de criptografar, na mesma ordem do recebimento (`xmpp.m sendMessage:`). Diagnosticado pelo log do `.dev` (03/11/2026, 16:14); o envio criptografado foi testado no simulador do iOS 27, mas o deadlock em si, que depende de tempo, não dá para provocar sob demanda.
- **Compartilhar com o isaCloud: marcar o destinatário na busca fecha a busca.** Antes, o botão de fechar a busca ficava por cima de "Enviar", e era preciso tocar nele antes de enviar. Agora, ao marcar alguém durante a busca, ela fecha, a lista volta inteira e rola até quem foi marcado, e "Enviar" já pode ser tocado (`SharePickerView.swift`). Testado no simulador do iOS 27 (Fotos → Compartilhar → isaCloud).
- **A notificação de reação está em português:** "Reagiu com ❤️ a «…»." (antes vinha em inglês, "Reacted with … to «…»").
- **Foto, GIF ou figurinha não fica mais com "!" quando duas contas do mesmo aparelho estão na mesma sala.** As duas contas recebem a mensagem e baixam o mesmo arquivo. O cache dá ao arquivo um nome tirado da URL, então a segunda cópia falhava com "já existe um item com o mesmo nome". O app marcava a mensagem com "Erro de download", e como o erro é gravado pelo id da mensagem e pela sala, também a mensagem enviada pela outra conta ficava com "!". Agora um arquivo que já está no cache vale como baixado (`MLFiletransfer.m`, download sem criptografia). As mensagens antigas que já tinham o erro continuam com ele. Testado nos simuladores iOS 18.6 e 27 com as contas poli e cookie no canal de teste.

## 0.0.1 (build 87) — 03/11/2026 (enviado ao TestFlight às 14:45)

A abertura na primeira não lida, o salto e o card de link ficam **em avaliação por alguns dias a partir de 03/11/2026**.

### Adicionado
- **Grupos e canais abrem na primeira mensagem não lida.** Ao abrir um grupo ou canal com mensagens não lidas, a conversa abre na primeira delas, com um pouco do que veio antes; sem não lidas, abre no fim como sempre. Com mais de 200 mensagens entre a primeira não lida e a mais nova, abre na 200ª mais recente (o resto se alcança rolando para cima). Se a conversa foi aberta por um resultado de busca, a busca vence. O que foi lido em outro aparelho (MDS) não conta como não lido. Chats 1:1 não mudam (`DataLayer firstUnreadHistoryIdForBuddy:`, `ChatView.swift`). O salto não pula mais por causa de links: a lista fica escondida até assentar (`listHidden`, API nova do fork do ExyteChat) e uma cápsula "Carregando…" aparece só se o salto precisar buscar mensagens no banco ou passar de 1,2 s (vale também para o salto da busca). O salto leva ~0,9 s (antes ~1,7 s com 1 não lida, e ~3,4 s com link perto do alvo): os tempos fixos de rolagem caíram de 0,4/1,2/1,5 s para 0,1/0,5/0,7 s e o app deixou de esperar a busca de previews, porque o card de link tem altura fixa (o `LinkPreviewPrefetcher` do fork continua no código, sem uso, a remover se o resultado for aprovado). Testado nos simuladores iOS 18.6 e 27 e no iPhone.
- **Card de preview de link com altura fixa (120 pt).** Com os previews ligados, o card de cada URL nasce com a altura final e nunca muda de tamanho: carregando, com preview ou sem preview. Quando a página não responde, não tem dados ou passa de 5 s, o card mostra "Pré-visualização indisponível" na mesma altura (a falha é lembrada por 5 minutos para não buscar de novo a cada rolagem). Assim a linha não cresce quando o preview chega e o salto não é mais empurrado. O card com preview ocupa a largura do balão. Decisão e análise do cache em disco descartado em `docs/feature-abrir-na-primeira-nao-lida.md`. Mudança no fork do ExyteChat (`LinkPresentation+View.swift`, `+Cache.swift`). Testado no iOS 18.6 e 27 e no iPhone.

### Corrigido
- **O campo de texto da mensagem não corta mais linhas e rola até o cursor quando o texto fica longo.** Sem limite próprio, o layout espremia o campo e uma linha ficava cortada no topo ou na base da caixa, e o campo não rolava para o cursor nessa situação (visto no iPhone com iOS 27.2). Agora o campo tem no máximo 8 linhas inteiras e rola por dentro (`.lineLimit(1...8)` em `ChatInputBar.swift`). Testado nos simuladores iOS 18.6 e 27 (digitando no fim, com Enter e movendo o cursor) e no iPhone.

## 0.0.1 (build 86) — 02/11/2026 (enviado ao TestFlight às 18:31)

### Adicionado
- **"Câmera" no clipe da caixa de mensagem.** Abre a câmera do iOS para tirar uma foto ou gravar um vídeo, que entra na barra de anexos como as mídias da biblioteca e é enviado quando a pessoa toca em enviar. Não salva na biblioteca de Fotos e usa a qualidade de vídeo padrão do sistema. O item só aparece em aparelhos com câmera; com a permissão negada, o app mostra o alerta com o atalho para Ajustes. Textos novos em pt-BR: "Câmera", "Falta permissão da câmera", "O isaCloud não tem permissão para usar a câmera", "Ajustes" (`CameraPicker` em `SwiftuiHelpers.swift`, `ChatInputBar.swift`, `ChatView.swift`). Análise em `docs/feature-enviar-midia-da-camera.md`.

## 0.0.1 (build 85) — 02/11/2026 (enviado ao TestFlight às 18:17)

### Corrigido
- **Mensagem de grupo entregue não fica mais com "!" e "Reenviar" por um erro tardio do servidor.** Quando o iOS suspendia o app e o servidor descartava a sessão antiga, ele devolvia um erro `recipient-unavailable` com o id de uma mensagem que a sala já tinha aceitado e redistribuído, e o app a marcava como falha (caso de 02/11/2026 16:43, grupo com OMEMO). Agora o erro é ignorado quando a sala já refletiu a mensagem (o `stanzaid` está gravado), e um erro que chega antes do eco é desfeito quando o eco chega. A marcação de "mensagem presa" da abertura do app também deixa em paz mensagens que já têm `stanzaid`.
- **Menos chance de o iOS encerrar o app (`0xdead10cc`) ao suspendê-lo.** A thread de timeouts abria uma transação de escrita no banco para cada conta a cada segundo, mesmo sem nada a fazer e mesmo com o app congelando; se o iOS suspendesse o app nesse instante, o banco ficava travado. Agora ela só abre a transação quando há iq handlers ou idle timers pendentes, e pula contas congeladas (`xmpp.m` `updateIqHandlerTimeouts`, `DataLayer hasIdleTimersForAccount:`).
- **O app não segura mais o banco esperando a rede ao desconectar.** Ao ir para segundo plano, o desconectar enviava o último aviso ao servidor e fechava a conexão dentro de uma transação de escrita, esperando sem prazo; com a rede presa, o iOS suspendia o app com o banco travado (`0xdead10cc` de 28/10 e 01/11). Agora a parte de rede fica fora da transação e espera no máximo 2 s (`xmpp.m`).
- **Medida dos salvamentos lentos do estado da conta:** o log registra os que passam de 50 ms, com o tempo, o tamanho e o que pesa, para decidir a próxima correção do `0xdead10cc` mais comum.

## 0.0.1 (build 84) — 02/11/2026 (enviado ao TestFlight às 17:19)

### Corrigido
- **Notificação "New Message?" por extensão travada na inicialização.** Em 02/11/2026 15:53 (build 81) o iOS matou a extensão de notificação com "extension check-in timeout" depois de 5 s e mostrou o texto cru do push. Ela travou no flush do logger de rede (`MLUDPLogger flushWithTimeout:`, arquivo do Monal), que esperava um sinal sem prazo: se o envio terminava antes de a espera começar, o sinal se perdia e a espera não acabava. Agora o sinal fica guardado numa flag e a espera tem prazo (o timeout pedido + 50 ms). O mesmo flush roda no app ao suspender e acordar. **Causa provável, não provada por pilha**; validar contando "New Message?" depois do próximo build.

## 0.0.1 (build 83) — 02/11/2026 (enviado ao TestFlight às 16:51)

### Adicionado
- **"Compartilhar…" no menu de toque longo das mídias.** Mensagens com arquivo já baixado (foto, GIF, vídeo, áudio, documento) ganham a opção no menu, que abre a folha de compartilhar do iOS ("Salvar Imagem", "Salvar Vídeo", "Salvar em Arquivos", AirDrop…). Foto, GIF e vídeo usam o compartilhamento do ExyteChat (cópia com a extensão certa, PR 14 do fork); áudio e documentos são copiados para uma pasta temporária com o nome original, que é removida quando a folha fecha. Mídia ainda não baixada e mensagens de texto não mostram a opção (`ChatView.swift`).
- **Cor do balão e do texto das minhas mensagens** (Configurações Gerais → Interface do Usuário → Aparência). Dois seletores de cor livres (sem opacidade), "Restaurar cores padrão", a mesma prévia do tamanho do texto e um aviso quando o contraste entre balão e texto fica abaixo de 4,5:1 (só com cor personalizada). O botão de enviar, o microfone, os ícones de entrega e a pílula de reação acompanham a cor escolhida; o rótulo "Encaminhado" e os links nos meus balões usam a cor do texto. Vazio = rosa e branco do isaCloud. Duas preferências novas, `ownBubbleColorHex` e `ownBubbleTextColorHex` (`GeneralSettings.swift`, `ChatView.swift`, `ChatInputBar.swift`, `IsaCloudBubbleColors` em `GifPickerView.swift`, `IsaCloudColorMath.swift`). **Depende do PR 18 do fork do ExyteChat** (pílula de reação e seta de responder). Testado nos simuladores iOS 18.6 e 27; falta o `.dev`.

### Corrigido
- **O app podia ser encerrado pelo iOS (`0xdead10cc`) por um log de erro preso na suspensão do registro.** Um log síncrono (erro) feito dentro de uma transação de escrita no banco podia travar para sempre se a fila de log fosse suspensa logo depois da checagem (caso do build 81, 13:48:11); o banco ficava travado e o iOS matava o app. Agora o log síncrono entra na fila e espera no máximo 250 ms (`HelperTools.m`, `swizzled_queueLogMessage`).
- **O visualizador de imagens não abre mais sozinho depois de fechar o menu de uma mensagem com mídia** (defeito do build 82, de quando o menu passou a abrir em 250 ms). O toque curto da foto, do GIF ou do vídeo disparava quando o dedo levantava do toque longo e a apresentação ficava na fila atrás do menu; o fork do ExyteChat agora ignora o toque na mensagem enquanto o menu está aberto (PR 16 do fork, `ChatViewModel`).
- **O toque longo só abre o menu em cima do balão, não na linha inteira.** Antes, segurar o dedo no espaço vazio ao lado do balão (ou na hora e no avatar) também abria o menu da mensagem. Agora o fork do ExyteChat compara o toque com a área medida do balão (citação + balão; a hora, o avatar e o status ficam de fora; no GIF, a imagem e as reações) e o reconhecedor não começa fora dela (PR 17 do fork, `UIList`, `MessageBubbleFrame`; `GifMessageBubble` mede o próprio balão). Se a área ainda não foi medida, o menu abre como antes.
- **Link tocado com o menu aberto não abre mais.** Num toque longo sobre um link, ao escolher a reação o link era aberto (Safari embutido). O fork passa a ignorar o `openURL` enquanto o menu da mensagem está aberto; o toque curto no link continua abrindo (PR 17 do fork).
- **O app não cai mais ao compartilhar um link (ou arquivo) de outro app para o isaCloud.** Crash do build 81 (iOS 27.2, 15:21, compartilhando um link do iTunes): `Messages can not have duplicate ids` em `ChatView.mapMessages` (ExyteChat). A mensagem enviada pela folha de compartilhar chega ao chat aberto pelo aviso `kMonalShareOutboxUpdate`, que a colocava na lista com `messages.append`; se uma atualização do chat já tivesse lido a mesma mensagem do banco, a lista ficava com o mesmo id duas vezes e o ExyteChat aborta o app. A mensagem **já tinha sido enviada** (chegou ao destinatário); só a tela caía. Agora o aviso usa `enqueueNewMessages`, que ignora o que já está na lista ou na fila (`ChatView.swift`).

## 0.0.1 (build 82) — 02/11/2026 (enviado ao TestFlight às 14:18)

### Alterado
- **O menu da mensagem (toque longo) abre em ~250 ms, em vez de ~0,6 s.** O toque longo do SwiftUI dentro da lista ignorava a duração pedida e só disparava depois de ~600 ms; agora o gatilho é um reconhecedor do UIKit de 0,15 s no fork do ExyteChat (PR 15 do fork), com a vibração preparada no toque, e a animação do menu é de 0,1 s. Vale também para o balão de GIF.

### Corrigido
- **A folha de compartilhar do visualizador de imagens agora oferece "Salvar Imagem" (e "Salvar Vídeo").** O app guarda os anexos baixados com o mime type em hexadecimal no lugar da extensão (`….696d6167652f706e67`), então o iOS mostrava um arquivo genérico e só deixava salvar em Arquivos. O fork do ExyteChat passa a compartilhar uma cópia temporária com a extensão certa (PR 14 do fork); no iOS 18.6 a folha mostra "Imagem PNG", com miniatura, e a imagem entrou na biblioteca de Fotos no formato original. A permissão de adicionar fotos já existia. **Falta testar no iPhone, em vídeo e no iOS 27.**

## 0.0.1 (build 81) — 02/11/2026 (enviado ao TestFlight às 11:41)

### Corrigido
- **O app podia ser encerrado pelo iOS (`0xdead10cc`) no fim de uma acordada em segundo plano com muitas presenças de canal.** Quando o iOS avisa que o tempo da tarefa de segundo plano acabou, o app espera a thread principal para desconectar as contas e se congelar. Num canal movimentado (centenas de presenças de participantes a cada acordada) a thread principal ficava ocupada por mais de 5 s, o congelamento não chegava a rodar e o iOS suspendia o app no meio de uma gravação no banco. Agora o app espera a thread principal no máximo 1 s e, se ela não responder, faz o congelamento na própria thread da tarefa (`MonalAppDelegate.m`: tarefas de atualização e de processamento em segundo plano e o timer de wakeup). Quando isso acontece o log mostra "Main queue did not run our block within 1.0 seconds". **Ainda não testado no aparelho.**
- **A extensão de notificação sai sem passar pelo `exit()`.** Nos 5 relatórios de `0xdead10cc` da extensão (31/10 e 01/11) o processo estava preso dentro do `exit()` (fase de `atexit` e destrutores) quando o iOS o suspendeu com os arquivos do banco e de lock abertos. Agora ela faz o flush dos logs, libera o lock do processo e sai com `_exit(0)`, que encerra na hora e solta todos os locks. **Ainda não testado no aparelho** (o simulador não roda a nossa extensão).
- **O aviso "isaCloud" vazio também é removido quando o app acorda em segundo plano**, e não só quando o app é aberto. Ele continua aparecendo quando chega um push que o app decide não notificar (até a Apple liberar o push filtering), mas some na próxima acordada.

## 0.0.1 (build 80) — 31/10/2026 (enviado ao TestFlight às 13:10)

### Corrigido
- **Mensagens de quem não é contato (em grupos) não são mais recusadas como "você não confiou no dispositivo"** quando é a primeira mensagem de um aparelho que o app ainda não conhecia. O app já confiava sozinho nesses aparelhos, mas a mensagem chegava antes da busca da lista de aparelhos. Mensagens que já falharam continuam com o erro. Quando o motivo é "aparelho ainda desconhecido", o texto diz isso.
- **Interruptor de criptografia na tela do contato espera o servidor** em vez de mostrar erro no primeiro toque, e liga sozinho quando a lista de aparelhos chega. Se o servidor da pessoa não deixa quem não é contato ler a lista, aparece um aviso explicando.

## 0.0.1 (build 79) — 31/10/2026 (enviado ao TestFlight às 12:28)

### Alterado
- **A linha da conta no topo da conversa individual foi desligada por enquanto**: nome, conta e "visto por último" eram três linhas e não ficaram bem. Continua na lista de conversas e no topo de grupos e canais. O código está comentado em `ChatView.swift` (marcado com TODO) para voltar depois.

- **"Visto pela última vez" virou um ícone de olhinho.** No topo da conversa individual, o rótulo "Visto pela última vez:" foi trocado por um olho preenchido dentro de um círculo vazado, do mesmo tamanho e cinza do ícone da pessoinha da conta, e o texto fica só "19 horas atrás". Também resolve o texto cortado ("Visto pela última vez: 2 hor…") no iOS 27. "Visto agora" e "Online" continuam como eram.

### Alterado
- **Proteção contra build sem a busca de mensagens (FTS5).** O Xcode às vezes compila a SQLite sem o módulo de busca, sem avisar (aconteceu nos builds 32 e 77). Agora o build **falha com uma mensagem clara** se isso acontecer (fase "[isaCloud] Check FTS5"), o novo `scripts/archive-testflight.sh` arquiva numa pasta limpa e confere o arquivo antes de enviar, e o app registra no log, a cada abertura, se a SQLite dele não tem FTS5. Nada muda para quem usa o app.

## 0.0.1 (build 78) — 31/10/2026

### Corrigido
- **O app fechava ao abrir uma conversa individual com "visto por último"** (build 77, regressão minha no cabeçalho com a conta da conversa). O Swift lia a data da última interação com o tipo errado e a leitura falhava assim que o contato tinha uma data; sem data tudo funcionava, por isso passou nos testes. Agora a leitura usa tipo explícito. Quem abriu o build 77 e caiu na abertura volta ao normal no 78.

## 0.0.1 (build 77) — 31/10/2026 (enviado ao TestFlight às 11:16)

### Alterado
- **A hora e o cadeado ficam sempre embaixo do texto**, numa linha própria, como já era nas imagens, GIFs e vídeos. Antes eles dividiam a linha com a última palavra quando cabiam, e com fonte maior ou com emoji no fim da mensagem (por exemplo "…pode ignorar 🙂") a hora caía por cima do texto. A hora continua crescendo junto com o tamanho de texto escolhido em Aparência, na mesma proporção do texto. Mudança no fork do ExyteChat (opção `timeAlwaysBelowText`, ligada pelo app).

- **"Enviando…" ao mandar mídia ou GIF virou uma cápsula flutuante**, na cor do fundo da conversa (branca no modo claro, preta no escuro) com uma sombra leve, logo acima da caixa de texto, e o texto dela acompanha o tamanho de fonte escolhido para a conversa (Aparência). Antes era uma cápsula cinza dentro da barra, que empurrava a conversa para cima enquanto o arquivo subia.

- **Com mais de uma conta, a conversa mostra a que conta ela pertence também no topo do chat.** Na lista de conversas o endereço da conta ganhou o mesmo ícone de pessoinha da lista de contatos, no mesmo cinza do endereço. Dentro da conversa, o endereço da conta (com o ícone) aparece embaixo do nome, e o número de participantes de grupo ou canal saiu da linha própria e foi para o lado do nome, entre parênteses, cinza e menor. Nome comprido nunca quebra: termina em "…" e o número continua visível. Só a conversa individual com "visto por último" tem três linhas e usa fontes um pouco menores para caber na barra do iOS 18.

### Corrigido
- **A hora e o cadeado não caem mais em cima do texto** da mensagem (aparecia em frases cuja última linha termina numa palavra curta, como "revolução sozinhos."; valia para qualquer tamanho de fonte da conversa). O SwiftUI evita deixar uma palavra sozinha na última linha e a conta da hora não sabia disso; agora a conta usa a mesma regra. Mudança no fork do ExyteChat (PR 13). Com a hora sempre embaixo (item acima), essa conta deixou de decidir a posição da hora.

## 0.0.1 (build 76) — 30/10/2026 (enviado ao TestFlight às 21:14)

### Alterado
- **Menos avisos**: sem a notificação "Problemas de conexão" fora do app; sem popup de erro quando o envio de um arquivo falha (fica só no log, por enquanto).
- **Sem popup nem banner para erro técnico**: avisos de servidor sem MAM, Stream Management ou push; falha ao buscar mensagens antigas; e o banner de erro não grave (só log). Também só no log: nove erros de sincronização em segundo plano (buscar mensagens novas, carbons, push, bookmarks). Login, banimento e falhas de ações suas continuam avisando.
- **Tela de contas**: conta habilitada e ainda não conectada mostra um símbolo laranja de "reconectando" no lugar do ponto.

### Corrigido
- **Canais sumindo da lista** depois de erro de servidor remoto (por exemplo `recipient-unavailable` ao entrar numa sala de outro domínio): o canal não é mais removido dos favoritos e dos bookmarks, nem gera banner ou notificação.

## 0.0.1 (build 75) — 30/10/2026 (enviado ao TestFlight às 20:27)

### Corrigido
- **App de produção travava ao abrir depois de uma rajada de imagens** (deadlock no download automático: a fila de recebimento e a thread de download esperavam uma à outra, e a tela ficava no spinner até o iOS matar o app). O estado dos downloads agora é gravado fora do bloqueio, de forma assíncrona. Quem desligou "Download automático de arquivos e mídias" para escapar do travamento pode ligar de novo.
- **A conversa piscava em canais com reações** (a lista refazia a atualização inteira 3 a 4 vezes por segundo porque as reações ganhavam um identificador novo a cada leitura). Agora o identificador é estável.

### Nota
- Medido no `.dev` do iPhone: rajada de 15 fotos sem esperas de banco e sem reconexões; 27 reações em 2 s sem nenhuma atualização desnecessária da lista.

## 0.0.1 (build 74) — 30/10/2026

### Corrigido
- **Pílulas de reação em imagem, vídeo e GIF** agora aparecem nas mídias que eu mando (antes a pílula branca sumia no fundo branco). Sem balão, as reações ficam em cinza e a minha em rosa claro; no texto nada mudou. Enviado ao TestFlight em 30/10/2026.

## 0.0.1 (build 73) — 30/10/2026

### Corrigido
- **GIF ainda aparecia cortado** (o do cinema, do Giphy, sem o teto e sem as laterais): a view do GIF mantinha o tamanho do arquivo dentro do balão menor e só o meio aparecia. Agora ela assume o tamanho do balão e o GIF mostra inteiro. Vale também para as miniaturas do seletor. Conferido com GIFs reais nos simuladores iOS 18.6 e 27.
- O 72 já tinha o balão na proporção certa, mas com o GIF ainda cortado; o 73 resolve. Enviado ao TestFlight em 30/10/2026 e instalado nos simuladores (iOS 18.6 e 27) e no `.dev` do iPhone.

## 0.0.1 (build 72) — 30/10/2026

### Corrigido
- **Mensagem de uma linha cortada com "…"** (TestFlight 71: "Que ele ia usar sem o cor…"). A conta que decide se a hora cabe ao lado do texto não contava o cadeado das mensagens criptografadas e o texto era limitado a uma linha; agora o cadeado entra na conta e o que não couber quebra em duas linhas. Correção na biblioteca de chat (ExyteChat, PR 11 do fork).
- **GIF cortado:** o GIF aparece inteiro, na proporção do arquivo, dentro de uma caixa de 220×280 (balão e miniaturas do seletor).
- **Reações nos GIFs voltaram**, iguais às das imagens (cápsulas centralizadas sob o GIF, a minha em rosa, até 5 e "+N").

### Adicionado
- **Tamanho do texto nas conversas** (PR 11 do Jejê): Configurações → Interface do Usuário → Aparência, com Pequeno, Padrão, Grande, Maior e Gigante e uma prévia. "Padrão" acompanha o tamanho do sistema; a barra de digitação não muda.

### Nota
- Build 72 enviado ao TestFlight em 30/10/2026 (16:52) e instalado nos simuladores (iOS 18.6 e 27) e no `.dev` do iPhone.

## 0.0.1 (build 71) — 30/10/2026

### Corrigido
- **Reversão do fechamento de banco na extensão de notificação.** O build 66 passou a fechar as conexões do SQLite ao entregar a notificação para resolver o `0xdead10cc`; o efeito colateral foi pior: um único log de 30/10 tem **29 exceções `SQLite3Exception: 7: out of memory`** na appex. O padrão é sempre o mesmo — fecha, algo escreve 300–800 ms depois (janela de encerramento de 1,5 s), a reconexão precisa alocar memória com a extensão em ~35 MB de 59 MB disponíveis e o SQLite devolve `NOMEM`, que vira `SIGABRT`. A extensão voltou ao comportamento anterior: o lock fica até o processo sair (`killAppex`).
- A API `closeDatabasesForCurrentThread`/`closeAllDatabases` foi **removida** do `MLSQLite` para não ser reaproveitada sem contexto.

### Documentação
- `docs/plano-estabilidade-appex.md`: o diagnóstico com a evidência, a decisão da reversão e o **plano de controle** (reproduzir com `simctl push`, medir a memória por etapa, uma mudança por build, `.dev` como campo de provas antes do TestFlight).

### Mantido do que já estava pronto
- Logs, métricas e relatórios de crash em `Library` (legíveis pelo `devicectl`), teto de 2 MB na cópia do log no crash (profile de cobertura inteiro), remoção do atraso de 1 s na limpeza do placeholder, correção do `disconnectAll` × conta congelada e vigia do KSCrash desligado em produção.

## 0.0.1 (build 70) — 30/10/2026

### Corrigido
- **Extensão morrendo com `SQLite3Exception: 7: out of memory`** (5 relatórios de 30/10, build 68, todos da appex): a extensão inicializa a pilha inteira do XMPP (`MLXMPPManager`) num processo com orçamento de memória minúsculo e, no momento do crash, **copiava o log para o relatório** — 45 MB num dos casos (e 6 GB num anterior). Agora a cópia leva **só os últimos 2 MB** do log (o profile de cobertura continua indo inteiro, senão corromperia).
- **`0xdead10cc` na extensão**: ela agendava a remoção da notificação-placeholder com **1 s de atraso** e ficava viva esse tempo com o arquivo do SQLite aberto. Esse agendamento saiu da extensão; o placeholder continua sendo removido quando o app abre e no começo do próximo push. O banco também é fechado antes de o processo sair (`killAppex`).

### Nota de engenharia
- Uma tentativa de fechar **todas** as conexões do banco na extensão (`closeAllDatabases`, inclusive de outras threads) foi **descartada**: `prepareQuery` usa `_database` sem checar `NULL`, então fechar a conexão de outra thread poderia virar uso de ponteiro nulo. Ficou o fechamento por thread, que é seguro.

## 0.0.1 (build 69) — 30/10/2026

### Adicionado
- **Relatórios de crash dentro de `Library/CrashReports`** (com migração dos que estão na raiz do grupo, feita na primeira abertura): a raiz do grupo não é legível pelo `xcrun devicectl device copy from`, então os arquivos de crash (relatório + log copiado + profile) só saíam pelo e-mail do app, que às vezes não entrega 24 MB. Agora dá para puxar direto do aparelho, como já acontece com as métricas e os logs.

## 0.0.1 (build 68) — 30/10/2026

### Corrigido
- **Crash `SIGABRT` ao ir para o fundo**: o `MLAssert` "receive queue suspended while trying to disconnect!" matava o app quando o caminho de encerramento (`MLXMPPManager disconnectAll`) encontrava a conta **congelada** pelo app em segundo plano (relatório de 30/10, build 67, durante uma atualização de apps). Agora o `disconnectAll` pula contas congeladas e, se um disconnect chegar com a fila congelada por outro caminho, ele registra e retorna em vez de derrubar o app.
- **Extensão de notificação ainda morta com `0xdead10cc`**: no 66/67 ela fechava só as conexões da thread atual — e abre o banco em outra thread. Agora `MLSQLite closeAllDatabases` fecha **todas** as conexões vivas do processo (instâncias fracas registradas) antes de a extensão ser suspensa.

### Adicionado
- **Logs dentro de `Library/logs`** (com migração dos antigos, que ficavam na raiz do grupo e não podiam ser lidos pelo `devicectl`): agora o log da extensão também é acessível para diagnóstico.
- **Flags nas esperas pelo banco**: `db_lock_max_background` e `db_lock_max_suspect` (acima de 3 s). As esperas enormes (759 s, 33 s) eram **tempo com o app suspenso**, não contenção real — o relógio continua correndo enquanto o processo está congelado.
- **Abertura em segundo plano identificada**: o registro de abertura ganhou o campo `background` (uma abertura por notificação/tarefa mostra a primeira tela muito depois e inflava o `launch_ms` — foi o caso dos 24.984 ms de uma amostra do 67).
- `HelperTools.appState`: estado do app que também funciona na extensão (`UIApplication.sharedApplication` não existe lá).

## 0.0.1 (build 67) — 29/10/2026

### Corrigido
- **O checkpoint da extensão não bloqueia mais o app**: o 66 fechava o banco da extensão com `wal_checkpoint(TRUNCATE)`, que exige que ninguém esteja escrevendo — com o app ativo ele ficava no `busy_timeout` por até 1 s e as mensagens do app esperavam o lock (esperas de 1,1 a 2,8 s medidas no XMPP, sempre com `db_lock_holders` vazio: o lock estava em outro processo, a extensão). Agora é `PASSIVE`, que nunca espera.
- **Fechamento sem deixar conexão órfã**: `sqlite3_close_v2` (adia o fechamento até o último statement ser finalizado) e o ponteiro só é zerado quando o fechamento realmente acontece — antes, um `sqlite3_close` que voltasse "busy" deixava a conexão viva segurando o lock, que é justamente o que mantém o `0xdead10cc`.
- **Log para cruzar os dois processos**: a extensão registra quando abre e quando fecha o banco, com horário.

## 0.0.1 (build 66) — 29/10/2026

### Corrigido
- **Extensão de notificação morta pelo sistema (`0xdead10cc`)**: os diagnósticos do MetricKit do iPhone da Isadora mostraram seis mortes do `notificationService` (builds 54, 57 e 63) com `Namespace RUNNINGBOARD, Code 0xdead10cc` — a extensão ficava **suspensa com o arquivo do SQLite aberto**, segurando o lock de arquivo. Agora ela fecha as conexões do banco assim que entrega o conteúdo da notificação (`MLSQLite.closeDatabasesForCurrentThread`, com `wal_checkpoint(TRUNCATE)` antes do `sqlite3_close`) e também quando o tempo expira. O banco é reaberto sozinho na próxima notificação.

## 0.0.1 (build 65) — 29/10/2026

### Adicionado
- **Origem da pior espera pelo banco**: além de `db_lock_waits`/`db_lock_max_ms`, a amostra passa a trazer `db_lock_waiter` (a pilha de quem esperou) e `db_lock_holders` (a pilha de quem estava segurando o lock de escrita naquele instante), limitadas a 1200 caracteres. Foi o que faltava para responder "quem prendeu o lock por 10 s" — as amostras do oficial mostravam `db_lock_max_ms` de até 10.625 ms sem dizer a origem.

## 0.0.1 (build 64) — 29/10/2026

### Adicionado
- **Medição do tempo de abertura em cada launch**: uma linha por abertura em `metrics/launches-AAAA-MM-DD.jsonl` (e no export de métricas), com `launch_ms` (de `main()` até a tela de conversas aparecer), `app_delegate_ms` (trabalho na thread principal no `didFinishLaunching`), `list_build_ms` (montagem da lista), `list_ready_ms`/`first_frame_ms` e `main_ms`.
- **Etapas do `didFinishLaunching`** (`stage_<nome>_ms`): `xmpp_manager`, `metrics_start`, `observers`, `notifications`, `appearance`, `audio_session`, `background_task` e `connect`. No `.dev` (Debug) as duas que pesam são o singleton do `MLXMPPManager` e a `configureDefaultAudioSession`.
- O harness (`tools/metrics-harness`) envia as aberturas para a medida `<measurement>_launch` e o dashboard ganhou o painel **"Abertura a frio (ms)"**.

## 0.0.1 (build 63) — 29/10/2026

### Corrigido
- **Fim dos "crashes" em iPhone 11 e XR** (relatórios do Will, build 54, iOS 26.7.2): os dois incidentes eram o **vigia de travamento do KSCrash** matando o app, não um bug de lógica. O limiar dele é fixo em **250 ms**; na abertura a frio num telefone mais antigo a lista de conversas passava disso decodificando avatares (`imageWithContentsOfFile:` na thread principal) e montando o texto da prévia. Um dos relatórios ainda mostra o próprio KSCrash quebrando ao escrever o relatório.
  - O vigia **não é mais ligado em produção** (só em build de desenvolvimento); travamentos reais continuam aparecendo como `0x8BADF00D` do sistema.
  - A **decodificação dos avatares saiu da thread principal**: `getIconForContact:withCompletion:` devolve na hora o ícone de reserva (ou o que estiver em cache) e decodifica o avatar de verdade em background, entregando-o na main quando fica pronto. A célula usa o ícone devolvido na hora e troca quando o real chega.

## 0.0.1 (build 62) — 29/10/2026

### Mudado
- **Ícone com o "im" mais equilibrado** (arte final ajustada pela Isadora): o balão ganhou mais respiro e as letras ficaram um pouco menores em relação a ele. Fontes em `isaCloud/branding/` (`logo-isacloud-im-ios-icon.svg` e `…-1024.png`, RGB sem alfa). Vale para todos os iOS — no 26+ o sistema aplica o Liquid Glass por cima.
- **Roadmap em dia**: todos os itens concluídos estão riscados e o resumo antes da tabela mostra 92 features, 88 concluídas.

## 0.0.1 (build 61) — 29/10/2026

### Mudado
- **Ícone novo, o desenhado para o Liquid Glass**: o balão virou um tubo arredondado com brilho, as letras ganharam volume e os pontos, formato de pílula. Vale para todos os iOS — no 26+ o sistema aplica o vidro por cima, nas versões anteriores ele aparece nítido. Fontes em `isaCloud/branding/` (`logo-isacloud-im-ios-icon.svg` e `…-1024.png`). O porquê de não existirem dois ícones por versão está em `docs/decisoes.md`.

## 0.0.1 (build 60) — 29/10/2026

### Mudado
- **A busca da tela inicial ignora os filtros dos chips**: buscar é para achar qualquer coisa, inclusive o que o filtro está escondendo. Enquanto a busca está aberta, os resultados vêm só de nomes e do texto das mensagens (FTS), como antes; ao cancelar/fechar a busca, a lista de conversas volta a aparecer filtrada pelos chips. (A versão do 59 aplicava os chips também na busca; foi revertida a pedido da Isadora.)

## 0.0.1 (build 59) — 29/10/2026

### Adicionado
- **Filtros na lista de conversas**: chips abaixo da busca, com multi-seleção e estado guardado entre aberturas — **Não lidas, Contatos, Grupos e Canais**. Contatos/Grupos/Canais são mutuamente exclusivos por conversa, então formam um conjunto ("nenhum marcado = todos"); "Não lidas" é independente e conta também a bolinha cinza de canal silenciado. A lista segue os filtros **ao vivo** (uma conversa que fica não lida entra; uma que é lida sai) e a **busca** (nomes e FTS de mensagens) usa o mesmo filtro. Estado vazio com o filtro ativo: "Nenhuma conversa com esses filtros".

### Corrigido
- **Estado vazio da lista podia derrubar o app**: `imageForEmptyDataSet:` montava um dicionário de views que podia conter `nil`.
- **Conversa fora do filtro entrava na lista** quando chegava mensagem: `insertOrMoveContact:` não olhava os chips.

### Visual
- Chips em cinza (preenchido = marcado, contorno = desmarcado), fonte 7 com kerning −0,2, pílulas de altura 24 e centralizadas (scroll horizontal se não couber). O visual é aplicado pela `UIButtonConfiguration` — o `backgroundColor` era coberto pelo `tintColor` do botão do sistema.

## 0.0.1 (build 58) — 29/10/2026

### Corrigido
- **O spinner eterno era uma mensagem retratada, não uma mensagem presa.** Com o banco da Isadora (banco real, 133 mil mensagens) a mensagem das 13:24 apareceu como `sent=0`, `received=NULL` **e `retracted=1`**: ela foi apagada antes de ser enviada, e o status só olhava `sent/received/displayed` — caía no caso "enviando" e girava para sempre. Agora mensagem retratada não mostra indicador de envio (não faz sentido "enviando" para o que foi apagado).
- **A reconciliação do 57 não achava nada por dois motivos**, também descobertos no banco real: `received` é **NULL** nas mensagens que nunca receberam recibo (o filtro `received=0` descartava todas — 157 de 157) e mensagens retratadas não são falha de entrega. O filtro passou a usar `ifnull(received,0)=0`, a ignorar retratadas e a olhar só os últimos 7 dias (para não ressuscitar o histórico antigo importado como "falha").

## 0.0.1 (build 57) — 29/10/2026

### Corrigido
- **A reconciliação do 56 não achava a mensagem presa** (e podia derrubar o app): o `SELECT` era feito fora de uma transação, e o `MLSQLite` **lança exceção** nesse caso. Agora a leitura vai dentro de `idReadTransaction:`; o filtro também deixou de olhar só os últimos 2000 ids (uma mensagem antiga e ainda presa ficava de fora) — lê todas as não confirmadas e marca só as encontradas. Testado no simulador com uma mensagem de id antigo (marcada) e uma recente (intacta).

## 0.0.1 (build 56) — 29/10/2026

### Corrigido
- **Mensagem que ficava "enviando" para sempre depois de um crash.** Se o app morresse no meio do envio, a mensagem ficava no banco com `sent = 0` e ninguém voltava a tentar: o indicador de envio não saía mais. Agora, na abertura, mensagens de saída com mais de um minuto que continuam sem confirmação são marcadas como **falha de entrega** — o balão mostra o aviso e o botão **tentar de novo** (que reenvia com o mesmo id). Nada é reenviado sozinho, então não há risco de duplicar.

## 0.0.1 (build 55) — 29/10/2026

### Corrigido
- **Crash ao abrir uma conversa com mensagem de arquivo sem mimetype** (relatório do build 53, iPhone 12 Pro, iOS 27.0.1): a lista chama `replyQuoteText` para montar a citação, e o wrapper de KVO **lança exceção** quando o campo é nulo (`fileInfo.mimeType` de um anexo ainda não baixado) — o app abortava em `ObservableKVOWrapperCastingError`. A leitura passou a pedir o valor como opcional (com padrão seguro), então anexo sem tipo não derruba mais a tela.

### Adicionado
- **Instrumentação das esperas pelo banco.** O `MLSQLite` agora conta quantas vezes uma transação teve que esperar o lock e qual foi a maior espera; isso entra nas amostras de métricas como `db_lock_waits` e `db_lock_max_ms`, e o dashboard ganhou o painel **"Esperas pelo banco (lock)"**. É medição para decidir com dados se vale mexer na contenção (e não uma mudança no comportamento do banco).

## 0.0.1 (build 54) — 29/10/2026

### Adicionado
- **Métricas do aparelho, por build.** O app passa a coletar o que é preciso para avaliar consumo de recursos nos aparelhos:
  - **MetricKit** (fonte oficial da Apple): tempo de CPU, memória, bateria, lançamentos, hangs e diagnósticos, gravados em JSON com o build carimbado quando chegam (~1×/dia);
  - **amostras próprias** a cada abertura, ao ir para segundo plano e a cada 5 minutos com o app ativo: memória, CPU, térmica, modo de baixa energia, bateria, contas ociosas, tamanho do banco e do WAL;
  - **Depuração → "Métricas do aparelho" → "Exportar métricas"** gera um JSON único e abre o compartilhamento (mesmo caminho dos logs).
- **Harness `tools/metrics-harness/`** (Python 3, só biblioteca padrão): envia esse JSON para o **InfluxDB 2.x** (credenciais em `.credentials`, fora do Git), com `--dry-run` e controle do que já foi enviado; inclui um script para apagar a measurement quando o schema muda e um **dashboard do Grafana 12.0.1** com séries contínuas e os builds marcados como annotations.

## 0.0.1 (build 53) — 29/10/2026

### Corrigido
- **O app ainda abortava na abertura depois de importar um banco** (relatórios do build 51 num iPhone 11, iOS 26.7.2). O log do próprio app mostrou o motivo: **"database is locked"** — a limpeza de avatares abria uma transação de leitura enquanto a migration tinha uma de escrita aberta, o `MLSQLite` lançava exceção numa thread de segundo plano sem tratador e o processo abortava. Agora são duas proteções: (1) as duas limpezas de abertura chamam `[DataLayer sharedInstance]` antes de tocar no banco (ele espera a migration terminar, se ainda estiver rodando) e (2) `cleanupHashes` roda dentro de `@try/@catch` — perder uma limpeza de avatares é inofensivo, derrubar o app não é.

## 0.0.1 (build 52) — 29/10/2026

### Mudado
- **A conversa com bolinha vermelha na lista fica mais fácil de achar:** o preview da última mensagem aparece em **cinza quase preto (#373736)** em vez do cinza claro, e um **`@` rosa** aparece logo antes do sininho que indica o tipo de notificação do canal (só quando há sininho: canal em "só menção" ou silenciado). O nome do canal, a linha da conta e as conversas com bolinha cinza continuam exatamente como eram — a regra do vermelho/cinza não mudou.
- O negrito chegou a ser usado nesse preview e foi **descartado**: no iPhone a fonte ficava visualmente maior que o nome da conversa.

## 0.0.1 (build 51) — 29/10/2026

### Corrigido
- **O app fechava sozinho (SIGABRT) na abertura depois de importar um banco de outro cliente.** Na inicialização, o app disparava duas limpezas em segundo plano (cache de transferências e de imagens) **antes** de abrir o banco — e abrir o banco é o que roda as migrations. Com um banco importado (que precisa migrar de uma versão antiga), a migration recria tabelas enquanto essas limpezas consultavam o banco, o `MLSQLite` lançava exceção numa thread sem tratador e o app abortava. No simulador a migration é rápida e a corrida não aparecia; num iPhone 11 (iOS 26.7) ela apareceu em **quatro** aberturas seguidas. Agora as duas limpezas só começam **depois** de o banco estar aberto e migrado.

## 0.0.1 (build 50) — 28/10/2026

### Adicionado
- **Importar um banco de dados pelo app (Configurações → App → "Importar do Monal"; a mesma coisa fica em Depuração → "Import Database…" para nós)**, para trocar de cliente sem perder o histórico. O iOS não deixa nenhuma ferramenta de fora escrever na raiz do container compartilhado (onde fica o `sworim.sqlite`) — o serviço de arquivos só aceita `Library`, `Documents` e `tmp` —, então o próprio app copia o arquivo escolhido para `import-sworim.sqlite` e, na abertura seguinte, troca o banco atual por ele antes de qualquer código abrir o banco. A escada de migrations roda normalmente depois. Depois de importar, os **avatares** são baixados de novo (as imagens não vêm no banco, só o hash — e com o hash guardado o app nunca baixaria outra vez); o Depuração também ganhou **Reset Avatar Cache**, para o mesmo efeito sem reimportar. Aceita o banco **cru ou comprimido (`.gz`)** — as versões novas do Monal exportam comprimido —, e a linha do menu tem tradução pt-BR. **É uma ferramenta de depuração**, com aviso de que o banco atual será substituído; senhas e a chave OMEMO continuam no keychain de cada app, então o Assistente de Migração pede as senhas.

## 0.0.1 (build 47) — 28/10/2026

### Corrigido
- **O app congelava e podia ser encerrado pelo sistema por causa do log (`0x8BADF00D`).** Quatro relatórios de crash (builds 40 e 42) mostram a thread principal **parada** em `[DDLog flushLog]`, com o app quase sem CPU, até o iOS matar: *scene-update watchdog* (30 s) e, no último, *"Failed to terminate gracefully after 5.0s"*. O `flushLog` é um `dispatch_sync` **sem timeout** para a fila de log, que fica suspensa com o app em segundo plano; com a rede instável (mais linhas de log) ficou fácil de travar. Agora as **23 chamadas diretas** de flush do app e da extensão de notificação (14 em `MonalAppDelegate.m`, 9 em `NotificationService.m`) passam pelo `HelperTools flushLogsWithTimeout:`, que espera a fila **com timeout** e segue em frente se estourar. A única perda possível são as últimas linhas de log.
- **Compartilhar um arquivo dava "your account got disconnected while requesting upload slot".** O app abria e subia a foto **antes de a conta conectar**; o pedido do espaço de upload ia por um stream ainda desconectado. Agora, na fila do compartilhar, o app espera a conta ficar ligada e o servidor de upload ser anunciado (até ~30 s) antes de subir arquivo ou imagem.
- **O compartilhar deixava marcar vários destinos**, embora mandasse para um só: a linha usava `Button`, e o iOS mantinha a linha destacada. Agora é um toque simples, com um destino por vez.

### Adicionado
- **Responder com áudio mantendo a citação.** Puxar o balão para responder preenche o campo com a citação, e o microfone desaparecia. Agora o microfone fica ao lado do botão de enviar, e a resposta com áudio vai em duas mensagens: a citação num balão com um 🎤 e o áudio em seguida. Gravação com menos de 0,35 s é descartada (não vira áudio vazio).

## 0.0.1 (build 43) — 28/10/2026

### Alterado
- **A janela de compartilhar do iOS ficou igual à tela de "Encaminhar" do app.** Antes ela era a do Monal — `SLComposeServiceViewController`, uma API depreciada —, com duas linhas de configuração ("Conta" e "Destinatário") abrindo uma tabela de texto sem avatar; no simulador ela aparecia com o campo vazio, um pedaço de imagem sobrando e só a linha "Conta". Agora é uma lista SwiftUI com avatar, nome, endereço e a conta de cada destino, busca, seleção com um toque e o rosa do isaCloud, no desenho do sistema (saiu a compatibilidade forçada do iOS 26 que a extensão pedia).
- **Grupos e canais entram na lista do compartilhar** (antes só contatos individuais), com os que a pessoa não pode escrever cinza e desabilitados, com "Você não pode escrever aqui", como no Encaminhar.
- **Campo de mensagem opcional** abaixo da lista: o texto vai como mensagem e o anexo em seguida, como já era.

### Continua igual
- A extração do que foi compartilhado (fotos, vídeos, arquivos, mapas, contatos, texto), a fila `sharesheet_outbox` e a abertura do app para enviar: só a tela mudou.
- Cancelar fecha sem enviar e não abre o app.

### Testado
- No simulador iOS 27: a lista com as três contas e os canais, o canal sem voz não seleciona, cancelar não envia, e o envio de foto + mensagem chegou (o texto e um `aesgcm://` no banco, fila vazia no fim).
- O build também compila no iOS 18.6 (Xcode 26.2). Falta a mesma passada de UI no 18.6 e no iPhone.

## 0.0.1 (build 42) — 28/10/2026

### Corrigido
- **Em canal ou grupo em "só menção", o app notificava por qualquer pedaço de texto parecido com o seu nome.** Quem tem um apelido curto (como "isa") recebia notificação de "isafashiondev", "precisa", "analisar", "avisar", "pesquisa" ou "Elisa", porque a regra procurava o apelido, o nome de exibição, a parte local do endereço e o endereço dentro de qualquer palavra. Agora o nome só conta como menção quando aparece como **palavra inteira**, sem diferenciar maiúscula nem acento: "oi isa", "isa, vem aqui", "@isa" e "isa." contam; "isafashiondev", "precisa" e "Elisa" não. Vale para a notificação (inclusive a da extensão de notificação) e para a bolinha vermelha ou cinza da lista de Conversas. Limite conhecido: `.`, `-` e `@` colados ao nome contam como fim de palavra ("isa-dev" ainda casa com "isa"). Era o comportamento do Monal original; o código ficou numa função só, `HelperTools text:mentionsAnyOfNames:`.

## 0.0.1 (build 41) — 28/10/2026

### Corrigido
- **Ao enviar uma mensagem de texto, a conversa não dá mais um "sobe e desce" rápido** (visto no modo avião, em que a gravação é quase instantânea). A mensagem que aparece na hora (provisória) era trocada na lista pela mensagem gravada, que tem outro id, e a lista fazia isso como apagar uma linha e inserir outra, em duas etapas: três movimentos seguidos. Agora a própria mensagem provisória passa a apontar para a gravada, a lista não vê troca nenhuma e o status (o spinner que vira tique) continua sendo acompanhado. Medido gravando a tela do simulador do iOS 27: 3 surtos de movimento antes, 1 depois (a entrada da mensagem).

## 0.0.1 (build 40) — 28/10/2026

### Adicionado
- **A mensagem de texto aparece na hora ao enviar, com um spinner no lugar do tique** (PR do Jejê, com uma correção). Antes, a gravação da mensagem no banco rodava na thread principal e esperava o bloqueio de escrita do banco, que outra parte do app segura de vez em quando (medido: 7 segundos parada); a conversa ficava parada e a mensagem só entrava depois, às vezes já com reação de alguém. Agora a mensagem entra na hora, é gravada e enviada em segundo plano, na ordem, e é trocada pela real quando termina (a hora continua sendo a da gravação). Se a gravação falhar, a mensagem sai e o texto volta ao campo. **Enquanto a mensagem está a caminho ela não responde a toque** (sem menu, reações nem ações). Só vale para texto escrito na barra; foto, GIF, arquivo, localização e áudio seguem como antes. O spinner vem do fork do ExyteChat (PR 9 de lá).

### Alterado
- **Menos notificações fantasma, até a Apple liberar o push filtering.** Sem essa permissão, todo push de alerta virava uma notificação visível ("New Message / New Message?", com som) mesmo quando o app decidia não notificar. Agora a extensão de notificação entrega no lugar um **aviso passivo** (sem som, sem banner, sem texto, com o nome do app como título) e o remove quando consegue: ao fim da extensão, no próximo push e ao abrir o app. Funciona junto com o patch do servidor (push em segundo plano para o que não é importante e um collapse id nos alertas), que já está no ar. Quando a Apple liberar a permissão, basta mudar `ISACLOUD_HAS_PUSH_FILTERING` para `1`. **Ainda não testado no aparelho com o servidor**: ver se o iOS respeita o aviso passivo e se ele some sozinho. Como reverter: `docs/fpush/README.md`. (Estava no build 39, enviado só ao TestFlight; o 40 o inclui.)

## 0.0.1 (build 39) — 28/10/2026

### Alterado
- **Menos notificações fantasma, até a Apple liberar o push filtering.** Sem essa permissão, todo push de alerta virava uma notificação visível ("New Message / New Message?", com som) mesmo quando o app decidia não notificar. Agora a extensão de notificação entrega no lugar um **aviso passivo** (sem som, sem banner, sem texto, com o nome do app como título) e o remove quando consegue: ao fim da extensão, no próximo push e ao abrir o app. Funciona junto com o patch do servidor (push em segundo plano para o que não é importante e um collapse id nos alertas), que já está no ar. Quando a Apple liberar a permissão, basta mudar `ISACLOUD_HAS_PUSH_FILTERING` para `1`. **Ainda não testado no aparelho com o servidor**: ver se o iOS respeita o aviso passivo e se ele some sozinho. Como reverter: `docs/fpush/README.md`.

## 0.0.1 (build 38) — 28/10/2026

### Corrigido
- **Convite por link ou QR (`xmpp:…?roster;preauth=…;ibr=y`): quem convidou agora entra na lista de contatos de quem cria a conta.** Num app sem contas, o link abre o registro com o servidor e o convite; depois do registro o app adiciona quem convidou (com o token do convite) e abre a conversa com essa pessoa. Antes ele dependia de uma tela "Adicionar contato" que, depois do registro, não aparecia (visto no Monal.alpha). Testado de ponta a ponta com o `isacloud.im` num simulador sem contas. Num app que já tem conta, o link de contato continua abrindo a tela "Adicionar contato" (ou a conversa, se a pessoa já está na lista).

### Alterado
- **A tela "Convidar para o isaCloud" mostra só o link da página de convite** (QR e compartilhar), como antes do build 37: as duas abas "Pelo site" e "No aplicativo" saíram, porque a página de convite do servidor passou a oferecer os dois caminhos (registrar pelo aplicativo ou pelo site).

## 0.0.1 (build 37) — 28/10/2026

### Adicionado
- **Convite com duas abas.** A tela "Convidar para o isaCloud" tem agora **Pelo site** (o QR e o link de compartilhar do site, como era) e **No aplicativo** (o QR e o link `xmpp:` que abre a criação de conta direto no isaCloud e, depois, adiciona quem convidou). A aba do aplicativo avisa que quem recebe precisa ter o isaCloud instalado. As abas só aparecem quando o servidor devolve os dois links; sem mudança no servidor.

### Alterado
- **A bolinha de não lidas da lista de Conversas é vermelha ou cinza.** Vermelha: conversa 1:1 não silenciada; grupo ou canal com todas as notificações ativas; grupo ou canal em "só menção" com menção a você nas não lidas. Cinza: conversa 1:1 silenciada; grupo ou canal silenciado; "só menção" sem menção. Silenciado sempre vence, mesmo com menção. A menção segue a regra das notificações (seu apelido na sala, nome de exibição, parte local do endereço ou o endereço completo) e é procurada nas 500 mensagens não lidas mais novas.

### Corrigido
- **O app podia ser fechado pelo iOS ao tocar num resultado da busca em mensagens** (visto num iPhone XR com iOS 18, no build 33). O pulo até a mensagem carrega até 3.000 mensagens, e a lista refazia a detecção de links de cada uma na thread principal, a cada comparação. Agora a detecção usa um cache, calculado em segundo plano antes de inserir as mensagens, e o resultado na tela é o mesmo.

## 0.0.1 (build 36) — 28/10/2026

### Adicionado
- **Encaminhar mídia.** A ação **Encaminhar…** do toque longo agora também aparece em foto, vídeo, áudio, GIF e arquivo (que não tenham sido retirados nem falhado). Vale a mesma folha de destinos do texto (até 5, sem o autor original, inclui as próprias notas). Se a mídia ainda não foi baixada, o app baixa sozinho (aparece "Encaminhando…"). Para cada destino o arquivo é **enviado de novo**, no servidor da conta do destino e com a criptografia do destino (o endereço com a chave nunca é copiado); só depois do envio do arquivo saem, uma logo após a outra, a linha "➦ 📷 Encaminhado" (o emoji muda: 📷 foto, 🎥 vídeo, 🎤 áudio, 🎞️ GIF, 📎 arquivo) e a mídia. Um destino que falha é pulado e aparece num aviso; os outros seguem. O rótulo sozinho também aparece em negrito e branco, como o do texto.

### Alterado
- **A hora das fotos e dos vídeos fica embaixo do balão, fora da imagem**, do lado da mensagem e com o cadeado se for criptografada, como já era nos GIFs (mudança no fork do ExyteChat, PR 8). Mensagem com legenda e a prévia de uma resposta ficam como eram.

### Corrigido
- **Encaminhar para uma conversa que não estava na lista** (inclusive as próprias notas de outra conta e uma conversa arquivada) agora coloca a conversa de volta na lista, no lugar da hora do envio. Valia também para o encaminhar de texto.
- **O app podia fechar ao abrir uma conversa no momento em que chegava uma mensagem nova** (visto uma vez no iOS 18.6): a mesma mensagem entrava duas vezes na lista e o ExyteChat aborta com ids repetidos. Agora uma mensagem já mostrada não entra de novo.

## 0.0.1 (build 35) — 28/10/2026

### Corrigido
- **O título das telas "Adicionar contato ou canal" e "Convidar para o isaCloud" sumia ao entrar, sair e entrar de novo (iOS 27).** O título agora também é colocado na barra de navegação à mão, e as duas telas usam `navigationTitle` no lugar da API antiga `navigationBarTitle(_:displayMode:)`. Testado nos simuladores do iOS 18.6 e do iOS 27.

## 0.0.1 (build 34) — 28/10/2026

### Adicionado
- **Encaminhar mensagem de texto.** No menu da mensagem (toque longo) há a ação **Encaminhar…**, que abre uma folha com contatos, grupos, canais e as suas próprias notas, com busca por nome ou endereço e a conta indicada quando há mais de uma. Dá para escolher até 5 destinos por vez; canais e grupos onde você não pode escrever aparecem apagados, com o aviso "Você não pode escrever aqui". A mensagem sai como sua, com a criptografia do destino, sem o autor original, e começa com a linha "➦ Encaminhado" (em negrito e branco no seu balão; a lista de Conversas mostra o rótulo e o texto numa linha). Em outros aplicativos a linha aparece como texto comum. Mídia (foto, vídeo, áudio, arquivo) ainda não pode ser encaminhada.

## 0.0.1 (build 33) — 28/10/2026

### Adicionado
- **Busca nas mensagens.** Na barra de busca da tela Conversas, duas abas fixas: **Nomes** (contatos, grupos e canais, como antes) e **Mensagens**. A busca em mensagens acha as palavras (a partir de 2 letras) pelo começo, sem diferenciar acento nem maiúscula, e mostra, da mais nova para a mais antiga, o nome da conversa, quem escreveu, a data (a hora, se for de hoje), um trecho com as palavras em negrito e, com mais de uma conta, a conta. Tocar num resultado abre a conversa já rolada até a mensagem, no meio da tela (se ela estiver a mais de 3.000 mensagens do fim, a conversa abre nas mais novas). Mensagens de arquivo (a URL leva a chave do OMEMO), apagadas e retiradas não entram, nem as de contas desligadas. Na primeira abertura depois da atualização o app cria o índice de busca (uns 3 segundos com 133 mil mensagens no iPhone); depois ele é mantido a cada mensagem.

### Corrigido
- **Tocar num resultado da busca (inclusive na aba Nomes) não abria a conversa no iOS 27.** A busca ainda estava fechando quando o app tentava abrir a conversa. Agora a conversa abre quando a busca termina de fechar.

## 0.0.1 (build 32) — 27/10/2026

### Alterado
- **Mudanças de banco do isaCloud numa escada própria de migrations.** Os três passos que o isaCloud acrescentou à escada do Monal com os números 7.014 a 7.016 (dias de histórico dos canais, "hats" e avatares de quem não é contato) passam a ter versão própria (`isacloud_dbversion`) e rodam depois das migrations do Monal. Assim as próximas migrations do Monal, que vão usar esses números, não são puladas nos nossos bancos. Na primeira abertura, o banco que já estava em 7.014 a 7.016 tem a versão do Monal devolvida a 7.013 (as mensagens e as tabelas continuam como estão). Testado em cópias dos bancos do simulador, do TestFlight e do Monal Beta (133 mil mensagens, versão 6.407).
- **A SQLite do app agora tem o módulo de busca de texto (FTS5).** O pacote `sqlite3-package` do Monal repassa uma lista fixa de opções e deixava o FTS5 desligado; o app passa a usar o fork `isaitgirl/sqlite3-package` (branch `isaCloud`) com `ENABLE_FTS5` ligado. É a base para a futura busca em mensagens; por enquanto nada aparece na tela.

### Corrigido
- **O spinner da lista de conversas podia ficar preso.** Quando as transferências de arquivo terminavam depois de as contas já estarem ociosas, o spinner não era atualizado e só sumia na próxima mudança de estado de uma conta ou ao voltar para o app. Agora ele também é atualizado quando as transferências terminam.

## 0.0.1 (build 31) — 27/10/2026

### Alterado
- **Menu "+" de Contatos num painel mais largo.** Os itens ("Adicionar contato ou canal", "Convidar para o isaCloud", "Adicionar via QRCode", "Criar grupo" e "Listar canais") aparecem num painel próprio, de 310 pt, com cada texto em uma linha, em vez do menu do sistema, que quebrava os textos mais longos em duas linhas. Fonte um ponto menor que a do texto normal.
- **Convite e leitura de QR code saíram da tela de adicionar e foram para o menu "+".** "Convidar para o isaCloud" (ícone de compartilhar, rosa) abre uma tela que cria o convite e mostra o QR code, a validade e o botão "Compartilhar link do convite"; com mais de uma conta cujo servidor aceita convites, há um seletor de conta. "Adicionar via QRCode" (câmera, rosa) abre o leitor. A tela de adicionar contato ou canal ficou só com o campo, sem os dois ícones do topo, e voltou a se chamar "Adicionar contato ou canal".
- **Texto de ajuda da tela de adicionar:** "Informe o endereço do contato ou do canal que você quer adicionar, no formato nome@dominio.tld." O item do menu agora diz "Adicionar contato ou canal".

### Corrigido
- **O spinner não estica mais a bolha de vidro dos botões do topo (iOS 26 em diante).** Na lista de conversas, o spinner de sincronização dividia a bolha com o botão de contatos; na janela de mensagem, o do carregamento do histórico e do envio de arquivo dividia a bolha do telefone e do cadeado. Em ambos a bolha esticava e encolhia quando o spinner entrava e saía; agora o spinner fica solto, sem bolha.

## 0.0.1 (build 30) — 27/10/2026

### Adicionado
- **Responder a foto, vídeo, áudio, arquivo e localização** (PR do Jerônimo, solução temporária). O gesto de puxar o balão e o "Responder" do menu passam a valer para mensagens sem texto, e a resposta cita um rótulo curto com emoji: `> 📷 Foto`, `> 🎥 Vídeo`, `> 🎤 Mensagem de áudio`, `> 📎 Arquivo: nome.pdf`, `> 🎞️ GIF` e `> 📍 Localização` (em grupos e canais o autor vem antes). Não mostra a miniatura nem leva à mensagem original: isso depende do XEP-0461 e do XEP-0428, que o Monal ainda não implementou (issue `monal-im/Monal#1671`).

### Corrigido
- **Lista de mensagens voltou a rolar quando o dedo começa em cima de um balão (iOS 27).** O gesto de responder disputava o toque com a rolagem. No iOS 18 em diante ele passou a ser um gesto do UIKit que só começa quando o dedo vai para a direita (PR do Jerônimo, no fork do ExyteChat e no app).
- **Menu da mensagem cortado com o teclado aberto.** Ao fazer o toque longo numa mensagem com o teclado levantado (depois de responder, por exemplo), o menu era montado no espaço acima do teclado e virava uma rolagem, com as ações cortadas; com foto ou link era pior. Agora ele usa a altura da janela e aparece inteiro.

## 0.0.1 (build 29) — 27/10/2026

### Corrigido
- **Avatar de canal de outro servidor não aparecia.** O avatar de uma sala só era buscado quando o hash chegava numa presença da própria sala; alguns servidores (visto com `isadora@xmpp.social.br` e o canal `prosody@conference.prosody.im`) não repassam essa presença. Agora o hash também é lido das informações da sala (`muc#roominfo_avatarhash`, como o Conversations faz) e, se a sala não disser nada mas aceitar `vcard-temp`, o app pede o avatar uma vez por execução. A leitura roda ao entrar na sala: um canal já adicionado sem avatar só o ganha depois de sair e entrar de novo (confirmado no TestFlight, build 29).

## 0.0.1 (build 28) — 27/10/2026

### Corrigido
- **Remover uma conta derrubava o app.** Ao remover uma conta, o Monal apagava as mensagens dela e em seguida mandava um aviso geral de atualização; cada mensagem ainda na memória tentava se recarregar do banco, e a asserção "Querying for one single history ID must always yield exactly one result" abortava o app (a conta já estava removida). Agora a mensagem que já não existe é simplesmente ignorada. Visto no isaCloud e no Monal alpha (3 quedas ao remover 3 contas).

## 0.0.1 (build 27) — 27/10/2026

### Adicionado
- **Responder puxando o balão para a direita** (PR do Jerônimo). O balão acompanha o dedo, uma seta de resposta aparece atrás, há uma vibração ao passar do ponto e o balão volta com um bounce; a citação entra no campo de texto, como no "Responder" do menu.
- **Reações no rodapé do balão** (PR do Jerônimo, com o ponto de corte e a preferência feitos em 27/10/2026). As reações aparecem em cápsulas no rodapé do balão, com o número junto do emoji. Quem preferir as bolinhas sobre o canto do balão liga "Reações acima das mensagens" em Configurações → Interface do Usuário → Aparência (desligada por padrão). A modal de quem reagiu usa componentes nativos e os emojis de cada pessoa quebram a linha, nos dois modos.

### Alterado
- **Menu principal (botão do avatar) mais atual.** As seções viram cartões arredondados, como nas telas de Configurações Gerais, e os títulos ("Aplicativo", "Suporte", "Sobre") passam a ficar centralizados na faixa, em caixa mista e semibold, em vez de colados embaixo, em caixa alta e pequenos. Saíram "Avalie o isaCloud" (levava à página do Monal na App Store) e "Enviar um bug" (abria as issues do repositório do Monal); voltam quando o isaCloud tiver página na App Store e um canal próprio de bugs.
- **Citações aninhadas, como no Conversations.** Uma resposta a uma resposta aparece com uma barra dentro da outra (`>>` é uma citação dentro de uma citação, até 7 níveis). Ao responder, a citação da mensagem desce um nível e as linhas que já estão fundas demais ficam de fora, para a resposta não crescer a cada ida e volta.
- **Lista de conversas mais espaçada** (PR do Jerônimo): linhas de 72 pt (86 pt com mais de uma conta), em vez de 60 e 74.

### Corrigido
- **Gesto de responder puxando o balão mais fluido.** O balão deixou de reconstruir a mensagem inteira a cada quadro do arrasto (o estado do arrasto passou para uma view própria), a vibração é preparada antes de ser usada e a citação e o teclado só entram depois da volta do balão (antes disputavam a thread principal com a animação).
- **Banner amarelo "Temporary failure to enter Group/Channel" voltava para o canal `discuss@conference.conversejs.org`.** O silenciamento do build 20 cobria a falha ao entrar pela presença e o timeout de entrada, mas não a falha temporária da consulta de informações da sala (`disco#info`, também `remote-server-timeout`), que seguia mostrando banner a cada tentativa. Agora esse caminho também só vai para o log (a tela que espera a sala continua recebendo o erro).

## 0.0.1 (build 26) — 26/10/2026

### Adicionado
- **Avatares de quem não é contato em grupos e canais.** Quem marcou "Foto Visível para Todos" agora aparece com a foto nas mensagens e na lista de participantes de grupos e canais, mesmo sem ser seu contato; quem não marcou continua com as iniciais. O app só busca a foto quando o hash da presença muda, guarda cada imagem uma vez e, quando a foto não está disponível, tenta de novo depois de 1 h, 6 h e 24 h.

## 0.0.1 (build 25) — 26/10/2026

### Alterado
- **Menu "+" de Contatos mais curto.** "Adicionar novo contato" virou "Adicionar contato", "Criar grupo de contatos" virou "Criar grupo" e "Canais públicos" virou "Listar canais" (a tela que abre continua com o título "Canais públicos").
- **Grupos privados sem o endereço na lista de Contatos.** O endereço de um grupo privado é um texto aleatório e não diz nada a quem usa; agora só aparece nos detalhes do grupo. Contatos e canais seguem iguais.

## 0.0.1 (build 24) — 26/10/2026

### Corrigido
- **Popup "Desativar criptografia?" cortado no iOS 27.** Agora é um diálogo preso ao cadeado, inteiro e legível.

### Alterado
- **Cadeado nos grupos e canais.** No grupo, o cadeado rosa só mostra o estado (a criptografia se muda nos detalhes do grupo); no canal, duas setas (ida e volta) com um cadeadinho rosa indicam a criptografia em trânsito. Nenhum dos dois tem ação, e tocar neles não faz mais o chat subir até o início.

## 0.0.1 (build 23) — 26/10/2026

### Adicionado
- **Várias contas: de qual conta é cada conversa.** Com duas ou mais contas ativadas, a lista de conversas mostra o JID da conta logo abaixo do nome do contato, grupo ou canal, e a lista de Contatos mostra a conta de cada um. Com uma conta só, nada muda.

## 0.0.1 (build 22) — 26/10/2026

### Adicionado
- **Várias contas: avatares na lista e no botão.** Em Configurações, cada conta mostra o avatar dela no lugar do check; a conta desativada aparece esmaecida, com uma marca de pausa. No botão do avatar da tela principal, com mais de uma conta ativada aparecem **dois avatares sobrepostos** (a primeira conta da lista na frente) e, com mais de duas, um selo "+N". Antes o botão mostrava só a foto da conta que o app abriu primeiro. O botão também atualiza assim que uma conta é adicionada, mesmo que ela ainda não tenha avatar.

## 0.0.1 (build 21) — 26/10/2026

### Adicionado
- **Pedidos de contato bem à vista.** O ícone de Contatos na tela principal ficou um pouco maior e ganhou um selo preto com o número de pedidos em branco ("9+" a partir de dez). Na tela de Contatos, os pedidos aparecem **no topo da lista**, com avatar, nome e os botões **Aceitar** e **Recusar**; o menu "…" tem "Abrir Conversa" e "Recusar e Bloquear". Aceitar ou recusar não sai da tela. Antes era preciso tocar no "+" e em "Adicionar contato" para ver o pedido. O "+" da tela de Contatos não tem mais bolinha. No iOS 26 em diante, o avatar da conta no canto de cima à esquerda não tem mais a bolha de vidro em volta: o avatar redondo (44 pt) ocupa todo o espaço do botão. O box de pedidos também saiu da tela "Adicionar contato".

## 0.0.1 (build 20) — 26/10/2026

### Adicionado
- **Reagir pela modal de reações** (do Jejê). A modal de quem reagiu agora tem **uma linha por pessoa**, em ordem alfabética, com os emojis dela à direita (faixa que rola quando não cabem). A linha **"Você" é sempre a primeira**, mesmo sem reações: tocar num emoji seu remove a reação, e o **"+"** abre o teclado de emojis do sistema para adicionar outra. A modal acompanha as mudanças enquanto está aberta. No balão das mensagens de outras pessoas, o selo de contagem não fica mais coberto pelo balão vizinho. Mudança nº 4 do fork do ExyteChat (revisão `3b4801b`). Não testado no iOS 18 nem em iPhone real pelo autor.

### Alterado
- **Menos banners de aviso.** Falhas de fundo que não impedem o uso (por exemplo "Falha temporária ao entrar no Grupo/Canal: ... remote-server-timeout", quando o servidor de outro domínio não responde) não mostram mais o banner amarelo; o timeout de entrada em sala deixou de ser um erro grave (sem banner vermelho e sem notificação com som). O mesmo aviso não grave da mesma conta aparece no máximo uma vez a cada 10 minutos. Os erros continuam no log. Quando você mesmo adiciona um canal, o erro continua aparecendo na tela de adicionar.

## 0.0.1 (build 19) — 26/10/2026

### Corrigido
- **Crash ao abrir o app logo depois de uma notificação (iOS 27).** O app caía na abertura, em `ActiveChatsViewController showWarningsIfNeeded` ("Connected xmpp* object for accountID is nil!"), e depois pedia para enviar o relatório. Causa: ao abrir o app com a extensão de notificações ainda rodando, `willFinishLaunching` espera a extensão num run loop aninhado; nesse tempo o UIKit monta a tela inicial, que pergunta pelas contas antes de `didFinishLaunching` criá-las. Agora a tela só adia os avisos (servidor sem MAM ou sem Stream Management) até as contas existirem. Visto 4 vezes em 26/10/2026 em dois iPhones com iOS 27.0.1 (builds 9 e 18).

### Corrigido
- **Foto de perfil: mudar só a visibilidade não reenvia mais a foto.** Antes, ligar ou desligar "Foto Visível para Todos" reenviava a foto inteira, e o servidor ainda recusava a primeira tentativa ("precondition not met"), então a foto subia duas vezes (~40 s em um servidor que limita o cliente a 3 kB/s). Agora o app só troca o modelo de acesso dos nós (uns 0,1 s) e só publica a foto se ela ainda não existir no servidor. Ao trocar a foto e a visibilidade juntas, a visibilidade vai primeiro.

## 0.0.1 (build 18) — 26/10/2026

### Adicionado
- **Quem reagiu.** Tocar nas reações de uma mensagem (ou de um GIF) abre uma lista com quem reagiu e com qual emoji, com filtro por emoji ("Tudo" e um chip por emoji), e o nome "Você" para a sua reação. O balão agora mostra **um círculo por emoji**, com um selo de contagem no canto de cima quando mais de uma pessoa reagiu (antes eram um círculo por reação). A lista que aparecia acima do menu do toque longo saiu. Feito pelo Jerônimo, no fork do ExyteChat (revisão `60e5f56`, mudança nº 4 em `docs/exytechat-fork.md`) e no app, com 8 testes novos do agrupamento.

## 0.0.1 (build 17) — 26/10/2026

### Alterado
- **Menu da mensagem (reações, responder, copiar...) abre bem mais rápido.** O toque longo passou de 0,5 s para 0,3 s e a animação do menu de 0,3 s para 0,15 s (antes o menu ficava completo uns 0,5 s depois do toque longo disparar; agora uns 0,25 s). Vale também para os GIFs. A mudança do toque longo está no fork do ExyteChat (`isaitgirl/ExyteChat`, branch `isaCloud`, revisão `9f4e34e`; ver `docs/exytechat-fork.md`). Se o menu abrir sem querer ao rolar a conversa, o valor está em `UIList.swift` (fork) e em `GifMessageBubble`.

## 0.0.1 (build 16) — 26/10/2026

### Adicionado
- **Apelido por grupo e canal.** Nos detalhes do grupo ou canal, "Nome de Exibição" troca o seu apelido só naquela sala; o nome de exibição da conta não muda e as salas novas continuam entrando com ele. Mostra erro traduzido quando o apelido já está em uso. O apelido vai para o bookmark da sala e os outros aparelhos da conta seguem a troca. "Usar o Nome da Conta" volta ao padrão. Testado nos simuladores iOS 18.6 e iOS 27 com dois aparelhos; conferido também no iPhone, no canal e em grupo privado.

### Alterado
- Na tela do apelido, o título e a linha dos detalhes usam "Nome de Exibição" (igual à tela de conta) e o atalho "Usar o Nome da Conta" ficou pequeno e em preto, para o "Salvar" ser o botão de destaque.
- Removido o código temporário de medição do atraso de envio que estava nos builds 13 a 15 (gravava um arquivo de log no aparelho). O atraso de ~1 s segue sem causa achada; ver `docs/decisoes.md`.

### Corrigido
- Troca de apelido de uma sala já entrada não trata mais o erro do servidor como "falha ao entrar", que apagava a sala dos favoritos e dos bookmarks.

## 0.0.1 (build 15) — 26/10/2026

### Corrigido
- **Foto Visível para Todos**: a chave agora mostra o que está no servidor (antes valia o que estava gravado em cada aparelho, e simuladores e iPhone discordavam). Ao salvar uma mudança de visibilidade, a foto é publicada de novo com a visibilidade escolhida, o que também cria os nós de avatar se não existirem.
- **Foto nos canais**: depois de trocar ou apagar a foto, o app reenvia a presença (inclusive para as salas), para os outros clientes verem o avatar nos canais. Conferido com um usuário que não tem a conta no roster.

## 0.0.1 (build 14) — 25/10/2026

### Adicionado
- **Foto Visível para Todos**: nova chave em Editar Conta para escolher quem vê a foto da conta. Desligada (padrão), só contatos veem; ligada, qualquer pessoa vê, como no Conversations. Mudar só a chave reconfigura os nós de avatar no servidor, sem republicar a imagem. O nome de exibição continua visível só para contatos. Conferido nos simuladores (linha, tradução e gravação da escolha); a mudança no servidor ainda precisa ser conferida com uma conta que não seja contato.

### Corrigido
- GIFs enviados e recebidos agora têm o mesmo que as outras mensagens: foto de quem enviou ao lado (também em conversas 1:1), horário com cadeado abaixo, ícone de status nos seus GIFs, reações exibidas no GIF e menu de toque longo para reagir, responder e excluir. O balão dos GIFs é próprio do app e tinha ficado sem essas partes.

### Alterado
- Chaves (seletores) das telas de ajustes com mais folga na margem direita, alinhadas com as setas e o separador; no iOS 27 elas encostavam e saíam da borda da tela (`MLSwitchCell.xib`, margem de 8 para 26 pt).

## 0.0.1 (build 13) — 25/10/2026

### Alterado
- Citações nas respostas agora têm **uma barra vertical contínua** à esquerda do trecho citado, em vez de um `|` por linha. Vale para linhas que quebram sozinhas e para citações de várias linhas, nos balões cinza e rosa. É feito num fork próprio do ExyteChat (ver `docs/exytechat-fork.md`).
- Ícones de status das mensagens enviadas maiores: de 10 para 16 pt, ainda alinhados pela base do balão. Convenções na seção abaixo.

### Corrigido
- Mensagem que o servidor recebeu, mas ainda sem confirmação de entrega, ficava sem nenhum ícone (a imagem do estado "enviada" do ExyteChat é vazia). Agora mostra um círculo vazado cinza com um check cinza dentro, desenhado no app.

### Convenções dos ícones de status

Aparecem ao lado das mensagens que você enviou, na base do balão. Todos são redondos e do mesmo tamanho; cinza significa "ainda não chegou ao aparelho de quem recebe", rosa significa "chegou".

| Ícone | Estado | Significado |
|---|---|---|
| Relógio cinza | Enviando | A mensagem está no app, mas o servidor ainda não confirmou o recebimento. |
| Círculo vazado cinza com check cinza | Servidor recebeu | O servidor confirmou (XEP-0198). É o estado final em canais e em contatos cujo cliente não envia confirmação de entrega. |
| Círculo vazado rosa com check rosa | Entregue | O aparelho de quem recebe confirmou a chegada (recibo de entrega, XEP-0184). |
| Círculo rosa cheio com check branco | Lida | Quem recebeu marcou como lida (marcador de leitura, XEP-0333). Em grupos privados vale quando um participante marca. |
| Exclamação vermelha | Erro | O servidor ou o destinatário devolveu erro e a mensagem nunca foi confirmada como entregue. |

Outros indicadores: o cadeado antes do horário mostra que a mensagem foi criptografada com OMEMO (sem cadeado, foi em texto aberto); a cápsula "Enviando..." acima do campo de texto é só para envio de arquivo, foto ou GIF.

## 0.0.1 (build 12) — 25/10/2026

### Corrigido
- GIF recebido em grupo ou canal aparecia solto: sem a bolinha com a foto ou inicial de quem enviou e sem o nick. Agora vem num balão cinza com o nick no topo, e a foto (ou inicial colorida) ao lado, como as outras mensagens de outras pessoas; seus próprios GIFs e os de conversa 1:1 continuam sem balão, como as outras imagens.

## 0.0.1 (build 11) — 25/10/2026

### Corrigido
- Chat deixado aberto não mostrava as mensagens que chegaram enquanto o app estava em segundo plano (o iOS grava as mensagens de uma notificação num processo à parte, e a tela só relia o banco ao ser reaberta). Ao voltar ao primeiro plano, a conversa aberta passa a buscar no banco as mensagens que faltam. Conferido nos simuladores iOS 18.6 e iOS 27.

## 0.0.1 (build 10) — 25/10/2026

### Alterado
- Anexar fotos e vídeos usa o seletor do sistema (`PHPicker`), com várias seleções, álbuns e busca. O seletor da biblioteca ExyteMediaPicker deixa de ser usado no chat.
- Textos dos pedidos de permissão (fotos, câmera, localização e microfone) traduzidos para o português (`InfoPlist.strings` do isaCloud, criado no passo de mesclagem das traduções).

### Corrigido
- Seletor de fotos do chat não rolava no iOS 27: o gesto de seleção por arrasto da biblioteca roubava a rolagem da grade "Fotos". O seletor do sistema não tem o problema (conferido no iOS 18.6 e no iOS 27).
- Adicionar contato ficava em "Adicionando..." para sempre quando o cliente da pessoa não respondia à consulta de tipo de JID (o servidor entrega a consulta ao cliente de quem está online). Passou a valer "conta" depois de 10 segundos sem resposta e o fluxo segue.

## 0.0.1 (build 9) — 25/10/2026

### Corrigido
- Crash ao abrir um canal cujo histórico tem arquivo recebido sem o registro de informações do arquivo no banco (visto no build 8, iOS 18.7, ao abrir um canal de pets). O registro agora é criado vazio na hora, em vez de derrubar o app. A causa de o registro faltar não foi determinada.

## 0.0.1 (build 8) — 25/10/2026

Reúne também o que entrou nos builds 6 e 7. O build 7 pode travar ou cair ao abrir no iOS 27 com muita coisa para sincronizar; use o 8.

### Adicionado
- Número de membros (grupos) e de participantes (canais) ao lado de "Membros do Grupo" e "Participantes do Canal" nos detalhes, e em fonte pequena abaixo do nome no topo do chat.
- Na lista de membros do grupo, a sua própria conta aparece primeiro (sem link de perfil, seletor de afiliação nem remoção).
- Aviso no seletor de histórico do canal: a mudança vale na próxima vez que o app se reconectar ao canal.

### Alterado
- Avatar da conta na tela inicial maior (40 pt) no iOS 26 ou mais novo.
- Barra superior do chat no iOS 26 ou mais novo: o indicador de carregamento só ocupa espaço enquanto carrega (a bolha de vidro deixou de ficar larga), cadeado e telefone voltam ao rosa do isaCloud, e o cadeado aberto de canais públicos fica cinza (vermelho só onde o botão funciona).
- Citações em respostas: cada linha da mensagem original vira uma linha de citação, e linhas longas quebram com a barra `│` em cada linha visual.
- Textos dos detalhes de grupo, canal e contato em Title Case, com traduções em português: "Fixar Conversa", "Mídia Compartilhada", "Arquivos Compartilhados", "2 Dias", "Histórico ao Conectar", "Notificar Apenas Quando Mencionado" e outros.
- Notificações: canais em "só menções" deixam de notificar toda mensagem (um nome vazio casava com qualquer texto).

### Corrigido
- iOS 27: o app abre (ciclo de vida por cenas), conecta a conta e atualiza as conversas; a tela inicial recupera o layout (busca abaixo do título, sem bolha vazia).
- Lista de canais públicos que ficava carregando para sempre (a conta não conectava; também ganhou limite de 20 s e mensagem de erro).
- Crash ao abrir no iOS 27 causado pelo vigia de travamento do coletor de crashes; o vigia fica desligado no iOS 27 ou mais novo.
- Travamento ao abrir o app enquanto as contas sincronizam: o aviso de "primeiro plano" no início não espera mais as filas.
- Crash ao sincronizar quando o botão de carregamento da barra saía da tela.
- Chat aberto recebendo, no mesmo momento, mensagens de um dia novo e de um dia já exibido (causava erro de atualização da lista); a mistura agora entra em duas etapas. Ainda não reproduzido em teste, então é uma correção por hipótese.

### Conhecido
- Barra de citação por linha (e não uma única barra vertical): ver o roadmap, em "Por avaliar".
- Notificações "New Message / New Message?" no app de produção: dependem da entitlement de push filtering, pedida à Apple (ver "Pendências" no `CLAUDE.md`).

## 0.0.1 (build 5) — 24/10/2026

### Adicionado
- Busca de nomes na tela inicial: contatos, grupos e canais pelo nome, com resultado que abre a conversa.
- Avatar redondo da conta no botão de perfil, atualizado quando a foto muda (aqui ou em outro app com a mesma conta).
- Colar imagem da área de transferência pelo clipe, com aviso quando não há imagem.
- Cápsula "Enviando..." e spinner no topo ao enviar arquivo.
- Autocompletar de menções (`@`) em grupos e canais, com os participantes online.
- Citação em texto ao responder ("Responder" no menu de mensagens).
- Botão "Clear share sheet queue" na tela de debug.
- Lista de domínios do isaCloud compartilhada entre criação de conta e convites.

### Alterado
- Sincronização inicial de canais públicos: 2 dias por padrão, com a opção "2 days" no seletor.
- Compartilhar pelo iOS: folha de compartilhar em rosa, com textos do isaCloud; esquema de abertura separado por build.
- Executável do app renomeado para `isaCloud`; bundle e módulo Swift mantidos.
- Títulos das telas Conversas e Contatos inline; barra de busca de Contatos sempre visível.
- Endereços de crash e contato (`sysadmin@isacloud.cc`); links de Sobre, FAQ e Privacidade apontam para `isacloud.com.br`.
- Identificação do cliente para o servidor e rótulo das notificações passam a dizer "isaCloud".
- Convites: sem landing do servidor, um domínio do isaCloud monta a página `/register?t=`; os outros recebem o link `xmpp:`.

### Corrigido
- Foto recebida aparece na conversa aberta sem precisar sair e entrar.
- Crash ao trocar o avatar pelo iPhone (atualização do botão de perfil fora da thread principal).
- Mensagens em alguns menus (Copiar, Editar, Retrair, Moderar, Excluir localmente, Reenviar) passam a ter tradução.

### Conhecido
- Travamento na sincronização inicial de canais grandes: ver a seção "Pendências técnicas" do roadmap.

## Builds anteriores (TestFlight)
- Build 6 e 7: ver o início da seção do build 8.
- Build 1 a 4: primeiros envios ao App Store Connect, com as funções de caixa de mensagem, GIF, hats, busca de canais e compartilhamento em desenvolvimento.
