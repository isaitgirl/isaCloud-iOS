# Análise: pinça na foto, pinça no texto e texto multilinha no editor de figurinhas (iOS)

Status: **implementado no build 143 (02/12/2026, PR 111; testado no `.dev`).** Na implementação a pinça passou a usar `UIPinchGestureRecognizer` (o `MagnifyGesture` disputava os toques) e a moldura virou tracejado preto, como no Android; detalhes no `CHANGELOG.md`. O iOS acompanha o Android (commit `5d0c276f7` do isaCloudMessenger, `docs/decisoes-figurinha-pinch-texto.md` de lá), com uma diferença de propósito: o limite de 60 caracteres conta cada emoji como 1.

Pedidos:

1. pinça para aumentar e diminuir a **foto** no editor;
2. pinça para aumentar e diminuir o **texto** no editor;
3. texto **multilinha**, com no máximo **60 caracteres**, e um botão de **check** para concluir.

## Onde fica

Tudo em `Monal/Classes/Stickers.swift`:

- `StickerEditorView`: o editor (prévia de 320 pt, PNG de 512 px pelo `ImageRenderer`);
- `EditableTextLayer`: os textos sobre a prévia (toque seleciona, arrasto move, pinça muda o tamanho);
- `StickerCanvas` e `StickerTextView`: o desenho, usado igual na prévia e no PNG (tudo em fração do lado).

Strings pt-BR: `isaCloud/localization/pt-BR.lproj/Localizable.strings`. Alvo mínimo iOS 17, então `MagnifyGesture` e `TextField(axis:)` estão disponíveis.

A opção "Com GIF" do botão Criar não passa pelo editor (abre o seletor de GIF), então nada disto vale para figurinha de GIF.

## Como funciona hoje

As duas pinças **já existem** desde o build 88, mas falham na prática:

- **Foto:** `MagnifyGesture` simultâneo na prévia, zoom de 1x a 4x. O 1x é a foto **cobrindo** a moldura tracejada, então ela nunca fica menor que a moldura: "diminuir" só desfaz o que foi ampliado. O zoom é pelo centro, não pelo ponto entre os dedos.
- **Texto:** `MagnifyGesture` simultâneo em cada texto, escala de 0,4 a 3. Só pega se os **dois dedos** começarem em cima do texto; com escala 1 o texto tem ~35 pt de altura na prévia, então o segundo dedo cai fora e a pinça vai para a foto. E, quando pega o texto, a foto amplia junto (o gesto da prévia é simultâneo).
- **Campo:** `TextField` de uma linha, sem limite; o "concluído" do teclado tira a seleção. O desenho já quebra linha sozinho em 90% da largura e centraliza, mas não encolhe a fonte: texto grande demais é cortado no PNG.

## O que muda (seguindo o Android)

| Ponto | Android novo | iOS hoje | iOS depois |
|---|---|---|---|
| Zoom 1x | foto **inteira** visível (contain) | foto **cobre** a moldura (cover) | base `min` em vez de `max` em `StickerCanvas` e `photoLimit()` |
| Faixa do zoom | 1x a 4x do contain | 1x a 4x do cover | 1x a 4x sobre a nova base |
| Arrasto da foto | por eixo: menor que a moldura anda dentro dela; maior cobre sem buraco (`abs(frame - draw) / 2`) | só quando é maior | limite com `abs` |
| Ponto da pinça | mantém o ponto entre os dedos | centro | usar o `startAnchor` do `MagnifyGesture` |
| Toque duplo na foto | volta a zoom 1 e posição central | não existe | igual ao Android |
| Pinça com texto selecionado | sempre no texto, mesmo começando fora dele; um toque na foto desmarca | só com os dois dedos no texto, e a foto amplia junto | uma pinça só, na prévia: texto selecionado ou, sem seleção, a foto; toque fora dos textos desmarca |
| Campo | multilinha, até 4 linhas, Enter quebra linha | uma linha | `TextField(axis: .vertical)` com `.lineLimit(1...4)` |
| Limite | 60 em UTF-16 (emoji conta 2 ou mais) | sem limite | **60 por `String.count`** (grafemas: emoji, inclusive com tom de pele ou família, conta 1; quebra de linha conta 1); cortar com `prefix(60)` no `onChange` (cobre texto colado) |
| Check | botão na linha do campo, "Concluir" | não existe | `checkmark` ao lado da lixeira: tira o foco e a seleção; rótulo "Done" → "Concluir" no override pt-BR |
| Desenho do texto | quebra manual e automática em 90% do lado; se uma palavra ou o bloco passa de 90% da altura, a fonte encolhe | quebra automática; não encolhe | **fonte encolhe** quando o bloco passa de 90% da altura ou uma palavra passa da largura |
| Foto de origem | até 2048 px | até 1024 px | 2048 px (zoom de 4x sem borrar no PNG de 512) |
| Forma | quadrado ou retângulo, sem recortar | sempre quadrado | continua quadrado (decisão antiga do iOS) |

## Riscos

- **Pinça e arrasto:** a pinça passa a ser uma só, na prévia, e escolhe o alvo no começo. A pessoa pode esquecer que há um texto selecionado e tentar ampliar a foto; o contorno azul e o toque fora para desmarcar resolvem.
- **Guia do Android:** a regra "a foto nunca deixa espaço vazio na moldura" de `docs/ferramenta-de-figurinhas.md` deixa de valer; atualizar o guia.
- **PNG de 512:** prévia e PNG usam os mesmos números, então saem iguais. Quebra de linha diferente entre 320 pt e 512 pt é improvável; conferir no .dev com texto de 4 linhas.
- **Teclado:** o campo crescendo empurra as cores para baixo do teclado. O editor já esconde os botões e rola até a linha do texto; repetir a rolagem quando o número de linhas muda. Testar num iPhone pequeno.
- **Tamanho do texto:** 60 caracteres em escala 1 ocupam 5 a 6 linhas, mais da metade do quadrado; com a fonte que encolhe, não corta mais.
- **Diferença entre plataformas:** cada aparelho desenha o próprio PNG, então o limite diferente para emoji não causa incompatibilidade, só uma diferença pequena de comportamento.

## Tamanho

Cerca de **2 dias** no total, numa tarefa só para o executor:

- pinça na foto e no texto: ~1 dia;
- campo multilinha, limite, check e fonte que encolhe: ~1 dia.

Também: string "Concluir" em pt-BR, guia `docs/ferramenta-de-figurinhas.md`, `CHANGELOG.md` e `CHANGELOG-USERS.md`. Teste no .dev do iPhone (o simulador só compila; não abrir o seletor de fotos nele).

## Decisões (02/12/2026)

- O iOS segue o comportamento do Android novo em tudo o que está na tabela.
- Limite de 60 por grafemas: emoji conta 1 (diferente do Android, de propósito).
- A fonte encolhe quando o texto passa da altura, em vez de cortar no PNG.
- O check fica ao lado da lixeira, na linha do campo.
