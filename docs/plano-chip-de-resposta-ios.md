# Plano: chip de resposta na caixa de texto (iOS)

Aprovado pela Isadora em 02/12/2026, com as três recomendações (rascunho volta com o chip, edição com chip fixo, agendar leva a citação).
Branch `feature/chip-de-resposta`. Referência visual: o isaCloud Android (chip cinza dentro da caixa, seta rosa, autor em negrito, X).

## O que muda para a pessoa

Ao responder (menu "Responder" ou deslizar), a caixa **não** recebe mais as linhas `> texto`. Aparece um chip dentro da mesma caixa
arredondada, acima do texto:

- à esquerda, a seta de responder em rosa isaCloud (`Color("isaCloudPink")`, `arrowshape.turn.up.left.fill`);
- no meio, **Autor** em negrito, dois-pontos colado, espaço e o começo do texto citado, tudo num `Text` só, no máximo 2 linhas, com "…";
  sem autor, só o texto;
- à direita, um X (`xmark`, secundário) que cancela a resposta;
- fundo cinza um pouco mais escuro que a caixa (`tertiarySystemFill`), cantos arredondados.

O que a pessoa digita fica só na caixa de texto. A mensagem enviada continua igual à de hoje (`> Autor: texto` + resposta), então o
fallback XEP-0428, o card no balão, o Android e os outros apps não mudam.

## Regras

1. **Envio:** corpo = bloco de citação (`QuoteFormatting.quoteLine(author:text:)`) + `\n` + texto digitado (aparado). Com o chip, o
   `quotedMessageId` vai sempre que existir (sem conferir se a linha está no texto). Sem id conhecido, vai como mera citação (como hoje).
   Chip com texto vazio não envia (precisa de texto ou anexo, como hoje).
2. **Responder de novo** com chip aberto troca o chip. Durante a edição, "Responder" é ignorado (como hoje).
3. **Áudio gravado com chip aberto:** manda a citação + texto digitado (se houver) + `\n🎤`, **com** o `quotedMessageId`, e depois o
   áudio; o chip some.
4. **Agendar com chip:** permitido. O texto agendado é o corpo completo (citação + texto). O agendamento não leva `<reply>`
   (`scheduleMessage` só recebe texto): chega como mera citação.
5. **Rascunho:** o rascunho salvo no banco continua sendo o corpo completo (citação + texto), para a lista de conversas mostrar igual.
   O chip (autor, texto, bloco de citação, id) fica guardado à parte em `UserDefaults.standard`, por conta e conversa, sem
   `@defaultsDB`. Ao reabrir: se o rascunho começa exatamente com o bloco guardado, volta o chip e o resto vai para a caixa; senão o
   rascunho volta como texto, como hoje. Rascunho apagado (envio, campo vazio) apaga o chip guardado.
6. **Editar uma resposta já enviada:** se o texto da mensagem começa com linhas de citação, essas linhas viram um chip **fixo** (sem X) e
   a caixa recebe só o resto. Ao salvar, o corpo é o bloco original intacto + `\n` + o texto editado. Mensagem sem citação: como hoje.
7. **Falha ao gravar a mensagem** (`finishSending` devolve o texto à caixa): se o texto começa com citação, devolve como chip (mesma
   função do rascunho), sem id.
8. Digitar `>` à mão continua sendo citação comum, sem chip.
9. **Sem mídia na resposta (pedido da Isadora, 02/12/2026):** com o chip aberto somem o clipe, o microfone e o atalho de figurinhas,
   e o campo ganha o espaço. O botão de enviar aparece apagado até haver resposta. Responder durante uma gravação é ignorado. A
   regra 3 (áudio com chip) fica só para um rascunho antigo; volta quando houver resposta com mídia.
10. **Microfone ou enviar, como no Android (02/12/2026):** com a caixa vazia aparece o microfone (e a figurinha dentro do campo); ao
    digitar ou anexar, o enviar toma o lugar do microfone, então texto e áudio nunca saem juntos. O toque longo no enviar (agendar)
    continua igual. Durante a gravação o microfone fica no lugar (o campo some, não dá para digitar).

## Acessibilidade e traduções

- O chip é um elemento só: "Respondendo a %@: %@" (sem autor: "Respondendo: %@"). O X: "Cancelar resposta".
- Textos novos em inglês no código e pt-BR em `isaCloud/localization/pt-BR.lproj/Localizable.strings`.

## Testes no `.dev`

| # | Caso | Esperado |
|---|---|---|
| 1 | Responder pelo menu em 1:1, grupo e canal | chip com autor e texto, caixa vazia; enviado vira card vinculado |
| 2 | Deslizar para responder | mesmo chip |
| 3 | Texto citado longo | chip em 2 linhas com "…" |
| 4 | X do chip | some, mensagem sai sem citação |
| 5 | Responder outra com chip aberto | chip trocado |
| 6 | Responder foto, GIF, áudio | chip com o texto da mídia; card com miniatura no balão |
| 7 | Chip aberto | sem clipe, microfone e figurinha; enviar apagado até digitar; X devolve os botões |
| 8 | Sair e voltar à conversa com chip e texto | chip e texto voltam; lista mostra o rascunho |
| 9 | Editar uma resposta | chip fixo sem X, caixa só com a resposta; salvo mantém a citação |
| 10 | Agendar com chip | mensagem agendada chega com a citação |
| 11 | Android e Gajim recebem | iguais a hoje |
| 13 | Caixa vazia → digitar → apagar | microfone → enviar → microfone; toque longo no enviar abre o agendamento |
| 12 | VoiceOver | "Respondendo a …", "Cancelar resposta" |
