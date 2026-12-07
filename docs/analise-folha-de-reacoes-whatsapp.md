# Folha de reações no formato do WhatsApp (análise)

Status: **feito (07/12/2026), aprovado pela Isadora no `.dev`.** Fork: PR 27, mesclado com rebase (`3102009`). App: `reactionAddButtonBG: Color("isaCloudPink")` em `ChatView.swift`, tradução "Adicionar reação" e a revisão nova no `Package.resolved`, no PR par da branch `feat/folha-reacoes-whatsapp`.

## Como é hoje

A folha é nossa, no fork do ExyteChat: `Sources/ExyteChat/Views/MessageView/ReactionDetailsSheet.swift` (commits `3b4801b`, `c010ee5`, `c71aaaf`). O app só entrega a ação de reagir pelo `didReactTo` do `onMessageReaction` em `Monal/Classes/ChatView.swift`.

- Título "N reações" centralizado.
- Fileira de **filtros**: "Todas N" e um chip por emoji ("👍 2"). Tocar num chip **filtra** a lista por aquele emoji; não reage. Só aparece com 2 emojis ou mais.
- Lista: a linha **"Você" sempre primeiro, mesmo sem reação**, com o botão **+** (círculo cinza-rosado, `bordered`) que abre o teclado de emojis, e os meus emojis como botões que **tiram** a reação.
- Demais pessoas em **ordem alfabética** (já é assim, em `Model/ReactionPeople.swift`), com os emojis à direita.

## Como fica (o pedido)

1. Fileira horizontal no topo: primeiro um **+ branco num círculo rosa isaCloud cheio**, depois um chip por emoji presente na mensagem com o **contador** ("👍 1", "🙏 1", "😂 1").
2. Tocar num chip = **reagir com aquele emoji**, e o contador sobe.
3. Tocar no + abre o teclado de emojis; ao escolher, **"Você" aparece como primeira linha**, com o meu avatar e as minhas reações.
4. Demais pessoas em ordem alfabética, abaixo de mim.

## O que muda no código

Tudo no fork do ExyteChat, praticamente só em `ReactionDetailsSheet.swift`:

| Item | Mudança |
|---|---|
| Fileira de chips | Deixa de ser filtro: o chip chama `onReact(emoji)`. O "Todas N" sai. A fileira aparece sempre (mesmo com 1 emoji), porque agora é ação. |
| Botão + | Sai da linha "Você" e vira o 1º item da fileira: `Circle().fill(Color("isaCloudPink"))` com `plus` branco. O `EmojiKeyboardField` (o campo invisível que abre o teclado) passa a ficar preso à fileira, porque a linha "Você" pode não existir. |
| Linha "Você" | Só aparece quando eu tenho reação (hoje aparece sempre). Mantém meu avatar e os emojis tocáveis para tirar. |
| Cor rosa | O fork não conhece o `isaCloudPink` do app. Usar `theme.colors.messageMyBG` (que no app já é o rosa padrão, mas muda se a pessoa trocar a cor das mensagens) ou passar uma cor nova pelo tema. Ver decisão 4. |
| Sem permissão de reagir | Canal sem occupant-id (`canReact` falso): esconde o + e os chips viram só leitura. |
| Textos | Um rótulo de acessibilidade para o + ("Adicionar reação") com tradução pt-BR no override do isaCloud. `allReactionsText` fica sem uso. |
| Testes | `Tests/ExyteChatTests/ReactionGroupTests.swift` já cobre agrupamento e ordem; acrescentar casos se a ordem dos chips mudar. |

O app não muda: o `didReactTo` já recebe o emoji e envia o conjunto novo (XEP-0444). Fluxo de PR: fork primeiro, depois o `Package.resolved` do app (ver `docs/exytechat-fork.md`).

Esforço: pequeno a médio, um arquivo do fork e uma string.

## Implementação

- `ReactionGroup.sheetOrder(of:)` (contagem, mais recente, emoji), com testes em `ReactionGroupTests.swift` (14 testes passando).
- `ChatTheme.Colors.reactionAddButtonBG` (cor do "+" e do destaque dos chips meus).
- `ChatLocalization.addReactionText` ("Adicionar reação", rótulo do "+").
- `ReactionDetailsSheet.swift`: fileira com "+" e chips que reagem; "Você" só com reação; filtro removido.

## Decisões (07/12/2026)

1. **Chip que já é meu alterna:** tocar tira a minha reação e o contador desce. O chip com reação minha fica destacado (rosa claro).
2. **Sem filtro:** os chips só reagem; o "Todas N" e o filtro saem.
3. **Rosa do +:** `isaCloudPink` fixo, passado ao fork como cor nova do tema (o fork não deve depender do catálogo de cores do app).
4. **Ordem dos chips:** maior contador primeiro; empate pelo mais recente.
5. **Tirar a minha reação só pelos chips da fileira do topo** (Isadora, 07/12/2026, depois da 1ª instalação no `.dev`): os emojis da linha "Você" são só exibição, como nas outras linhas, e a legenda "Toque para remover" saiu.
6. **Título** (sugestão): fica como está, "N reações".

## Opções que foram avaliadas

1. **"Reagir de novo incrementa o contador" não existe no XMPP.** No XEP-0444 cada pessoa manda o *conjunto* das suas reações, sem repetição: eu posso ter 👍 e 🙏, mas não 👍 duas vezes. Então tocar no chip só sobe o contador se eu **ainda não** tiver aquele emoji. Se eu já tiver, hoje o `didReactTo` **alterna** (tira). Opções:
   - a) Chip alterna: tocar num que já é meu tira a minha (o contador desce). É o que o WhatsApp faz ao tocar na própria reação.
   - b) Chip que já é meu não faz nada; tirar só pela linha "Você".
   - Em qualquer caso, sugiro destacar o chip que já tem a minha reação (borda ou fundo rosa claro).
2. **O filtro por emoji some.** Com os chips virando ação, deixa de dar para ver "quem reagiu com 👍". Em mensagens com poucas pessoas não faz falta (cada linha já mostra os emojis). Opções: abrir mão do filtro; ou filtro no toque longo do chip.
3. **Como tirar a minha reação.** Proposta: manter como hoje, tocando no emoji da linha "Você" (o WhatsApp mostra "Toque para remover" embaixo do nome). Podemos pôr essa legenda também.
4. **Qual rosa.** `isaCloudPink` fixo (igual em todo mundo) ou a cor das minhas mensagens (`messageMyBG`, que pode ser trocada em Ajustes > Aparência).
5. **Ordem dos chips.** Hoje é do emoji mais recente para o mais antigo. O WhatsApp parece ordenar por quantidade. Sugestão: mais usados primeiro, empate pelo mais recente.
6. **Título.** Manter "N reações" centralizado ou alinhar à esquerda como no WhatsApp.

## Pontos de atenção

- **Enquetes:** as opções da enquete já saem de `ChatViewMessage.reactions`, então não viram chips; e o `didReactTo` desvia opção de enquete para voto. Conferir que um chip numa mensagem de enquete não vira voto por engano.
- **Variação de emoji** (❤ sem U+FE0F vindo do Android) aparece como chip separado; é o mesmo ponto já anotado em `analise-reacoes-lru.md`.
- **Android:** se quisermos o mesmo formato no isaCloudMessenger, é um guia à parte.
