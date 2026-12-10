# Análise: menções explícitas (XEP-0513) e modos de notificação nos apps isaCloud

## Contexto

O isaCloud é um serviço XMPP brasileiro (Prosody 13). Os apps cliente são forks:

- **isaCloud Android**: fork do Conversations (Java)
- **isaCloud iOS**: fork do Monal Alpha (Objective-C/Swift)

Hoje os dois detectam menção em MUC procurando o nick do usuário no texto da mensagem. Isso gera reclamação de usuários com nick que é palavra comum (caso real: o nick `perdido` é notificado a cada "tô perdido aqui").

Queremos:

1. Suportar a **XEP-0513 (Explicit Mentions)**, só as **menções individuais**.
2. Dar ao usuário **três modos de notificação** de menção.

**Sua tarefa neste documento é a ANÁLISE do código, não a implementação.** Entregue um relatório (formato no fim) que permita implementar depois com segurança. Não altere código nesta etapa.

---

## Resumo da XEP-0513 (só o que importa aqui)

Spec: https://xmpp.org/extensions/xep-0513.html, agora com o título "Intentional Mention Markup", **versão 0.1.1** (Experimental, de 2026-11-03). Ela depende da **XEP-0394 (Message Markup)**. Leia a spec se precisar de detalhe; o resumo abaixo é o recorte que vamos implementar.

> **Atualizado em 08/12/2026 para a 0.1.1.** A primeira versão deste documento e o relatório do iOS foram escritos sobre a 0.1.0, que tinha outro formato. Na 0.1.1:
> - o `<mention/>` saiu de filho direto de `<message/>` e passou a ficar dentro de `<markup><span>` (XEP-0394);
> - os atributos `occupantid`/`jid`/`begin`/`end` viraram `type` + `target`, e o trecho do texto passou para o `<span start end>`;
> - a menção por JID deixou de existir: só há menção individual em sala com occupant-id (XEP-0421), nada em 1:1;
> - o `<noping/>` foi removido e o `<active/>` virou atributo;
> - o formulário de permissões da sala foi removido.

- Namespace: `urn:xmpp:mentions:0`. Anunciar no disco (caps/XEP-0115) **somente** essa feature. Os tipos de grupo têm features próprias (`#channel`, `#associations`, `#hats`); não anunciar nenhuma delas.
- As menções individuais são o mínimo obrigatório. Os tipos de grupo (`#channel`, os de role/affiliation `#moderators`, `#participants`, `#visitors`, `#owners`, `#admins`, `#members`, `#none`, e `#hats`) **ficam fora do escopo**.
- **Formato:** o `<mention/>` fica dentro de um `<span/>` de `<markup xmlns='urn:xmpp:markup:0'/>` (XEP-0394):
  - `type` (obrigatório): para menção individual, `urn:xmpp:mentions:0#occupant`
  - `target`: o **occupant-id** (XEP-0421) da pessoa mencionada
  - `active` (atributo booleano, opcional): "@here"; quem não estava ativo SHOULD NOT ser notificado
  - o trecho vem no `<span start end>`: **code points** Unicode do `<body/>`, `start` inclusivo, `end` exclusivo. Sem `<body/>` não pode haver `<markup/>`.
- **Sem menção por JID:** em 1:1 e em MUC sem XEP-0421 a menção explícita "não é suportada aqui" (a spec deixa para outra XEP). Em sala não anônima também se usa o occupant-id, para não vazar JID.
- **Sem `noping`:** para falar de alguém sem notificar, basta escrever o nome sem markup. A spec pede (SHOULD) que o app permita isso.
- Quem recebe tem a palavra final sobre a menção ser para ele e sobre notificar. A spec define menção implícita (nick no texto) como "não intencional", mas não manda desligá-la nem ignorá-la quando há menção explícita: as regras de notificação ficam para uma spec futura. As regras abaixo são **decisão nossa**.
- Elemento ou atributo desconhecido dentro de `<markup/>`: **ignorar sem erro, em qualquer profundidade** (regra da XEP-0394). Vale para `type` desconhecido.
- A spec não fala de correção (XEP-0308), reply (XEP-0461), fallback (XEP-0428) nem MAM. Sobre criptografia: avisa que o markup deixado fora da criptografia (como no OMEMO legado) vaza metadados de quem foi mencionado, e que a spec não deve funcionar como esperado em conversa com E2EE.
- Se a mensagem tiver `<body/>` em vários idiomas (`xml:lang`), mandar markup para cada um. Os apps não fazem isso hoje; pode ignorar.

Exemplo de envio em MUC com occupant-id:

```xml
<message type='groupchat' to='sala@chat.isacloud.im' id='...'>
  <body>@perdido olha isso</body>
  <markup xmlns='urn:xmpp:markup:0'>
    <span start='0' end='8'>
      <mention xmlns='urn:xmpp:mentions:0'
               type='urn:xmpp:mentions:0#occupant'
               target='dd72603deec90a38ba552f7c68cbcc61bca202cd'/>
    </span>
  </markup>
</message>
```

---

## Comportamento desejado

### Envio

- Quando o usuário escolhe um ocupante no autocomplete de `@` (já existe ou está sendo feito nos dois apps), inserir `@nick` no body **e** anexar o `<markup>` com um `<span>` + `<mention type='…#occupant' target='<occupant-id>'/>`:
  - só se a sala anuncia `urn:xmpp:occupant-id:0` **e** o occupant-id do escolhido é conhecido; senão, só o body (sem markup). Não há mais alternativa por JID.
  - em 1:1 nunca há markup de menção.
  - `start`/`end` do `<span>` apontando para o `@nick` inserido. Atenção: **code points**, não UTF-16 (Java `String` e `NSString` são UTF-16; emojis quebram a conta).
  - várias menções na mesma mensagem: um `<span>` por menção, todos no mesmo `<markup>`.
- Se o usuário editar o texto e apagar o `@nick`, remover o `<span>`/`<mention/>` correspondente.
- Correções (XEP-0308) devem recalcular as menções da mensagem corrigida (a spec não fala disso; é decisão nossa).
- Em grupo privado com OMEMO, ver a decisão sobre criptografia no relatório de cada app: o markup ficaria fora da criptografia e mostraria ao servidor quem foi mencionado.

### Recebimento: decidir se a mensagem é uma menção a mim

Regra principal, igual nos três modos:

- **A mensagem tem ao menos um `<mention xmlns='urn:xmpp:mentions:0'>` dentro de `<markup>`, de qualquer tipo:** confiar só nos elementos explícitos. É menção se existir um `<mention type='urn:xmpp:mentions:0#occupant'/>` cujo `target` é o meu occupant-id nessa sala. O nick no texto é **ignorado** nesse caso. Se tiver `active='true'`, ver a decisão sobre "ativo" no relatório de cada app.
- **A mensagem não tem nenhum `<mention/>`:** aplicar a detecção implícita conforme o modo escolhido (tabela abaixo). Em 1:1 isso não se aplica: conversa 1:1 notifica tudo, como hoje.
- Tipos de grupo (`#channel`, role/affiliation, `#hats`) e tipos desconhecidos não contam como menção a mim, mas **contam como "a mensagem tem menção explícita"**: quem marcou alguém pelo app não deve disparar o nick no texto de outra pessoa.

Sempre:

- Ignorar mensagens enviadas por mim mesma (comparar occupant-id; fallback: nick atual).
- Na detecção implícita, ignorar o trecho citado: o intervalo do `<fallback for='urn:xmpp:reply:0'>` (XEP-0461/XEP-0428) e linhas começando com `>`.
- Casamento do nick: palavra inteira com limite de palavra Unicode e sem diferenciar maiúsculas/minúsculas (verificar o comportamento atual e documentar).

### Modos (configuração global + sobrescrita por sala)

| Chave interna | Nome na UI | Texto de ajuda na UI | Implícita: notifica com |
|---|---|---|---|
| `all` | Qualquer menção ao meu nick | Avisa sempre que seu nick aparecer na mensagem. | nick em qualquer lugar do texto (palavra inteira) |
| `called` (**padrão**) | Quando me chamarem (recomendado) | Avisa com @nick, nick: no início, ou menção pelo app. | `@nick` em qualquer lugar, ou `nick:` / `nick,` no começo da mensagem |
| `explicit` | Só menções pelo app | Avisa apenas quando a pessoa te marcar usando a função de menção. | nunca (só `<mention/>`) |

Na interface, não usar os termos "explícita" e "implícita".

---

## O que analisar no código

Para cada app, localize e documente (arquivo, classe/método, linhas) os pontos abaixo. Os nomes entre parênteses são **pistas** de onde procurar, não garantias. Confirme no código.

### 1. Detecção de menção atual
- Onde o app decide hoje que uma mensagem de MUC é uma menção ("highlight") e dispara notificação, badge ou destaque visual.
  - Android: `NotificationService` (algo como `wasHighlightedOrPrivate` / padrão regex do nick)
  - iOS: `MLNotificationManager`, `MLMessageProcessor`, `DataLayer`
- Qual regex/lógica é usada: limite de palavra? case-insensitive? considera nick antigo após troca de nick? ignora citações?
- Esse mesmo critério é usado em outros lugares (contador de não lidas, destaque na lista de conversas, push/NSE no iOS)? Liste todos.

### 2. Parsing de mensagens recebidas
- Onde o `<message type='groupchat'>` é parseado e onde dá para extrair os `<mention/>` (Android: `MessageParser`; iOS: `MLMessageProcessor`, `XMPPMessage`, `MLXMLNode`).
- Onde as informações da mensagem ficam guardadas (modelo + banco). Precisamos persistir algo ("é menção a mim" ou a lista de menções) para:
  - mensagens vindas do MAM (XEP-0313) no catch-up
  - mensagens processadas na Notification Service Extension do iOS (processo separado, com restrição de memória e tempo)
- O app já trata o `<fallback>` da XEP-0461 para replies? Onde?

### 3. Occupant-id (XEP-0421)
- O app já lê o `<occupant-id/>` das presenças e mensagens de MUC? Onde fica guardado?
- O app sabe qual é **o meu** occupant-id em cada sala (vem na self-presence, status 110)? Se não sabe, apontar onde capturar.
- Como o app sabe se a sala anuncia `urn:xmpp:occupant-id:0` (cache de disco da sala)?

### 4. Envio
- Onde fica o autocomplete de `@` e como o texto é inserido.
- Onde a stanza de saída é montada, para anexar o `<mention/>`.
- Como converter o offset do cursor/seleção (UTF-16) para code points.
- Como as correções (XEP-0308) remontam a stanza.

### 5. Disco / caps
- Onde a lista de features do cliente é definida (para incluir `urn:xmpp:mentions:0`) e se a mudança recalcula o hash de caps automaticamente.

### 6. Configurações
- Onde ficam as preferências globais de notificação e se já existe configuração de notificação **por sala** (Android: as opções de notificação por conversa; iOS: configurações do contato/sala). Dá para estender com o modo de menção?
- Onde os textos traduzidos ficam (pt-BR e en), para os textos da tabela acima.

### 7. Riscos
- Divergências com o upstream que vão dificultar merges futuros.
- Impacto de desempenho (regex por mensagem, parsing extra na NSE).
- Qualquer lugar onde o nick é comparado por string e que vai precisar passar a usar o occupant-id.

---

## Casos de teste a mapear

Para cada caso, diga onde o comportamento atual ficaria diferente do desejado:

1. Nick `perdido`, mensagem "tô perdido aqui", sem `<mention/>`: notifica só no modo `all`.
2. "@perdido vem cá", sem `<mention/>`: notifica em `all` e `called`.
3. "perdido: vem cá", sem `<mention/>`: notifica em `all` e `called`.
4. "vem cá perdido", sem `<mention/>`: notifica só em `all`.
5. Body com "perdido" e `<mention type='…#occupant'/>` com `target` de **outro** ocupante: não notifica em nenhum modo.
6. `<mention type='…#occupant' target='<meu occupant-id>'/>` e body sem meu nick: notifica em todos os modos.
7. ~~`<noping/>`~~ (removido na 0.1.1). No lugar: `<mention type='…#occupant' target='<meu>' active='true'/>` com o app em segundo plano: segue a decisão sobre "ativo".
8. Reply (XEP-0461) cujo trecho citado contém meu nick, sem `<mention/>`: não notifica por causa da citação.
9. Mensagem minha que contém meu nick: não notifica.
10. `<mention type='urn:xmpp:mentions:0#channel'/>` (e qualquer `type` desconhecido): ignorado sem erro, sem notificação por causa dele, mas a mensagem conta como "tem menção explícita" (o nick no texto não dispara).
11. Mensagem antiga recuperada via MAM com `<mention/>` para mim: mesmo resultado que ao vivo.
12. iOS: o mesmo resultado na Notification Service Extension e no app em primeiro plano.
13. Envio com emoji antes do `@nick` (ex.: "👋 @perdido"): `<span start='2' end='10'>` (code points corretos).
14. `<mention/>` fora de `<markup><span>` (formato da 0.1.0): ignorado sem erro.
15. 1:1 com `@nick` no texto: sem markup no envio; no recebimento, notifica como qualquer mensagem 1:1.

---

## Fora do escopo

- Menções de grupo (`#channel`, role/affiliation, `#hats`). O formulário de permissões de menção da sala saiu da spec na 0.1.1.
- Menção em 1:1 ou por JID (a spec não define).
- XEP-0452 (notificação de menção em salas onde o usuário não está).
- Qualquer mudança no servidor Prosody.

---

## Formato do relatório

Entregue um markdown por app (`analise-mencoes-android.md`, `analise-mencoes-ios.md`) com:

1. **Mapa do código**: tabela com o ponto (itens 1–6 acima), arquivo:linha, classe/método e o que faz hoje.
2. **Comportamento atual** da detecção de menção, descrito com precisão (citar o código).
3. **Lacunas**: o que falta para cada parte do comportamento desejado.
4. **Plano de implementação** em passos pequenos e ordenados, cada um com os arquivos afetados e a estimativa de tamanho (P/M/G).
5. **Casos de teste**: resultado esperado vs. o que o código atual faria.
6. **Riscos e dúvidas em aberto**, incluindo as decisões que precisam da Isadora.

Não invente nomes de arquivo ou método: se não encontrar algo, diga que não encontrou e onde procurou.
