# Plano de implementação: círculos de contatos no iOS

Plano para implementar os **círculos de contatos** no isaCloud iOS (fork do Monal). Ele segue o contrato à risca e não muda o servidor.

- **Contrato (a regra do fio):** `docs/contrato-circulos.md`. Na dúvida, o contrato manda.
- **Porquês das decisões:** `docs/analise-circulos.md`.
- **Guia do Android (mesmo recurso, mesmos textos):** `docs/guia-circulos-android.md`. As seções de protocolo, erros, regras de produto e testes valem igualmente aqui e não são repetidas por inteiro.
- **Servidor:** `mod_isacloud_circles` em `isacloud-custom-plugins` (branch `feature/circulos`, pasta `circles/`).

**Estado em 30/11/2026:** o servidor está em produção desde 30/11/2026 em `isacloud.im`, `xmpp.social.br` e `voz.social.br`, e as salas dos círculos ficam em `groups.isacloud.cc`. Nada foi implementado no iOS. **iOS e Android saem no mesmo dia.**

Namespace: **`urn:xmpp:isacloud:circle:0`**.

## 1. O que já funciona sem mexer no app (fase 1)

- Quem se registra pelo link de convite de círculo já entra com os contatos de todos e com a sala nos favoritos (é tudo servidor; o app só faz o `preauth` que já faz).
- Convite de conta existente chega como convite de grupo nas solicitações pendentes, com o `<reason>` explicando o círculo. Aceitar entra no círculo.
- Limitação de hoje: com "Mostrar convites de desconhecidos" desligado, o convite de um primo que não é contato é descartado. É isso que a exceção do item 4 resolve.

## 2. Mapa do código (pontos de entrada)

| Onde | O que faz hoje | O que muda |
|---|---|---|
| `Monal/Classes/MLIQProcessor.m` (~linha 686) | grava `connectionProperties.serverDiscoFeatures` a partir do disco#info do domínio | guardar também os campos do formulário do círculo (`rooms-host`, `max-owned`, `max-members`, `max-pending-invites`); o `isaCloudMaxFilesizeFromUploadDiscoInfo` no topo do arquivo é o molde para ler campo de formulário |
| `Monal/Classes/MLXMPPConnection.h` | `serverDiscoFeatures`, `accountDiscoFeatures`, `discoveredAdhocCommands` | propriedade nova para os valores do formulário do círculo |
| `Monal/Classes/xmpp.m` (~linha 4413) | `supportsScheduledMessages` e os IQs do agendamento | molde para `supportsCircles` e os IQs/comandos dos círculos |
| `Monal/Classes/xmpp.m` (~linha 6073) | `createInvitationWithCompletion:` (`urn:xmpp:invite#invite`, `uri`/`landing-url`) | molde para o comando `invite` do círculo, que devolve os **mesmos campos** |
| `Monal/Classes/MLMessageProcessor.m` (~linha 140) | desvia `headline` de pubsub antes do resto | desviar também o `<circles-changed>` (item 3) |
| `Monal/Classes/MLMucProcessor.m` (~linhas 605–760) | `isaCloudHandleInviteToRoom:…message:` (filtros de idade, própria conta, bloqueio, desconhecidos, já na sala, limite de 50), aceite, recusa com `<decline>`, disco#info da sala pendente | regra de confiança, exceção do filtro e dados do círculo (item 4) |
| `Monal/Classes/DataLayerMigrations.m` (`updateISACloudDB:toVersion:`, hoje até 11) | tabela `isacloud_pending_invites` (versão 8) | versão 12: colunas do círculo na pendência + tabela do cache dos círculos |
| `Monal/Classes/DataLayer.m` | `isaCloudSavePendingInviteForRoom:…`, `isaCloudPendingInvites` etc. | gravar/ler as colunas novas e o cache |
| `Monal/Classes/ContactsView.swift` | lista de contatos, `PendingInviteRow` (~linha 142), `InvitationMenu` (~linha 544), remoção de contato (~linha 16) | etiquetas, filtro, texto do convite de círculo, menu "Círculos", aviso ao apagar contato de círculo |
| `Monal/Classes/ContactDetails.swift` | detalhes do contato e da sala; "Leave Group" (~linha 746); `removeFromRoster` (~linha 88) | "Grupo do círculo {X}", aviso ao sair da sala de círculo, aviso ao apagar contato de círculo |
| `Monal/Classes/MLContact.m` | já tem `rosterGroups` | **não** usar para decidir etiqueta (nomes repetem); as etiquetas vêm do cache dos círculos |
| `isaCloud/localization/pt-BR.lproj/Localizable.strings` | traduções do isaCloud (ver `docs/traducoes.md`) | todos os textos novos |

Os nomes foram conferidos no código em 30/11/2026. Se algo mudou de lugar, procure pelo nome do método.

**Verificado no servidor:**
- A sala do círculo é `members_only` + `whois=anyone`: o `isaCloudQueryInfoOfPendingRoom:` a classifica como grupo.
- O Prosody 13 responde ao disco#info de sala oculta para quem ainda não é membro.
- Ao entrar no círculo, o servidor publica o favorito da sala (XEP-0402, `autojoin='true'`): o app entra pelo fluxo normal de favoritos.
- O convite de círculo tem `<body>` de reserva para clientes antigos. O `MLMucProcessor` já trata o convite mediado antes de virar mensagem: manter assim.
- Os comandos aceitam `action='execute'` com o formulário já preenchido (é o que o app já faz no `urn:xmpp:invite#invite`). O servidor **não** repete o `<command>` na resposta de erro.

## 3. Passos (em ordem, cada um testável no `.dev`)

### Passo 1 — Descoberta

- `-(BOOL) supportsCircles` em `xmpp.m`: `serverDiscoFeatures` contém `urn:xmpp:isacloud:circle:0`.
- No `MLIQProcessor.m`, ao processar o disco#info do domínio, ler o formulário com `FORM_TYPE` = `urn:xmpp:isacloud:circle:0` e guardar os quatro campos em `connectionProperties` (por exemplo, um `NSDictionary* isaCloudCircleInfo`). Sem `rooms-host`, nenhum convite é tratado como de círculo.
- Conferir depois de uma **retomada de sessão** (XEP-0198) que os valores continuam lá (foi uma armadilha da mensagem agendada).

### Passo 2 — Leitura e cache

- IQ `get` `<circles xmlns='urn:xmpp:isacloud:circle:0'/>` para a própria conta (molde: os IQs do agendamento).
- Cache no banco, migração `updateISACloudDB:db toVersion:12`:
  - tabela `isacloud_circles` (`account_id`, `circle_id`, `name`, `icon`, `role`, `room`, `invites_left_today`, `json` com membros e pendentes; chave `account_id` + `circle_id`);
  - a leitura **substitui** o cache inteiro da conta (círculo que sumiu da resposta sai do banco);
  - conta removida do app: apagar o cache dela.
- Quando buscar: depois do login, com o roster carregado, e a cada aviso (passo 3). Um refresh por vez; se chegar aviso durante, refazer uma vez ao terminar.
- Notificação nova (por exemplo, `kMonalIsaCloudCirclesUpdated`) para as telas.
- Lembrete do C18: se usar alguma chave nova de `@defaultsDB`, ela precisa de padrão antes da tela que a lê (ver `docs/analises-crashes.md`).

### Passo 3 — Aviso de mudança

Em `MLMessageProcessor.m`, junto do desvio de headline de pubsub: se a mensagem é `type='headline'`, tem `{urn:xmpp:isacloud:circle:0}circles-changed` e `from` é exatamente o domínio da conta, disparar o refresh do passo 2 e `return nil`. Com `from` diferente, ignorar o elemento. Não vira notificação nem mensagem.

### Passo 4 — Convite pendente com a marca

Em `isaCloudHandleInviteToRoom:…message:`:

1. Ler `{urn:xmpp:isacloud:circle:0}circle-invite` (filho direto da mensagem) com `circle`, `name`, `icon`, `invite`, `expires`.
2. **Regra de confiança:** é de círculo só se a marca existe **e** o domínio do `from` (a sala) é igual ao `rooms-host` do passo 1. Senão, segue como convite comum.
3. Se é de círculo confiável:
   - pular **só** o filtro de desconhecidos (o passo 5 do método); idade, própria conta, bloqueio, "já está na sala" e o limite de 50 continuam;
   - descartar se `expires` já passou ou se o cache diz que a conta já está nesse círculo;
   - gravar `circle_id`, `circle_name`, `circle_icon` e `circle_expires` na pendência (colunas novas em `isacloud_pending_invites`, na migração 12, anuláveis).
4. `PendingInviteRow`: para pendência de círculo, o texto "{nome de quem convidou} te chamou para o círculo {name}", o `<reason>` como linha de aviso e o ícone do círculo.
5. Aceitar: `isaCloudAcceptInviteToRoom:` como hoje, e depois o refresh do passo 2. Se a entrada voltar com `registration-required`: "Esse convite não vale mais. Peça um novo a quem te convidou." e apagar a pendência.
6. Recusar: `isaCloudDeclineInviteToRoom:` como hoje (o `<decline>` mediado já vai para a sala).

Erro ao convidar **pela sala** (menu normal de convite dentro do grupo do círculo): o servidor responde com `<message type='error'>` vinda da sala, com o elemento de erro do círculo dentro do `<error>`. Mostrar o texto da tabela de erros (seção 3.5 do guia do Android).

### Passo 5 — Etiquetas e filtro

- Na lista de contatos, cada contato mostra **uma etiqueta por círculo em comum** (ícone + nome), vinda do cache. Sempre visível, sem opção.
- Tocar na etiqueta filtra a lista **pelo `circle_id`** (dois "Família" são filtros diferentes).
- Ícones (SF Symbols): `home` → house.fill, `heart` → heart.fill, `users` → person.2.fill, `star` → star.fill, `briefcase` → briefcase.fill, `school` → graduationcap.fill, `ball` → soccerball, `paw` → pawprint.fill, `plane` → airplane, `music` → music.note. Chave desconhecida = `users`. O Android usa Material equivalentes; o importante é a chave.

### Passo 6 — Comandos

Em `xmpp.m`, um método por comando do contrato (seção 6), no molde do `createInvitationWithCompletion:`, com o formulário `submit` já preenchido (`FORM_TYPE` = `urn:xmpp:isacloud:circle:0`) e um bloco de conclusão com o resultado ou o erro:

`create` (`name`, `icon`), `invite` (`circle`), `invite-existing` (`circle`, `jid`), `cancel-invite` (`circle`, `invite`), `rename` (`circle`, `name`, `icon`), `set-role` (`circle`, `jid`, `role`), `transfer` (`circle`, `jid`), `remove` (`circle`, `jid`, `scope`), `leave` (`circle`, `scope`), `delete` (`circle`, `scope`).

- Erro: ler o primeiro filho do `<error>` no namespace do círculo e mapear para o texto da tabela de erros; sem elemento conhecido, usar o `<text>` do servidor (já em pt-BR). Os números dos textos (20, 5) vêm do passo 1.
- Depois de qualquer comando com sucesso, refresh do passo 2.

### Passo 7 — Telas (SwiftUI)

Acesso: "Círculos" no menu "+" da `ContactsView`, ao lado do `InvitationMenu`, só para contas com `supportsCircles`.

1. **Círculos:** lista com ícone, nome, meu papel (Dona / Admin / Membro) e número de pessoas; "Criar círculo". Vazio: "Junte a família ou a turma num círculo: todo mundo já entra nos contatos de todo mundo." Com mais de uma conta, escolher a conta como o `InvitationMenu` faz.
2. **Novo círculo:** nome (até 40), grade com os 10 ícones, aviso de privacidade ("Quem está no círculo vê quando os outros estão online.") e os limites do servidor.
3. **Detalhe do círculo:**
   - cabeçalho com ícone, nome, "Renomear" (owner/admin) e "Abrir grupo" (a sala);
   - "Convidar pessoa nova" → `invite` → a mesma tela de QR/link/compartilhar do `InvitationMenu`, com título "Convidar para {Família}", validade ("vale para uma pessoa · expira em 7 dias") e convites restantes (`invites-left`);
   - "Adicionar contato existente" → seletor de contatos do **mesmo domínio do círculo** (os outros desabilitados, com "só contas de {domínio}") → `invite-existing`;
   - membros com papel e ações conforme a tabela de permissões do contrato (seção 3);
   - convites pendentes: quem convidou, para quem (ou "link"), validade, "Cancelar";
   - "Sair do círculo" e, para a dona, "Apagar círculo".
4. **Remover / sair / apagar:** escolha "Só do círculo" (padrão) ou "Também dos contatos de todos do círculo", com a linha explicando que contatos de antes, ou mantidos por outro círculo em comum, continuam.
5. **Sala do círculo** (`ContactDetails.swift` da sala): "Grupo do círculo {Família}" com atalho para o detalhe.
6. **Avisos:**
   - sair da sala de círculo ("Leave Group"): "Você continua no círculo e nos contatos de todos. Para sair do círculo, use a tela do círculo.";
   - apagar contato de círculo (`ContactsView` e `ContactDetails`): "{Fulana} continua no círculo {Família}. Para sair do círculo, use a tela do círculo."

Os textos pt-BR do guia do Android são os oficiais: os dois apps usam os mesmos.

### Passo 8 — Textos, changelog e registro

- Cada texto novo com a chave em inglês no código e a tradução pt-BR em `isaCloud/localization/pt-BR.lproj/Localizable.strings` (regra em `docs/traducoes.md`).
- `CHANGELOG.md` técnico + linha simpática no `CHANGELOG-USERS.md` (emoji no começo, sem jargão). Sugestão: "👨‍👩‍👧 Chegaram os Círculos: junte a família ou a turma e todo mundo já aparece nos contatos de todo mundo, com um grupo só de vocês."
- Atualizar `docs/decisoes.md` (seção dos círculos) e a frente dos círculos no `ROADMAP.md`.

## 4. Cuidados específicos do iOS

- **`ObservableKVOWrapper`:** ler membros do wrapper com tipo explícito (crash do build 77, ver `docs/analises-crashes.md`).
- **Extensão de notificação:** o `<circles-changed>` é headline sem `<body>` e não gera push; a extensão não precisa tratar nada. Mesmo assim, não deixe o processamento dele abrir transação no banco dentro da extensão.
- **Banco:** a migração é só do lado isaCloud (`updateISACloudDB`), sem tocar na escada de migrações do Monal.
- **Conta de outro servidor:** sem a feature, nada aparece. Contas de `xmpp.social.br` e `voz.social.br` têm círculos próprios (o círculo pertence ao domínio de quem criou).

## 5. Testes

Validação no `.dev` e no iPhone (créditos baixos: o simulador só compila; o log exportado vai para o iCloud Drive). Contas de teste em `isacloud.im`, com os limites reais (5 círculos por dona, 30 convites pendentes por conta). **Não usar o `guest.isacloud.cc`.** Para experimentar o protocolo sem tocar em produção: `isacloud-custom-plugins/circles/teste/` (Prosody em Docker).

Roteiro: os **16 casos da seção 10 do contrato**, os mesmos do Android. Além deles: retomada de sessão (feature e cache continuam), app aberto offline (etiquetas vêm do cache), conta removida do app (cache some), e convite de círculo recebido com o app fechado (aparece nas pendentes ao abrir).

Resultado (01/12/2026, no `.dev`): os 16 casos passaram; o caso 8 e o limite de 20 pessoas ficam cobertos pelos testes do servidor em Docker.

## 6. Fora do escopo (agora)

- Universal Link do convite (junto com o da conferência Galene, depois).
- Tela de círculos no isaCloud Web.
- Mudanças no servidor ou no contrato sem combinar com o Android.

## 7. Pronto quando

- [x] Sem a feature, nada de círculos aparece.
- [x] Leitura, cache e aviso de mudança funcionando, inclusive após retomada.
- [x] Convite de círculo confiável passa pelo filtro de desconhecidos com texto e ícone próprios; o falso cai como convite comum.
- [x] Etiquetas sempre visíveis e filtro por `id`.
- [x] Telas de lista, criação, detalhe, convite (link e conta existente), papéis e remoção/saída/apagar com escopo.
- [x] Erros com os textos oficiais, inclusive o do convite pela sala.
- [x] Avisos de sair da sala e de apagar contato de círculo.
- [x] Traduções, `CHANGELOG.md`, `CHANGELOG-USERS.md`, `docs/decisoes.md` e `ROADMAP.md`.
- [x] Os 16 casos do contrato passando no `.dev` (01/12/2026; caso 8 e o limite de 20 pessoas cobertos pelos testes do servidor em Docker; caso 16 com o Android atual).
- [ ] Android com círculos, para sair no mesmo dia do iOS (continua pendente).
