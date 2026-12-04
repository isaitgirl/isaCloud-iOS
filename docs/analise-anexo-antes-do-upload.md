# Análise: anexo na conversa antes do upload, com "Enviar novamente"

04/12/2026. Só análise, nada implementado.

## O pedido

Ao enviar foto, GIF, vídeo, áudio, figurinha ou documento, o balão aparece **na hora** na conversa, com o arquivo preparado localmente e o spinner de "enviando". Se o envio falhar por comunicação (elevador, troca de rede), o balão fica com o "!" e o toque longo oferece **"Ver erro"** e **"Enviar novamente"**, como já acontece com as mensagens de texto com erro.

## Como funciona hoje

- `ChatView.uploadAndSendFile` (`Monal/Classes/ChatView.swift`) faz tudo em sequência: comprime (foto/vídeo), confere o limite do servidor, chama `MLFiletransfer.uploadFile` e **só depois** chama `sendMessageAndAddToHistory` com a URL. Ou seja, **a mensagem só nasce no banco depois que o upload terminou**.
- Enquanto isso, a única pista é o spinner da barra de cima (`inputModel.isUploading`) e o "Preparando N de M".
- Se o upload falha, aparece a cápsula vermelha "Não foi possível enviar. Tente de novo!" por alguns segundos e **o anexo some** (o arquivo temporário é apagado). Essa foi a solução provisória do build em que o aviso entrou; o próprio CHANGELOG já registrava "criar o balão antes do upload, com spinner e Reenviar" como a alternativa completa, deixada para depois.
- O upload (`MLFiletransfer.internalTmpFileUploadHandler` → `xmpp.requestHTTPSlotWithParams`) precisa da conexão XMPP viva para pedir o slot (XEP-0363) e de rede para o PUT HTTP. Sem conexão, falha na hora ou no meio.
- A mensagem de arquivo guardada no banco tem como `messageText` a **URL** do servidor (para OMEMO, a URL `aesgcm://…#iv+chave`). O cache local do arquivo é calculado **a partir da URL** (`calculateCacheFilePathForNewUrl`), e é assim que o balão acha a miniatura (`getFileInfoForMessage`).
- "Enviar novamente" (`case .resend` no `ChatView`) limpa o erro e reenvia o **mesmo texto** com o mesmo id (`account.sendMessage(..., isUpload:)`). Para um arquivo, isso reenvia **a URL já existente**: não refaz upload. Serve para a stanza que falhou, não para o upload.
- Texto já tem o comportamento desejado: `sendTextAtOnce` mostra o balão pendente na hora; sem conexão a stanza fica na fila do Stream Management e sai quando a conexão volta; mensagem presa por mais de 1 min na abertura vira falha (`markStaleOutgoingMessagesAsFailedBefore`) com "Enviar novamente".
- Já existe uma fila persistente parecida: a **outbox do compartilhamento** (`DataLayer addShareSheetPayload` / `sendAllOutboxes` no `MonalAppDelegate.m`). Ela guarda o arquivo, espera a conta ficar pronta (até 30 s), faz o upload e só então cria a mensagem. Não mostra o balão antes nem tem "Enviar novamente", mas mostra que a peça "fila de upload fora da tela" é viável no código atual.

## O que muda de verdade

O ponto difícil não é o balão: é que hoje **toda mensagem de arquivo pressupõe uma URL**. Um anexo que ainda não subiu é uma mensagem de arquivo **sem URL**, e vários lugares leem o `messageText` como URL ou o cache pela URL:

| Lugar | O que precisa |
|---|---|
| Balão (`ChatViewMessage.attachments`, miniatura, player de vídeo/áudio) | Ler do arquivo local enquanto não houver URL |
| Status do balão (`status`) | `.sending` enquanto sobe; `.error` quando falhou (já existe) |
| Menu do toque longo | "Enviar novamente" refaz o **upload** quando não há URL; "Ver erro" com texto próprio ("Sem conexão no envio do arquivo") |
| `MLFiletransfer` (download automático, `getFileInfo`, hardlink em Documentos) | Ignorar mensagem sem URL (senão tenta baixar "nada") |
| Lista de conversas, notificações, busca | Mostrar "📷 Foto" etc. sem depender da URL |
| Responder/citar, encaminhar, editar, apagar para todos | Bloquear enquanto não enviada (como já é com o texto pendente) |
| `markStaleOutgoingMessagesAsFailedBefore` | Continua valendo: upload interrompido por crash vira falha com "Enviar novamente" |
| Depois do upload | Trocar `messageText` pela URL, mover o arquivo para o cache calculado pela URL e enviar a stanza **com o mesmo messageId** |

## Caminhos

### A. Balão local, sem gravar no banco antes (leve)

Igual ao `sendTextAtOnce`: um `ChatViewMessage.pending` de arquivo, que aponta para a cópia local. Spinner até subir; quando sobe, a mensagem real é criada e o balão a adota (`adopt`). Se falhar, o balão fica com "!" e o menu oferece "Ver erro", "Enviar novamente" (refaz o upload) e "Excluir".

- **Bom:** não mexe no banco nem no `MLFiletransfer`; não vaza mensagem sem URL para a lista, notificações e busca; reaproveita o padrão já testado do texto pendente.
- **Limite:** vive só na memória da tela. Sair da conversa, o app ir para o fundo por muito tempo ou ser encerrado **perde o anexo pendente** (dá para devolver ao campo de digitação ao sair, mas não sobrevive a fechar o app). Não tenta de novo sozinho quando a conexão volta, a não ser que a tela continue aberta.
- **Tamanho:** pequeno a médio. ~2–3 dias de implementação mais testes no .dev (provocar a falha no elevador / modo avião).
- **Resolve:** o elevador e a troca de rede *com a conversa aberta*. Não resolve o "vou esquecer de reenviar" se a pessoa sair do app.

### B. Mensagem gravada antes do upload, com fila persistente (completo)

A mensagem de arquivo entra no banco **antes** do upload, com o arquivo copiado para uma pasta de pendentes e um estado "aguardando upload" (coluna nova, com migração). Uma fila no nível do app (não da tela, como a outbox do compartilhamento) sobe o arquivo e, ao terminar, grava a URL, move o arquivo para o cache e envia a stanza com o mesmo id.

- Sem conexão: o balão fica com o spinner e a fila **tenta de novo sozinha quando a conta volta** (no estilo de `sendAllOutboxes`), por um tempo ou número de tentativas; esgotado, vira "!" com "Enviar novamente".
- Sobrevive a sair da conversa e a fechar o app. Responde melhor ao "depois vai esquecer de reenviar".
- **Custo:** todas as linhas da tabela acima. É a parte mais arriscada: mensagem sem URL chegando a lugares que esperam URL (lista, notificação, download automático, hardlink, quote, busca), migração de banco (cuidado com chave nova sem valor, ver C18) e ids que mudam no meio (o ExyteChat aborta com id duplicado).
- Extensão de notificação: não deve subir arquivo (tempo e memória curtos); a fila só roda no app principal.
- Em segundo plano: hoje há só `beginBackgroundTask` (alguns segundos). Upload grande que precisa continuar com o app fechado exigiria `URLSession` em segundo plano, o que é outra frente. Sem isso, a fila retoma quando o app volta.
- **Tamanho:** médio a grande. ~1,5 a 3 semanas com testes, mais alguns dias de observação no .dev.

### C. Por etapas (recomendado)

1. **A primeiro**, já com o "Enviar novamente" refazendo o upload e com nova tentativa automática quando a conta reconecta *enquanto a conversa está aberta*. Ganho imediato para o caso do elevador, risco baixo.
2. **B depois**, se na prática a perda ao sair do app incomodar. O que for feito em A (balão com arquivo local, menu, textos, tradução) é reaproveitado.

## Detalhes que valem para qualquer caminho

- **Compressão** (foto e vídeo 480p) acontece antes do upload. O balão pode nascer já com o arquivo original e o rótulo "Preparando…", ou só depois da compressão. Nascer antes dá a sensação de instantâneo; precisa trocar o arquivo do balão quando a versão reduzida fica pronta.
- **Limite do servidor**: o arquivo grande demais continua sendo barrado antes (não adianta "Enviar novamente"); o erro "maior que o limite" não deve oferecer reenvio.
- **OMEMO**: cada tentativa de upload gera chave nova (a URL `aesgcm` muda). Como a stanza só sai depois do upload, não há duplicata para o outro lado.
- **"Enviar sem criptografia só desta vez"**: a escolha (`plain`) precisa ficar guardada no pendente para o reenvio usar a mesma.
- **Lote de vários anexos**: cada um vira um balão próprio; um que falha não segura os outros.
- **Textos novos de UI** com tradução pt-BR no override do isaCloud, e entradas nos dois changelogs.

## Perguntas para decidir

1. Começamos pelo caminho A (só na tela) ou vamos direto ao B (persistente)?
2. O app deve tentar de novo sozinho quando a conexão volta, ou só pelo "Enviar novamente"?
3. O balão nasce antes da compressão (com "Preparando…") ou depois?
