# Plano: card de resposta dentro do balão (iOS)

Data: 01/12/2026. Referência: Android, commits `aa957879f` e `3e59d37b8` do `isaCloudMessenger`
(`MessageAdapter.bindQuoteCard`/`styleQuoteCard`, análise em `docs/analise-citacao-card.md` de lá).

## Objetivo

- **Resposta de verdade** (a mensagem tem `quotedMessageId`, XEP-0461): a citação inicial vira um
  **card** acima do texto da resposta, igual ao Android.
- **Mera citação** (sem id: mensagem antiga, app sem XEP-0461, citação digitada à mão): continua
  **exatamente como hoje** (citação em linha com barra, ⓘ e balãozinho explicativo).
- **Autor sempre presente na citação enviada**, inclusive em conversa individual (hoje o iOS só
  manda `Nome:` em grupo/canal).

## Visual do card (paridade com o Android)

| Elemento | Valor |
|---|---|
| Forma | `RoundedRectangle(cornerRadius: 8)`, espaçamento interno 8 |
| Barra | 3 de largura, cantos 1,5, altura do conteúdo, 8 de espaço até o texto |
| Autor | negrito, 1 linha, `…` no fim; some se vazio |
| Texto citado | até 3 linhas (`lineLimit(3)`, `…`), fonte um passo menor que a do balão (como `textAppearanceBodySmall`) |
| Miniatura | 42×42, recorte de cantos 6, à direita, 8 de espaço; só foto/GIF/figurinha já no aparelho (`quotePreview`) |
| Largura | `max(citação, resposta)`, com mínimo 200 e teto 280 (pontos) |
| Toque | o card inteiro chama o `onQuoteTap` (salto + brilho que já existem) |

Cores, pelo `userType`:

| Balão | Fundo do card | Barra e autor | Texto citado |
|---|---|---|---|
| Meu (`.current`) | preto a 18% (`Color.black.opacity(0.18)`) | `theme.colors.messageMyText` | `messageMyText` |
| Dos outros (`.other`) | `messageText(.other)` a 8% | `theme.colors.messageMyBG` (a cor do meu balão, rosa por padrão; é o que o Android faz com `message_bubble_outgoing`) | `messageText(.other)` a 70% |

Usar `messageMyBG` evita cor nova no `ChatTheme` e acompanha a cor escolhida em Ajustes > Aparência.

## Parte 1: fork do ExyteChat (`~/projects/isaCloud/ExyteChat`, branch nova a partir da `isaCloud`)

1. **`Model/Message.swift`:** novo `@Published open var quoteAuthor: String? = nil`, no mesmo padrão do
   `quotePreview` (comentário `isaCloud:`; entra no `==`/`hash` só se o `quotePreview` entrar).
2. **Separar autor e texto da primeira citação** (`Extensions/AttributedString+Quote.swift`): função que,
   a partir do primeiro nó `.quote` da `textTree`, devolve `(author: String?, text: AttributedString)`:
   - achata as citações aninhadas em texto simples (linhas na ordem, sem marcadores);
   - autor = o que vem antes do primeiro `:` da primeira linha **quando** o `:` é seguido de espaço ou
     é o fim da linha (mesma regra do `quoteAuthorSeparator` do Android); o texto continua depois dele;
   - sem esse `:`, autor = `nil` e a linha inteira é texto.
   - Limitação conhecida (igual no Android): uma citação sem autor cujo texto comece com "Algo: …" lê
     "Algo" como autor. Com o passo 6 do app isso só acontece com mensagens de apps de fora.
3. **`Views/MessageView/MessageTextView.swift`:**
   - Condição do card: `attributedText.containsQuote && onQuoteTap != nil && !quoteIsUnlinked` **e** o
     primeiro nó da `textTree` é `.quote` (a citação abre a mensagem).
   - Nesse caso: desenhar `ReplyCardView` (novo, privado no mesmo arquivo ou em
     `MessageView/ReplyCardView.swift`) com autor = o separado no passo 2, ou `quoteAuthor` quando o texto
     não traz autor; texto; `quotePreview` como miniatura. Abaixo dele, `nodesView` com **os nós
     restantes** (sem a primeira citação; tirar linhas em branco do começo do primeiro `.text`).
   - Resposta só com a citação (nada depois): só o card, com a largura do card.
   - Senão: o caminho atual (`nodesView` + `quoteView`), sem mudança nenhuma.
   - Novo parâmetro `quoteAuthor: String? = nil`, ligado em `MessageView.swift` (perto da linha 509) a
     `message.quoteAuthor`.
   - Largura: o `VStack` da mensagem com card recebe `.frame(minWidth: 200, alignment: .leading)`; o card
     tem `.frame(maxWidth: 280)` e preenche a largura do balão (`maxWidth: .infinity` dentro do limite).
     Conferir que o balão não passa da largura máxima atual em tela estreita (iPhone SE).
   - Acessibilidade: o card é um elemento só (`accessibilityElement(children: .ignore)`), rótulo
     "Resposta a %@: %@" (autor ou "Citação", texto), com `.isButton`. O texto vem do app por parâmetro
     (como o `unlinkedQuoteHint`) ou do `ChatLocalization`; seguir o padrão que o hint usa.
   - Prévias de link: hoje `previewLinks` vem de `attributedText.urls` inteiro. Com o card, usar só as URLs
     **da resposta**, para um link citado (como o da videoconferência no print) não gerar prévia.
4. **`MessageView.swift`:** a regra `containsQuote → .vstack` (hora embaixo) continua.
5. Abrir o PR no fork (`isaitgirl/ExyteChat`, base `isaCloud`) seguindo `docs/exytechat-fork.md`.

## Parte 2: app (`isaCloud-iOS`, branch nova a partir da `isaCloud`)

6. **Autor sempre na citação enviada.** Em `ChatView.swift`, as duas chamadas de `inputModel.quote(author:…)`
   (menu "Responder", perto da linha 1889, e o deslizar, perto da 2026) passam a mandar autor sempre:
   - grupo/canal: como hoje (`contactDisplayName`);
   - individual, mensagem recebida: `mlMessage.contactDisplayName` (nome do contato);
   - individual, mensagem minha (`!mlMessage.inbound`): o meu nome, `MLContact.ownDisplayName(forAccount:)`
     com a conta de `mlMessage.accountID`; se não houver conta, sem autor.
   - Extrair para uma função só (ex.: `quoteAuthor(for: MLMessage) -> String?`) usada pelos dois pontos.
   - O texto que sai fica `> Nome: texto`, o mesmo formato que o Android já manda em conversa individual.
     O fallback XEP-0428 (`replyFallbackEnd`) já cobre a linha inteira; conferir com um teste.
7. **Autor de quem não mandou `Nome:`** (respostas antigas do iOS em conversa individual, Gajim etc.):
   - Juntar a busca da original num lugar só: hoje `QuotedMediaPreview.image(for:)` e `jumpToQuotedMessage`
     repetem `historyId(ofQuotedMessageId:inChat:forAccount:)` + `createMessage(fromHistoryID:)`. Criar
     `QuotedOriginal.message(for: MLMessage) -> MLMessage?` e usar nos três pontos.
   - `quoteAuthor` = nome do autor da original: `contactDisplayName` se `inbound`, senão o meu nome
     (mesma função do passo 6). Original retratada ou fora do banco: `nil` (card sem linha de autor).
   - Preencher `quoteAuthor` em `ChatViewMessage` nos mesmos dois pontos onde o `quotePreview` é
     preenchido (`init` e `adopt`). Uma busca só para os dois valores.
8. **`Package.resolved`** apontando para o commit do PR do fork (`git add -f`, ver a memória do fluxo de PRs).
9. **Traduções:** o rótulo de acessibilidade do card e qualquer texto novo com pt-BR no override do
   isaCloud (`docs/traducoes.md`).
10. **Changelogs:**
    - `CHANGELOG.md`: card de resposta para mensagens com XEP-0461; mera citação sem mudança; autor
      sempre no fallback, também em conversa individual; autor resolvido pela original quando falta.
    - `CHANGELOG-USERS.md`: "💬 Respostas agora aparecem num cartãozinho dentro do balão, com quem
      escreveu e um toque para ir até a mensagem original."
11. `docs/decisoes.md`: registrar o card, as cores e o autor sempre presente.

## Testes (no .dev e no iPhone)

| # | Caso | Esperado |
|---|---|---|
| 1 | Resposta minha a mensagem recebida, conversa individual | card, autor = contato, texto enviado começa com `> Nome:` |
| 2 | Resposta minha à minha própria mensagem, individual | card, autor = meu nome |
| 3 | Resposta vinda do Android (com `Nome:`) | card com o autor do texto |
| 4 | Resposta antiga do iOS sem `Nome:` (com id) | card com autor resolvido pela original |
| 5 | Mera citação (sem id) / mensagem de antes do build 128 | igual a hoje: em linha, ⓘ, balãozinho |
| 6 | Resposta a foto, GIF e figurinha baixados | miniatura de 42 à direita no card |
| 7 | Citação com 5+ linhas | 3 linhas e `…` |
| 8 | Resposta curta ("Oi") a citação longa | balão com no mínimo 200, card no máximo 280 |
| 9 | Resposta só com citação, sem texto | só o card |
| 10 | Toque no card | salta para a original e brilha; original apagada → "Mensagem original indisponível" |
| 11 | Citação com link (como a da videoconferência) | sem prévia de link do link citado |
| 12 | Grupo/canal | igual ao 1, autor = apelido/nome no grupo |
| 13 | Cor do meu balão trocada em Ajustes | barra/autor do card dos outros seguem a cor nova |
| 14 | Modo escuro e texto grande (passo do tamanho de texto) | contraste ok, card não estoura o balão |
| 15 | Android e Gajim recebendo a resposta do iOS em conversa individual | mostram `Nome:` na citação (Android vira card) |
