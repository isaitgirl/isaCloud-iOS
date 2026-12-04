# Instruções para o agente do Android: círculos de contatos

Documento para o agente (ou a pessoa) que for implementar os **círculos de contatos** no isaCloud Android (`isaCloudMessenger`, fork do Conversations). Ele é autossuficiente: dá para implementar só com ele e com o contrato.

- **Contrato (a regra do fio, vale para os três lados):** `docs/contrato-circulos.md`, no repositório do iOS. Na dúvida, o contrato manda.
- **Porquês das decisões:** `docs/analise-circulos.md`, no repositório do iOS.
- **Servidor:** `mod_isacloud_circles` em `isacloud-custom-plugins` (branch `feature/circulos`, pasta `circles/`).

**Estado em 01/12/2026:** o servidor está em produção desde 30/11/2026 em `isacloud.im`, `xmpp.social.br` e `voz.social.br`, e as salas dos círculos ficam em `groups.isacloud.cc`. O iOS implementou as etapas 1 a 5b (branch `feature/circulos-ios`) e testou os 16 casos no `.dev` em 01/12/2026; ainda não saiu. O plano e o estado dele estão em `docs/implementacao-circulos-ios.md`. **Android e iOS saem no mesmo dia**, como foi com os arquivados: o texto do convite, a exceção no filtro de desconhecidos, as etiquetas e as telas precisam bater.

**Depois dos círculos:** a conta supervisionada (para crianças) tem guia próprio, `docs/guia-supervisao-android.md`, e está na seção 13 do contrato.

Namespace: **`urn:xmpp:isacloud:circle:0`** (atenção: este começa com `urn:xmpp:`, diferente do `urn:isacloud:schedule:0`).

## O que mudou desde 30/11/2026

- **Limite de convites:** o limite diário (10 por dia) virou **30 convites pendentes por conta convidante**, somando os círculos. A vaga volta quando o convite é aceito, cancelado ou vence. Os nomes são `max-pending-invites` (disco#info), `invites-left` (leitura) e `<invites-limit/>` (erro). Os nomes antigos não existem mais: não implemente nada com eles.
- **Limites:** 5 círculos por dona, 20 pessoas por círculo (contando os convites) e os 30 convites acima. Tudo vem do servidor (seção 3.1); nenhum número fixo no código.
- **Interface definida pelo iOS:** avatar próprio do círculo, selo no avatar da sala, etiquetas em todos os lugares, seletor de contatos, lista de membros e detalhes do grupo sem rótulos (seções 7.5, 7.7 e 7.9).
- **Comportamentos novos:** remoção de sala de círculo sem aviso, botão "Ingressar no grupo" na tela do círculo, sala de círculo sem endereço livre, convite de círculo confiável passando pelo filtro (seção 7.10).
- **Textos oficiais:** as frases pt-BR dos círculos estão na seção 7.8; os erros, na seção 3.5.
- **Testes:** os 16 casos da seção 10 do contrato passaram no iOS em 01/12/2026 (roteiro e contas na seção 8).

## 1. O que é, em uma frase

Uma pessoa cria um círculo (por exemplo, "Família"), chama a família por link ou por convite direto, e todo mundo que entra no círculo já aparece nos contatos de todo mundo, com uma sala de grupo só deles. Quem faz o trabalho pesado (inscrições no roster, sala, favorito, limites) é o servidor. O app lê, mostra e chama comandos.

## 2. Regras de produto (decididas, não mudar)

1. **Qualquer conta cria** um círculo e vira dona. **Qualquer membro convida.** Pode haver **vários admins**; só a dona promove e rebaixa.
2. Um círculo vive no **VirtualHost de quem criou**. Só contas desse domínio entram (uma conta de `xmpp.social.br` não entra num círculo de `isacloud.im`).
3. **Convite de pessoa nova** = link de registro de uso único, válido por 7 dias. **Convite de conta existente** = convite da sala do círculo, que cai nas **solicitações pendentes** que o app já tem.
4. Convite de círculo **passa pelo filtro "Mostrar convites de desconhecidos"**, mas só quando é confiável (seção 6.2).
5. A **sala existe sempre**, criada e apagada junto com o círculo. Sair da sala **não** é sair do círculo.
6. **Etiquetas de círculo aparecem sempre** nos contatos, sem depender da opção de etiquetas dinâmicas. Os outros grupos do roster seguem a regra atual.
7. Ao remover alguém, ao sair ou ao apagar o círculo, a pessoa **escolhe o escopo**: só do círculo, ou também dos contatos de todos os integrantes.
8. Os limites (círculos por dona, pessoas por círculo, convites pendentes por conta) **vêm do servidor**. O app nunca fixa números no código.
9. Push da sala do círculo: **alerta toda mensagem** (o servidor já faz isso; o app não precisa mexer).
10. Toda mudança no `CHANGELOG.md` vem com a linha no `docs/CHANGELOG-users.md` (tom simpático, um emoji no começo, sem jargão).

## 3. Protocolo (resumo do contrato)

Todos os IQs vão para **o próprio servidor da conta** (sem `to`, ou `to` = domínio da conta).

### 3.1 Descoberta

O disco#info **do domínio da conta** traz a feature e um formulário XEP-0128:

```xml
<feature var='urn:xmpp:isacloud:circle:0'/>
<x xmlns='jabber:x:data' type='result'>
  <field var='FORM_TYPE' type='hidden'><value>urn:xmpp:isacloud:circle:0</value></field>
  <field var='rooms-host'><value>groups.isacloud.cc</value></field>
  <field var='max-owned'><value>5</value></field>
  <field var='max-members'><value>20</value></field>
  <field var='max-pending-invites'><value>30</value></field>
</x>
```

- **Sem a feature, o app esconde tudo de círculos** (menu, etiquetas, textos de convite).
- `rooms-host` é a base da regra de confiança (seção 6.2). Sem esse campo, não há como confiar em convite de círculo: trate todos como convite de grupo comum.

### 3.2 Leitura: os meus círculos

```xml
<iq type='get' id='c1'>
  <circles xmlns='urn:xmpp:isacloud:circle:0'/>
</iq>

<iq type='result' id='c1'>
  <circles xmlns='urn:xmpp:isacloud:circle:0' invites-left='22'>
    <circle id='f3k9x2' name='Família' icon='home' role='owner' room='f3k9x2@groups.isacloud.cc'>
      <member jid='isadora@isacloud.im' role='owner'/>
      <member jid='mae@isacloud.im' role='admin'/>
      <pending id='inv-7Qa' kind='existing' jid='vo.lurdes@isacloud.im'
               invited-by='isadora@isacloud.im' expires='2026-12-07T14:00:00Z'/>
      <pending id='inv-2Zk' kind='new' invited-by='mae@isacloud.im' expires='2026-12-06T09:30:00Z'/>
    </circle>
  </circles>
</iq>
```

- `role` no `<circle>` é o **meu** papel. `kind='new'` (link) não tem `jid`.
- É a **fonte das etiquetas**: o app não deduz círculo pelo grupo do roster (nomes podem repetir).
- **Quando buscar:** depois do login, com o roster carregado, e a cada aviso da seção 3.3. Guardar em cache (memória + banco) e mostrar o cache enquanto a resposta não chega.

### 3.3 Aviso de mudança

```xml
<message type='headline' from='isacloud.im' to='pai@isacloud.im'>
  <circles-changed xmlns='urn:xmpp:isacloud:circle:0' circle='f3k9x2'/>
</message>
```

Só aceitar com `from` igual ao **domínio da própria conta**. Ao receber, refazer a leitura da seção 3.2. Sem notificação, sem conversa, sem mensagem no histórico.

### 3.4 Ações (comandos ad-hoc)

Nó = `urn:xmpp:isacloud:circle:0#<comando>`, endereço = domínio da conta. Uma ida e volta: o formulário vai preenchido no primeiro IQ e volta `status='completed'`.

| Comando | Quem | Campos | Devolve |
|---|---|---|---|
| `create` | qualquer conta | `name`, `icon` | `circle`, `room` |
| `invite` | membro | `circle` | `uri`, `landing-url`, `expire`, `invite` |
| `invite-existing` | membro | `circle`, `jid` | `invite`, `expire` |
| `cancel-invite` | admin/owner (qualquer) ou membro (os próprios) | `circle`, `invite` | — |
| `rename` | owner, admin | `circle`, `name` e/ou `icon` | — |
| `set-role` | owner | `circle`, `jid`, `role` (`admin`/`member`) | — |
| `transfer` | owner | `circle`, `jid` | — |
| `remove` | owner, admin (admin só remove `member`) | `circle`, `jid`, `scope` | — |
| `leave` | qualquer membro | `circle`, `scope` | — |
| `delete` | owner | `circle`, `scope` | — |

- `scope` = `circle-only` ou `all-contacts`. Padrão nos apps: `circle-only`.
- `icon` = uma chave de `home`, `heart`, `users`, `star`, `briefcase`, `school`, `ball`, `paw`, `plane`, `music`. Chave desconhecida vira `users`.
- `name`: 1 a 40 caracteres depois de tirar os espaços das pontas, sem quebra de linha.
- O servidor aceita `action='execute'` **ou** `action='complete'` quando o formulário já vai preenchido (conferido no código do servidor). O `AdHocCommandsManager.commandComplete(address, node, data)` que o app já usa serve como está.
- O `FORM_TYPE` não é obrigatório para o servidor. Se ficar simples, mande (`urn:xmpp:isacloud:circle:0`), porque é o que o contrato descreve.

### 3.5 Erros

O servidor **não** repete o `<command>` na resposta de erro: identifique o comando pelo IQ que você mandou. O elemento específico fica dentro do `<error>`, no namespace do círculo:

| Condição | Elemento | Texto no app (pt-BR) |
|---|---|---|
| `forbidden` | — | Só quem administra o círculo pode fazer isso. |
| `item-not-found` | `unknown-circle` | Esse círculo não existe mais. |
| `item-not-found` | `unknown-account` | Não achamos essa conta. |
| `not-acceptable` | `other-host` | Só contas de {domínio do círculo} podem entrar neste círculo. |
| `not-acceptable` | `invalid-name` | Escolha um nome de até 40 letras. |
| `conflict` | `already-member` | Essa pessoa já está no círculo. |
| `conflict` | `already-invited` | Já tem um convite esperando resposta dessa pessoa. |
| `conflict` | `owner-must-transfer` | Antes de sair, passe o círculo para outra pessoa. |
| `resource-constraint` | `members-limit` | O círculo já tem {max-members} pessoas, contando os convites. |
| `resource-constraint` | `owned-limit` | Você já criou {max-owned} círculos. |
| `resource-constraint` | `invites-limit` | Você já tem {max-pending-invites} convites esperando resposta. Cancele algum ou espere a pessoa aceitar. (sem o número: "Você já tem todos os convites possíveis esperando resposta…") |

Sem o número (campo ausente no disco#info), use as frases sem número: "O círculo já está cheio, contando os convites." (`members-limit`) e "Você já criou todos os círculos que pode." (`owned-limit`).

Sem elemento reconhecido, mostre o `<text>` do servidor (já vem em pt-BR). O `IqErrorException` do app dá acesso ao `Error`; o elemento específico é uma extensão dele.

## 4. Convite para conta existente (o que chega no app)

```xml
<message from='f3k9x2@groups.isacloud.cc' to='vo.lurdes@isacloud.im' id='…'>
  <x xmlns='http://jabber.org/protocol/muc#user'>
    <invite from='isadora@isacloud.im'>
      <reason>Convite para o círculo Família. Ao aceitar, vocês vão aparecer nos contatos uns dos outros e ver quando cada um está online.</reason>
    </invite>
  </x>
  <circle-invite xmlns='urn:xmpp:isacloud:circle:0'
                 circle='f3k9x2' name='Família' icon='home'
                 invite='inv-7Qa' expires='2026-12-07T14:00:00Z'/>
  <body>isadora@isacloud.im convidou você para o círculo Família.</body>
</message>
```

- É um convite mediado comum (XEP-0045), sem `type` (= `normal`). O `<circle-invite>` é **filho direto da `<message>`**, fora do `<x>`.
- O `<body>` é só para clientes antigos. O `MessageParser` já desvia o convite mediado para o `MultiUserChatManager.handleMediatedInvite` e retorna antes de criar mensagem: **mantenha esse desvio**.
- O mesmo stanza chega quando alguém convida pelo menu normal "convidar para o grupo" dentro da sala do círculo (o servidor intercepta e troca pelo convite de círculo).

## 5. Mapa do código atual (pontos de entrada)

| Onde | O que faz hoje | O que muda |
|---|---|---|
| `src/main/java/eu/siacs/conversations/xml/Namespace.java` | constantes de namespace (já tem `ISACLOUD_QUOTE`) | `ISACLOUD_CIRCLE = "urn:xmpp:isacloud:circle:0"` |
| `im/conversations/android/xmpp/model/quote/IsacloudQuote.java` | modelo de extensão isaCloud com `@XmlElement` | molde para os modelos novos (seção 7.1) |
| `xmpp/manager/DiscoManager.java` | `hasServerFeature(...)`, `get(domínio)` → `InfoQuery` | `getServiceDiscoveryExtension(NS, "rooms-host")` etc. no `InfoQuery` do domínio |
| `xmpp/manager/AdHocCommandsManager.java` | `commandComplete(address, node, data)` | usado por todos os comandos de círculo |
| `xmpp/manager/EasyOnboardingManager.java` | `createInvitation()` (`urn:xmpp:invite#invite`) devolve `EasyOnboardingInvite` com `uri` e landing | o convite de círculo devolve os **mesmos campos**: reaproveite `validatedXmppUri` e `InvitationLanding` |
| `src/conversations/java/.../ui/EasyOnboardingInviteActivity.java` | tela de QR, link, compartilhar | reaproveitar para "Convidar para Família" |
| `parser/MessageParser.java` | desvia convite mediado e direto antes de criar mensagem | desviar também o `<circles-changed>` (seção 7.3) |
| `xmpp/manager/MultiUserChatManager.java` `handleMediatedInvite` / `handleInvite` | monta `Invite` e chama `PendingInviteManager.handleInvite` | passar o `<circle-invite>` adiante |
| `xmpp/manager/PendingInviteManager.java` | filtro de idade, bloqueio, desconhecidos, limite de 50, aceite com checagem de disco, `decline` mediado | regra de confiança e exceção do filtro (seção 7.4) |
| `entities/PendingInvite.java`, `persistance/PendingInviteStore.java`, `persistance/IsacloudDatabase.java` (versão 1) | pendências no banco próprio do isaCloud | colunas novas do círculo, `DATABASE_VERSION` 2 |
| `entities/Contact.java` `getTags()` e `im/conversations/android/model/DynamicTag.java` | etiquetas de grupo do roster, bloqueio, status | `DynamicTag.Circle` (seção 7.5) |
| `ui/adapter/ListItemAdapter.java` | mostra as etiquetas só com `SHOW_DYNAMIC_TAGS` (padrão desligado) ou bloqueio | etiqueta de círculo aparece sempre |
| `ui/StartConversationActivity.java` | tela de contatos, menu ⋮ | item "Círculos" (só com a feature) |
| `xmpp/Managers.java` | registro dos managers | registrar o `CircleManager` |

Os nomes acima foram conferidos no código em 30/11/2026. Se algo mudou de lugar, procure pelo nome da classe.

**Verificado no servidor, para não perder tempo:**
- A sala do círculo é `members_only` + `whois=anyone`: o `PendingInviteManager.resolveRoomInfo` a classifica como **grupo** (não canal), como deve ser.
- O Prosody 13 responde ao disco#info de sala oculta para quem ainda não é membro: o `accept()` (que roda `ensureMultiUserChatAsPerDisco`) passa.
- Ao entrar no círculo, o servidor publica o favorito da sala (XEP-0402, `autojoin='true'`). O app entra na sala pelo fluxo normal de favoritos, e o `PendingInviteManager.onJoined` limpa a pendência.

## 6. Comportamento esperado

### 6.1 Sem a feature

Nenhuma diferença visível: sem menu, sem etiquetas, convite da sala do círculo tratado como convite de grupo comum (o `<reason>` explica). É o caso das contas de outros servidores.

### 6.2 Regra de confiança do convite

Convite de círculo **só quando as duas coisas valem**:

1. tem o `<circle-invite>` no namespace do círculo;
2. o domínio do `from` da mensagem é igual ao `rooms-host` do disco#info **do domínio da própria conta**.

Senão, é convite de grupo comum, com o filtro de desconhecidos normal. Isso impede que qualquer sala de fora use a marca para furar o filtro.

Mesmo quando é de círculo confiável, só o filtro de desconhecidos é pulado: bloqueio, idade, a própria conta e o limite de 50 pendentes continuam valendo.

### 6.3 Convite de círculo válido nas solicitações pendentes

| Situação | O que fazer |
|---|---|
| Quem convidou não é contato e "Mostrar convites de desconhecidos" está desligado | **Guardar mesmo assim** (é a exceção) |
| Quem convidou é contato mútuo | Aparece nas solicitações e **não entra sozinho**: a pessoa decide (caso 4) |
| Quem convidou está bloqueado | Descartar, como hoje |
| `expires` já passou | Descartar |
| A leitura da seção 3.2 mostra que a conta já está nesse círculo | Descartar |
| Texto da solicitação | "{nome de quem convidou} te chamou para o círculo {name}" + o `<reason>` (aviso de privacidade) logo abaixo |
| Ícone | o ícone do círculo (seção 7.6), no lugar do avatar da sala |
| Aceitar | `accept()` como hoje; depois, refazer a leitura da seção 3.2 |
| Recusar | `decline()` como hoje (o `<decline>` mediado já vai para a sala) |
| A entrada falha com `registration-required` | "Esse convite não vale mais. Peça um novo a quem te convidou." e remover a pendência |

### 6.4 Erro ao convidar pela sala

Quando a pessoa convida pelo menu normal da sala do círculo e o servidor barra (limite, outro domínio, já é membro…), a resposta volta como **`<message type='error'>` vinda da sala**, com o mesmo elemento da seção 3.5 dentro do `<error>`. Mostre o texto da tabela (um toast/snackbar basta). Não é um IQ.

### 6.5 Contatos e sala

- Um contato mostra **uma etiqueta por círculo em comum** (nome + ícone). Tocar na etiqueta filtra a lista **pelo `id`** do círculo (dois círculos "Família" são filtros diferentes). Todas as etiquetas aparecem, quebrando linha, sem "+N".
- **Apagar um contato que é de círculo:** antes de apagar, avisar: "{Fulana} continua no círculo {Família}. Para sair do círculo, use a tela do círculo." O servidor não recria o contato nos logins seguintes.
- **Sala de círculo** = sala cujo JID está em algum `room` da leitura. Na tela da sala (detalhes da conversa), mostrar "Grupo do círculo {Família}" com atalho para a tela do círculo.
- **Sair da sala ≠ sair do círculo.** Ao sair da sala de um círculo, avisar: "Você continua no círculo e nos contatos de todos. Para sair do círculo, use a tela do círculo."

## 7. Implementação sugerida (por partes, cada uma testável)

### 7.1 Modelos de stanza

Pacote novo, por exemplo `im.conversations.android.xmpp.model.circle`, com `package-info.java` (`@XmlPackage(namespace = Namespace.ISACLOUD_CIRCLE)`) e uma classe `@XmlElement` por elemento: `Circles`, `Circle`, `Member`, `Pending`, `CirclesChanged` (`circles-changed`), `CircleInvite` (`circle-invite`) e os elementos de erro (`UnknownCircle`, `MembersLimit` etc., ou um só leitor que pega o nome do primeiro filho no namespace do círculo dentro do `<error>`). Siga o padrão do `IsacloudQuote` e confira que o processador de anotações registrou as classes (é ele que faz o `getExtension(...)` funcionar).

### 7.2 `CircleManager` (novo, em `xmpp/manager/`)

Um `AbstractManager`, registrado em `Managers.java`, que concentra:

- `isSupported()`: `hasServerFeature(ISACLOUD_CIRCLE)`.
- `roomsHost()`, `maxOwned()`, `maxMembers()`, `maxPendingInvites()` (30 convites pendentes por conta, somando os círculos): lidos de `getServiceDiscoveryExtension(ISACLOUD_CIRCLE, campo)` no `InfoQuery` do domínio. Sem valor, `null` (e a UI mostra sem número).
- `refresh()`: o IQ da seção 3.2, guardando o resultado num cache **por conta** (memória + tabela no `IsacloudDatabase`, para a lista abrir já com as etiquetas offline). Chamado depois do login (quando o roster estiver carregado) e a cada `<circles-changed>`. Junte chamadas próximas (um refresh por vez; se chegar outro aviso durante, refaça uma vez ao terminar).
- Um método por comando da seção 3.4, devolvendo `ListenableFuture`. Depois de qualquer comando com sucesso, chamar `refresh()` (o aviso também chega, mas o refresh imediato deixa a tela certa sem esperar).
- `circlesOf(contactJid)`, `circleByRoom(roomJid)`, `isCircleRoom(roomJid)`: consultas ao cache para etiquetas, sala e convites.
- Notificar a UI quando o cache mudar (o mesmo caminho que o app já usa para atualizar listas, como `service.updateConversationUi()` / listeners de roster).

Cuidados:
- Se o app guarda as features entre retomadas de sessão (XEP-0198), confira que a feature continua lá depois de uma retomada (foi uma armadilha da mensagem agendada).
- O resultado da leitura é a verdade: substitua o cache inteiro da conta a cada leitura (círculo que sumiu da resposta some do cache).
- Conta apagada do app: apagar o cache dela (o `PendingInviteStore.pruneOrphans` é o exemplo).

### 7.3 Aviso de mudança no `MessageParser`

Antes do desvio dos convites, se a mensagem tem `CirclesChanged` **e** `from` é exatamente o domínio da conta (sem localpart nem resource): `getManager(CircleManager.class).refresh()` e `return`. Com `from` diferente, ignorar o elemento (e seguir o fluxo normal da mensagem).

### 7.4 Convite pendente com a marca

- `MultiUserChatManager.handleMediatedInvite`: ler `message.getExtension(CircleInvite.class)` e levar ao `PendingInviteManager.handleInvite` (parâmetro novo, anulável).
- `PendingInviteManager.handleInvite`: aplicar a regra de confiança da seção 6.2 (`room.getDomain()` comparado com `CircleManager.roomsHost()`). Se for de círculo confiável:
  - pular só o filtro de desconhecidos (bloqueio, idade, própria conta e limite de 50 continuam valendo);
  - descartar se `expires` passou ou se o cache diz que a conta já está no círculo;
  - gravar `circle_id`, `circle_name`, `circle_icon` e `circle_expires` na pendência.
- `PendingInvite` + `PendingInviteStore` + `IsacloudDatabase`: as quatro colunas novas, anuláveis. Suba `DATABASE_VERSION` para 2 com um bloco `if (oldVersion < 2 && newVersion >= 2)` de `ALTER TABLE … ADD COLUMN` (o comentário no `onUpgrade` já pede esse formato). Veja `docs/decisoes-banco-e-migrations.md` no repositório do Android.
- Uma pendência gravada antes como convite comum e atualizada com a marca passa a ser de círculo (a gravação já substitui por sala).
- UI das solicitações pendentes: texto e ícone da seção 6.3; para `registration-required` na entrada, a mensagem própria.
- Depois de aceitar: `CircleManager.refresh()`.

### 7.5 Etiquetas

- `DynamicTag.Circle(String id, String name, String icon)` (record novo).
- `Contact.getTags()`: acrescentar as etiquetas de círculo vindas do `CircleManager` e **tirar da lista de `RosterGroup` os grupos que são nome de círculo do contato** (o servidor põe o contato também no grupo do roster com o nome do círculo; sem isso a etiqueta aparece duas vezes quando `SHOW_DYNAMIC_TAGS` estiver ligada).
- `ListItemAdapter`: mostrar as etiquetas quando houver alguma `Circle`, mesmo com `SHOW_DYNAMIC_TAGS` desligada; nesse caso, mostrar **só** as de círculo (e a de bloqueio, como hoje).
- O clique na etiqueta já chega no `onTagClickedListener`: para `Circle`, filtrar pelo `id`.
- Mostrar **todas** as etiquetas de círculo, quebrando linha, sem "+N". Valem também na linha "Notas para si mesmo" de cada conta (mostra todos os círculos da conta) e nos detalhes do contato, abaixo de "Visto por último"; tocar numa etiqueta ali abre a tela do círculo.

### 7.6 Ícones

Mapear as 10 chaves para Material Symbols, por exemplo: `home` → home, `heart` → favorite, `users` → group, `star` → star, `briefcase` → work, `school` → school, `ball` → sports_soccer, `paw` → pets, `plane` → flight, `music` → music_note. O iOS usa SF Symbols equivalentes; o importante é a chave, não o desenho.

### 7.7 Telas

Acesso: botão **"Círculos"** na barra da lista de contatos (`StartConversationActivity`), ao lado do **+**, só com a feature. Não deixe só no menu ⋮: no iOS ele saiu do menu do + de propósito.

1. **Lista de círculos:** ícone, nome, meu papel (Dona / Admin / Membro) e número de pessoas. Botão "Criar círculo". Vazio: "Junte a família ou a turma num círculo: todo mundo já entra nos contatos de todo mundo." Convites recebidos **não** aparecem aqui (ficam nas solicitações pendentes).
2. **Novo círculo:** nome (até 40), grade com os 10 ícones, aviso de privacidade ("Quem está no círculo vê quando os outros estão online.") e os limites vindos do servidor. Sem interruptor de sala.
3. **Detalhe do círculo:**
   - cabeçalho com o avatar do círculo (seção 7.9), nome, "Renomear" (owner/admin) e "Abrir grupo" (a sala). Se a sala não está na lista de conversas, o botão é **"Ingressar no grupo"** (seção 7.10);
   - "Convidar pessoa nova" → comando `invite` → `EasyOnboardingInviteActivity` com título "Convidar para {Família}" e a validade ("vale para uma pessoa · expira em 7 dias"); mostrar quantos convites restam (`invites-left`);
   - "Adicionar contato existente" → seletor de contatos **do mesmo domínio do círculo** (os outros aparecem desabilitados, com "só contas de {domínio}") → `invite-existing`;
   - membros com papel; ações conforme a tabela de permissões do contrato (seção 3): promover/rebaixar (owner), transferir (owner), remover (owner; admin só `member`);
   - convites pendentes: quem convidou, para quem (ou "link"), validade, "Cancelar" (owner/admin em todos; membro nos próprios);
   - "Sair do círculo" e, para a dona, "Apagar círculo".
4. **Remover / sair / apagar:** diálogo com a escolha "Só do círculo" (padrão) ou "Também dos contatos de todos do círculo", com uma linha explicando que contatos que já existiam antes, ou que outro círculo em comum mantém, continuam.
5. **Sala do círculo:** "Grupo do círculo {Família}" nos detalhes da conversa, com atalho para o detalhe do círculo.

Os mockups de referência estão descritos na seção "Telas" de `docs/analise-circulos.md`. Mantenha o visual atual do app (cores da marca: azul `#1781ad`, rosa `#fe006d`).

### 7.8 Textos

Todo texto novo em inglês no `values/strings.xml` **e** a tradução em `values-pt-rBR/strings.xml` (prefira um arquivo próprio, `strings_circles.xml`, como já é feito para gifs e figurinhas). Os textos pt-BR das seções 3.5, 6.3 e 6.5 são os oficiais: os dois apps usam os mesmos. As demais frases oficiais, copiadas de `isaCloud/localization/pt-BR.lproj/Localizable.strings` (seções "Círculos de contatos" e "Círculos: ajustes de interface"), são estas. Nos placeholders, `%@` vira `%s`, `%lld` vira `%d` e `%1$@` vira `%1$s`:

- Convite: "%1$s te chamou para o círculo %2$s"; "Esse convite não vale mais. Peça um novo a quem te convidou."; "O convite para o círculo %s não vale mais. Peça um novo a quem te convidou." (alerta nos contatos).
- Limites: "Você pode criar até %d círculos."; "Até %d pessoas por círculo, contando os convites."; "Você já tem todos os convites possíveis esperando resposta. Cancele algum ou espere a pessoa aceitar."
- Criação: "Quem está no círculo vê quando os outros estão online."
- Saída e remoção: "Você continua no círculo e nos contatos de todos. Para sair do círculo, use a tela do círculo."; "%1$s continua no círculo %2$s. Para sair do círculo, use a tela do círculo."; "Só do círculo"; "Também dos contatos de todos do círculo"; "Contatos que já existiam antes, ou que outro círculo em comum mantém, continuam."
- Grupo, etiquetas e lista: "Grupo do círculo %s"; "Círculo: %s"; "Mostrar só o círculo %s"; "Tirar o filtro do círculo"; "Convites para círculos (%d)"; "Adicionar pelo endereço"; "Sem assunto"; "Ingressar no grupo"; "Ingressar no canal".

### 7.9 Interface: avatar, seletor, membros e detalhes do grupo

- **Avatar do círculo:** degradê de (255,0,111) (`#FF006F`) para (23,128,173) (`#1780AD`), com o ícone do círculo em branco no centro, para não parecer grupo comum. Na sala de círculo, o mesmo ícone aparece como selo no avatar da sala.
- **Etiquetas:** seção 7.5.
- **Detalhes do grupo e do canal:** sem os rótulos "Nome do grupo:" e "Assunto do grupo:". Renomear pelo lápis ao lado do nome no topo, só dona e admin. O assunto aparece sem rótulo, com um lápis no fim; sem assunto, "Sem assunto".
- **Lista de membros:** a própria conta primeiro, com o selo "Você"; depois por papel (dono, admin, moderador, membro, visitante); dentro do papel, por nome sem acento e sem diferença de maiúscula e minúscula.
- **Seletor de contatos:** busca no topo; botão de confirmar com contador, "Adicionar (N)"; voltar cancela sem adicionar nada. O cartão **"Adicionar pelo endereço"** aparece só em grupos privados e canais, **nunca** numa sala de círculo (lá os membros entram só pela tela do círculo).
- **Adicionar contato existente ao círculo:** o mesmo seletor, com busca no topo e um alerta com o endereço da conta.
- **Nome do botão de entrar numa sala:** "Ingressar" (nunca "Entrar").

### 7.10 Comportamentos e armadilhas (o que o iOS encontrou nos testes)

- **Sala do círculo fora da lista:** na tela do círculo, o botão **"Ingressar no grupo"** entra como **sala** (entra no MUC e grava o bookmark) e só abre o chat depois que a sala existe como MUC. **Cuidado:** nunca use o caminho de adicionar contato para isso; no iOS, isso mandou pedido de contato ao JID da sala.
- **Saiu ou foi removido do círculo:** a sala perde a afiliação e manda status 301, 307 ou 321. Faça assim: sala de círculo **some da lista em silêncio**, como "Remover da lista", e o histórico local vai junto. Grupo ou canal comum: **sem banner de erro vermelho** com o JID; mostre um aviso neutro com o **nome** da sala, por uns 6 segundos.
- **Sair da sala de um círculo:** confirmação com o texto da seção 6.5. Sair da sala não é sair do círculo.
- **Convite falso:** marca de círculo com sala fora do `rooms-host` é convite de grupo comum, com o filtro normal (caso 7).
- **Convite de círculo verdadeiro:** passa pelo filtro de desconhecidos (seção 6.2).
- **Tipo da sala no convite pendente:** o tipo (grupo ou canal) vem do disco#info da sala. Sem `muc_membersonly`, vira canal; então um "convite" de algo que não é sala pode aparecer como canal. É aceitável, mas se a resposta não tiver identidade de conferência, o Android pode descartar o convite.
- **Sala de círculo sem endereço livre:** ver 7.9.

## 8. Testes

Não existe servidor de testes para os círculos: o recurso está em produção. **Não use o `guest.isacloud.cc`** (decisão de 30/11/2026). Use contas de teste em `isacloud.im` e lembre que os limites valem para elas (5 círculos por dona, 30 convites pendentes por conta). Para experimentar o protocolo sem tocar em produção, há um Prosody em Docker com o módulo em `isacloud-custom-plugins/circles/teste/` (`./run.sh`, cenário em `cenario.cjs`).

Contas de teste em `isacloud.im`: poli, poli2, pipoca, luneta e pompom (as senhas ficam fora do repositório). Para agir como a outra pessoa contra o servidor de verdade, use `isacloud-custom-plugins/circles/teste/circulo.cjs`, com os comandos `ler`, `criar`, `convidar`, `cancelar`, `renomear`, `papel`, `remover`, `sair`, `apagar`, `convites`, `entrar`, `falar`, `falso` e `tirar-contato`. As credenciais ficam num arquivo fora do repositório, apontado por `CONTA=...` (duas linhas: JID e senha); o script nunca imprime a senha.

Os **16 casos da seção 10 do contrato** são o roteiro, iguais no iOS e no Android. No iOS, os 16 passaram em 01/12/2026 no `.dev`; o caso 8 e o limite de 20 pessoas ficaram cobertos pelos testes do servidor em Docker. Peça ao Android os 16 casos e combine a saída no mesmo dia que o iOS. Os que mais quebram no app:

- caso 3: convite de quem **não** é contato, com "Mostrar convites de desconhecidos" **desligado** → aparece com o texto de círculo;
- caso 4: convite de quem **já** é contato mútuo → aparece e **não** entra sozinho;
- caso 6: aceitar depois de `cancel-invite` → "Esse convite não vale mais";
- caso 7: `<circle-invite>` de uma sala fora do `rooms-host` → convite de grupo comum (dá para simular com uma sala no `conference.isacloud.cc` mandando o stanza à mão pelo console XML);
- caso 13: dois círculos "Família" → duas etiquetas, filtros separados;
- caso 16: app antigo → o convite aparece como grupo comum e aceitar funciona.

Testar também: retomada de sessão (feature e cache continuam), app reaberto offline (etiquetas vêm do cache), conta apagada do app (cache some).

## 9. Fora do escopo (agora)

- App Link (abrir o link do convite direto no app): opcional, para depois, junto com o do iOS.
- Tela de círculos no isaCloud Web.
- Qualquer mudança no servidor. Se o app precisar de algo que o contrato não tem, pare e registre a dúvida; o contrato muda nos três lados juntos.

## 10. Pronto quando

- [ ] Sem a feature, nada de círculos aparece.
- [ ] Leitura, cache e aviso de mudança funcionando, inclusive depois de retomada de sessão.
- [ ] Convite de círculo confiável passa pelo filtro de desconhecidos, com texto e ícone próprios; o falso cai como convite comum.
- [ ] Etiquetas de círculo sempre visíveis, filtro por `id`, sem duplicar com o grupo do roster.
- [ ] Telas de lista, criação, detalhe, convite (link e conta existente), papéis, remoção/saída/apagar com escopo.
- [ ] Erros com os textos da seção 3.5, inclusive o erro do convite pela sala (seção 6.4).
- [ ] Limite de 30 convites pendentes por conta, somando os círculos, com a vaga voltando ao aceitar, cancelar ou vencer; o número vem de `max-pending-invites`.
- [ ] "Ingressar no grupo" na tela do círculo entra como sala; remoção de sala de círculo some em silêncio; grupo comum mostra aviso neutro com o nome (seção 7.10).
- [ ] Avatar do círculo, selo na sala, etiquetas quebrando linha, seletor e detalhes do grupo como na seção 7.9.
- [ ] Avisos de "sair da sala" e "apagar contato de círculo".
- [ ] Strings pt-BR, `CHANGELOG.md` e `docs/CHANGELOG-users.md`.
- [ ] Os 16 casos da seção 10 do contrato passando, combinados com o iOS para sair no mesmo dia.
