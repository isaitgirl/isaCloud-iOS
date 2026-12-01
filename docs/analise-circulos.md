# Análise: círculos de contatos (ex.: "Família")

Data: 30/11/2026. Decisões tomadas em 30/11/2026 (seção abaixo).

Status: **servidor em produção desde 30/11/2026** (`mod_isacloud_circles` e `mod_isacloud_measure_circle` em isacloud.im, xmpp.social.br e voz.social.br; `isacloud-custom-plugins`, pasta `circles/`). Apps ainda sem implementação: o plano do iOS está em `docs/implementacao-circulos-ios.md` e o guia do Android em `docs/guia-circulos-android.md`. A parte de servidor desta análise ficou como registro; onde ela e o contrato divergem (nomes de namespace e de comandos), vale o `docs/contrato-circulos.md`.

## Objetivo

Uma pessoa cria um círculo (por exemplo, "Família"), convida os familiares a se registrarem no isaCloud, e quem entra no mesmo círculo já nasce com os outros membros no roster. Tudo isso **sem** separar por VirtualHost e sem o `mod_roster_allinall`, que põe todas as contas do host no roster de todo mundo. Vale para o isaCloud iOS e o isaCloud Android.

## Decisões (30/11/2026)

| Tema | Decisão |
|---|---|
| Quem cria | Qualquer usuário. Quem cria vira dono. Limite de círculos por pessoa e de membros por círculo (uns 20). |
| Quem convida | **Qualquer membro** do círculo. |
| Administração | O círculo pode ter **mais de um admin**. O dono promove e rebaixa admins. |
| Host | O convite sempre registra a pessoa **no host de quem criou o círculo**. Um círculo vive num VirtualHost só. |
| Conta que já existe | Tem que dar para convidar quem já tem conta **no mesmo VirtualHost**. |
| Convite pendente para conta existente | Vai como **convite para a sala do círculo** e cai nas **solicitações pendentes** que o iOS e o Android já têm para grupos e canais (inclusive para quem já é contato). Aceitar = entrar no círculo; recusar = descartar. |
| Componente das salas | **`groups.isacloud.cc`**, separado do `conference`, com a configuração ajustada (histórico, MAM, push, só contas locais). |
| Sala do círculo | **Existe sempre** (decidido em 30/11/2026). Ela é a "porta" do convite de conta existente. Quem não quiser a conversa em grupo sai da sala ou a silencia. |
| Etiquetas | Os dois apps mostram **sempre** as etiquetas dos círculos, independentemente de opção. Grupos do roster que não são círculo seguem a regra atual de cada app. |
| Remoção | Quem remove escolhe: **só do círculo** ou **também dos contatos de todos os integrantes**. O servidor guarda a origem de cada par de contatos, como sugerido na seção "Remoção". |
| Limites | Convites pendentes contam nas 20 vagas, há limite de 30 convites pendentes por conta convidante, e convite de círculo passa pelo `registration_guard`. |
| Filtro de desconhecidos | Convite com a marca `circle-invite` vindo da sala do círculo **no host da própria conta** passa pelo filtro "Mostrar convites de desconhecidos", nos dois apps. |
| Afiliação na sala | Só no aceite (entrada na sala). O módulo substitui, nas salas de círculo, a afiliação automática que o Prosody dá no convite. |
| Versões antigas dos apps | Aceitas como estão: veem um convite de grupo comum, e o `<reason>` explica que é um círculo. |
| Página do convite | Mostra "Fulana te chamou para o círculo Família", com o nome do círculo e de quem convidou. |
| App Link / Universal Link | Opcional, para depois (ver seção própria). |

## Como o Snikket faz

No Snikket, o círculo é montado só no servidor, com três módulos da comunidade:

| Peça | O que faz |
|---|---|
| `mod_groups_internal` | Guarda os grupos no banco (não em arquivo de config). Ao incluir um membro, cria **inscrição mútua já aprovada** entre todos do grupo, com o nome do círculo como grupo do roster. Opcionalmente cria uma sala (MUC) do círculo. |
| `mod_invites_groups` | Quando alguém se registra por um convite que traz `additional_data.groups`, coloca a conta nova nesses grupos. |
| `mod_groups_muc_bookmarks` | Põe nos favoritos de cada membro a sala do círculo. |

O Prosody 13 já tem `invites.create_group(group_ids, ...)`, que cria um convite de registro com os grupos embutidos. O próprio `mod_invites` só anuncia suporte a convites para grupos quando o `invites_groups` está ativado.

O Snikket também tem o `mod_invites_default_group`, que joga no grupo `default` os convites de contato criados pelo app sem grupo.

Dois detalhes importam:

- **No Snikket, só o admin do servidor cria círculos**, pelo portal web (`http_admin_api`). Usuário comum nem cria convite: `allow_contact_invites = false`. No isaCloud a decisão é o contrário: qualquer um cria e qualquer membro convida.
- **O snikket-ios não sabe o que é círculo.** Ele só abre o link de convite (`preauth`) e mostra o roster que o servidor manda. Os contatos aparecem porque o servidor gravou as inscrições.

## O que o isaCloud já tem

- `mod_groups_internal.lua` já está instalado em `isacloud-custom-plugins`, mas **não está ativado**. `groups_muc_host` está configurado, só que apontando para `conference.isacloud.cc`, o host dos canais públicos.
- Convites XEP-0401 já funcionam (`invites`, `invites_adhoc`, `invites_register_web`, `invites_page`), com `allow_user_invites = true`, e o app já gera convite pelo menu "+" dos contatos (`InvitationMenu` em `Monal/Classes/ContactsView.swift`, comando `urn:xmpp:invite#invite` em `xmpp.m`).
- O módulo `groups` (o antigo, baseado em arquivo) está ativado, mas sem `groups_file`, então na prática não faz nada.
- Os módulos próprios `mod_roster_hostess` e `mod_isamod_default_contact` usam a mesma técnica de inscrição forçada pelo `rostermanager` que o `groups_internal` usa.

## Proposta: `mod_isacloud_circles` por cima do `groups_internal`

O `groups_internal` resolve o principal, que é pôr os membros no roster uns dos outros, mas não basta sozinho para as decisões acima. Ele não tem papéis nem limites, não guarda de onde veio cada contato e só trata contas que ainda vão se registrar. O módulo próprio usa a API dele para a parte de roster e sala, e cuida do resto.

### Papéis

| Papel | Pode |
|---|---|
| Dono | Tudo, inclusive promover/rebaixar admins, transferir a posse e apagar o círculo. |
| Admin | Renomear, remover membros, cancelar convites pendentes de qualquer pessoa, configurar a sala. |
| Membro | Convidar (pessoa nova ou conta existente), cancelar os próprios convites, sair. |

- Os papéis espelham as afiliações da sala do círculo: dono → `owner`, admin → `admin`, membro → `member`. Mudou o papel no círculo, muda a afiliação na sala (o `groups_internal` hoje só põe todo mundo como `member`).
- Se o dono sair, a posse passa para um admin (o mais antigo). Sem admin, o círculo pede que o dono escolha alguém antes de sair, ou apaga.

### Convite de pessoa nova

- Chama `invites.create_group({id}, {circle=..., inviter=...})`, sempre no host do círculo, e devolve `uri`, `landing-url` e `expire` **no mesmo formato** do `urn:xmpp:invite#invite`, para os dois apps reaproveitarem o parser.
- Um convite por pessoa (não reutilizável), com validade de uns 7 dias.
- No registro, o `invites_groups` (ou o próprio módulo) põe a conta no círculo, e o `groups_internal` faz as inscrições e a afiliação na sala.

### Convite de conta que já existe (mesmo VirtualHost)

O veículo é o **convite para a sala do círculo** (convite mediado da XEP-0045). Os dois apps já tratam esse convite do jeito certo:

- **iOS:** `MLMucProcessor isaCloudHandleInviteToRoom:` guarda o convite em `isacloud_pending_invites` em vez de entrar na sala; aceitar entra na sala; recusar (`isaCloudDeclineInviteToRoom:`) manda o `<decline>` para a sala quando o convite é mediado.
- **Android:** `PendingInviteManager` faz o mesmo, e o `decline()` também manda o `<decline>`.
- Isso vale **mesmo para quem já é contato**, e é aí que esse caminho ganha do pedido de contato: um `subscribe` entre contatos mútuos seria aceito sozinho pelo servidor (RFC 6121), e a pessoa entraria no círculo sem consentir. O convite de sala não tem esse problema.

O fluxo:

1. Um membro convida a pessoa **para a sala do círculo**, de dois jeitos:
   - pelo convite de sala que os apps já têm (fase 1, sem tela nova);
   - ou pela tela do círculo, "Adicionar contato existente" (fase 2), que chama o comando `invite-existing` e o servidor manda o convite em nome do membro.
2. O módulo intercepta o convite (`muc-pre-invite` na sala do círculo) e confere: mesmo VirtualHost, conta existe, ainda não está no círculo, limites. Se passar, grava o convite pendente (círculo, quem convidou, validade) e acrescenta ao convite:
   - um `<reason>` legível: "Convite para o círculo Família. Ao aceitar, vocês vão se ver nos contatos.";
   - a marca `<circle-invite xmlns="urn:isacloud:circles:0" circle="…" name="Família"/>`.
3. A pessoa vê o convite nas **solicitações pendentes**, como qualquer convite de grupo. Com a marca, o app troca o texto para "Isadora te chamou para o círculo Família".
4. **Aceitar** = o app entra na sala, como já faz. O módulo vê a entrada (antes da checagem de sala fechada) de alguém com convite pendente e põe a pessoa no círculo; o `groups_internal` faz o resto (contatos com todos os membros e afiliação na sala).
5. **Recusar** = o `<decline>` que os apps já mandam. O módulo descarta o pendente.
6. Convite que expira é descartado do lado do servidor; se a pessoa aceitar depois, a sala recusa a entrada (sala fechada) e o app mostra o erro.

Cuidados nesse caminho:

- **O Prosody dá afiliação de membro já no convite** em sala fechada (`members_only.lib.lua`, hook `muc-invite`). Na sala do círculo isso precisa ser trocado pelo convite pendente: a afiliação só vem quando a pessoa aceita (entra). Senão, quem recusa fica com afiliação na sala sem estar no círculo.
- **Filtro de desconhecidos:** os apps descartam convite de quem não é contato quando "Mostrar convites de desconhecidos" está desligado (desde o build 140 vem ligado). Num círculo, quem convida pode não ser contato da pessoa (o primo chamando a tia). Sugestão: convite com a marca `circle-invite` **vindo da sala do círculo no host da própria conta** passa pelo filtro. A marca só vale quando vem desse host, para ninguém de fora usar a marca para furar o filtro.
- **Versões antigas dos apps** mostram como convite de grupo comum. O `<reason>` explica que é um círculo e o que muda, então o consentimento continua informado.
- O consentimento é o aceite: entrar no círculo expõe a presença da pessoa a todos, então nada de entrada automática.

### Remoção (escolha de quem remove)

Ao remover um membro, ou ao sair por conta própria, o app pergunta:

- **Só do círculo:** a pessoa deixa o círculo e a sala, mas continua nos contatos de quem já estava (vira contato comum, sem etiqueta).
- **Também dos contatos de todos os integrantes:** além disso, desfaz as inscrições entre a pessoa e cada membro do círculo, nos dois sentidos.

Para a segunda opção funcionar sem estrago, o módulo **guarda a origem de cada par de contatos** (decidido em 30/11/2026):

- Store novo, por par de contas: quais círculos criaram aquele contato, e se o contato **já existia antes** do círculo.
- Ao entrar no círculo, o módulo anota "já existia" para cada par que já tinha inscrição antes, e o círculo para os pares novos.
- Ao remover com "também dos contatos de todos", só desfaz o par quando: ele **não** existia antes **e** nenhum **outro círculo** em comum ainda o sustenta. A mãe que já estava nos contatos não some; quem continua com você em "Vôlei de quinta" também não.
- Se a pessoa apagar um contato de círculo na mão, o par é marcado como "removido pelo usuário" e o `resource-bind` não o recria (resolve a armadilha do `groups_internal` descrita abaixo).

Quando é o admin que remove alguém, a escolha vale para a pessoa removida. Quando é a própria pessoa que sai, a escolha é dela.

### Limites e abuso

Como qualquer membro convida e convite de pessoa nova cria conta:

- Contar convites pendentes no limite de membros (20 = membros + pendentes).
- Limite de 30 convites pendentes por conta convidante, somando os círculos; a vaga volta ao aceitar, cancelar ou vencer.
- Os convites de círculo **não** furam o `registration_guard` (hoje `registration_guard_web_exempt_invites = false`; manter). Conferir também o `registration_breaker_exempt_invites = true`.
- Admin pode ver e cancelar qualquer convite pendente.

### Sala do círculo

- Em um componente MUC **separado** do `conference.isacloud.cc` (o `groups.isacloud.cc` já existe). Ajustar `groups_muc_host`. Motivos:
  - **Segurança da marca de convite:** o app confia no `<circle-invite>` pelo domínio da sala. No `conference` qualquer conta cria sala (`restrict_room_creation = false`), então qualquer um poderia forjar um convite de círculo. No componente dos círculos, só o módulo cria salas (`restrict_room_creation = true`).
  - **Regras próprias:** o módulo muda o comportamento do convite e da afiliação, e isso vale para o componente inteiro. Separado, não afeta os canais.
  - Os módulos dos canais públicos (hats, `muc_members_json`, `muc_auto_role_simple`) não fazem sentido em sala de família.
- **O `groups.isacloud.cc` de hoje não serve como está:** está sem histórico (`max_history_messages = 0`, `muc_room_default_history_length = 0`), com MAM apagando em 1 minuto e consulta ao arquivo desligada (`max_archive_query_results = 0`). Para sala de família precisa de histórico e MAM como nas salas de grupo de hoje, push para quem está offline, e só contas locais (sem federação). **Decidido em 30/11/2026: usar o `groups.isacloud.cc`**, que não tem salas em uso, ajustando a configuração dele para isso.
- Um componente só atende todos os VirtualHosts (o círculo de `xmpp.social.br` também fica nele); o domínio da sala é só cosmético.
- **Existe sempre** (decidido em 30/11/2026): é criada junto com o círculo e apagada junto com ele. Sem sala, não há por onde convidar quem já tem conta. Quem não quiser a conversa em grupo sai da sala ou a silencia.
- Sair da sala **não** tira a pessoa do círculo (continua nos contatos de todos). Para sair do círculo, a ação é "Sair do círculo". O módulo precisa diferenciar as duas coisas: só a afiliação é mantida enquanto a pessoa for do círculo, a presença na sala é livre.
- Sala fechada (só membros), oculta, com o nome do círculo, e favorito colocado automaticamente para cada membro (`groups_muc_bookmarks` ou equivalente).
- Entrar no círculo dá afiliação na sala; sair tira.

## Armadilhas do `groups_internal`

- **Funciona só dentro de um VirtualHost.** Os membros são guardados só pelo usuário (`jid_join(username, host)`). Com a decisão de prender o círculo ao host de quem criou, isso deixa de ser problema: contas de outro domínio (mesmo do nosso Prosody) recebem erro claro ("só contas de isacloud.im podem entrar neste círculo"). Contas de outros servidores nunca entram.
- **Ele refaz as inscrições a cada `resource-bind`.** Se alguém apagar um parente do roster na mão, ele volta no próximo login. O módulo próprio precisa respeitar essa remoção (marcar o par como "removido pelo usuário" e não refazer), ou o app avisa que o certo é sair do círculo.
- **`remove_member` não desfaz as inscrições.** Por isso a remoção com escolha fica no módulo próprio (seção acima).
- **Afiliação na sala é sempre `member`.** Para dono/admin, o módulo ajusta a afiliação depois.
- **Custo:** com o `ios_hibernation`, os `resource-bind` são frequentes, e cada um percorre círculos × membros. Com limites pequenos o custo é desprezível.

## Contrato comum (servidor ↔ iOS ↔ Android)

Como os dois apps vão implementar a mesma coisa, o contrato precisa ser fechado **antes** do código, num documento só, e os dois apps seguem esse texto. O mínimo:

- **Descoberta:** o app sabe que o servidor tem círculos pelos comandos anunciados (`disco#items` em `http://jabber.org/protocol/commands`), igual ao `urn:xmpp:invite#invite` hoje. Sugestão de nós:
  - `urn:isacloud:circles:list` — meus círculos (id, nome, ícone, meu papel, número de membros, JID da sala).
  - `urn:isacloud:circles:create` — campos `name` e `icon`; cria também a sala; devolve o `id`.
  - `urn:isacloud:circles:members` — campo `circle`; devolve membros (JID, nome, papel) e convites pendentes (quem convidou, validade).
  - `urn:isacloud:circles:invite` — campo `circle`; devolve `uri`, `landing-url` e `expire` no formato do `urn:xmpp:invite#invite`.
  - `urn:isacloud:circles:invite-existing` — campos `circle` e `jid`.
  - `urn:isacloud:circles:cancel-invite` — campo do convite.
  - `urn:isacloud:circles:set-role` — campos `circle`, `jid`, `role` (`admin`/`member`; só o dono).
  - `urn:isacloud:circles:remove` / `leave` — campos `circle`, `jid` (no `remove`) e `scope` (`circle-only` ou `all-contacts`).
  - `urn:isacloud:circles:rename`, `delete`.
- **Formulários XEP-0004 com `var` estáveis** e rótulos traduzidos pelo servidor só como fallback. Os apps montam a tela nativa a partir dos `var`, não do formulário genérico.
- **Erros com condição definida** (`forbidden` para papel insuficiente, `resource-constraint` para limite atingido, `item-not-found` para círculo apagado, `not-acceptable` para conta de outro domínio), para os apps mostrarem textos próprios.
- **Convite para conta existente:** convite mediado da sala do círculo, com `<reason>` legível e `<circle-invite xmlns="urn:isacloud:circles:0" circle="…" name="…"/>` (seção acima). Aceitar = entrar na sala; recusar = `<decline>`.
- **Etiqueta:** nome do círculo = grupo do roster (o `groups_internal` já faz isso). Para saber **quais** grupos são círculos, o app usa o `list` (guardado em cache e atualizado no login e quando muda). Assim a etiqueta de círculo aparece sempre e os outros grupos seguem a regra atual.
- **Mudanças de círculo** (entrou alguém, mudou nome, mudou papel): uma notificação leve do servidor (`<message>` headline com `urn:isacloud:circles:0`) para o app atualizar o cache sem ficar consultando.

## No app iOS

- **Fase 1 (só servidor):** nada muda no app. Quem se registra pelo link de convite já aparece com os parentes no roster, e o Monal já trata o `preauth`. Convite para conta existente cai nas solicitações pendentes como convite de grupo, e aceitar já entra no círculo.
- **Fase 2:** tela "Círculos" no menu "+", no mesmo molde do `InvitationMenu`: criar, convidar, ver membros, papéis, sair/remover com a escolha de escopo.
- O `MLContact` já guarda `rosterGroups` (preenchido no `DataLayer`), então dá para mostrar a etiqueta do círculo no contato e filtrar a lista sem mudar o banco.
- Em `isaCloudHandleInviteToRoom:`: ler a marca `circle-invite`, guardar com o pendente, mostrar "te chamou para o círculo X" e deixar passar pelo filtro de desconhecidos quando a sala é do host da própria conta.
- Textos novos com tradução pt-BR no override do isaCloud.

## No app Android (isaCloudMessenger, fork do Conversations)

- **Convite:** o Conversations já tem `EasyOnboardingManager` + `EasyOnboardingInviteActivity` (QR, link e compartilhar) para o `urn:xmpp:invite#invite`. O convite de círculo reaproveita a mesma activity, trocando o comando e o título ("Convidar para Família").
- **Etiquetas:** o Conversations já mostra os grupos do roster como etiquetas coloridas na lista de contatos (`ListItemAdapter`, `getTags()`), e tocar numa etiqueta filtra a lista. Hoje isso depende de `SHOW_DYNAMIC_TAGS`, que vem desligada. Decisão: as **etiquetas de círculo aparecem sempre**; os demais grupos continuam dependendo da opção.
- **Tela de círculos:** activity nova (lista → detalhe com membros e papéis → convidar/sair), acessada pelo menu ⋮ da tela de contatos (`StartConversationActivity`).
- **Convite pendente:** no `PendingInviteManager`, a mesma regra do iOS: ler a marca `circle-invite`, mostrar "te chamou para o círculo X" e deixar passar pelo filtro de desconhecidos quando a sala é do host da própria conta.
- Textos novos com tradução pt-BR.

## Telas (rascunho, iguais nos dois apps)

1. **Contatos:** o menu (no iOS o "+", no Android o ⋮) ganha "Círculos". O contato mostra a etiqueta do círculo, e tocar na etiqueta filtra a lista.
2. **Círculos:** lista com papel (dono/admin/membro) e número de pessoas. Botão para criar círculo. (Convites recebidos **não** ficam aqui: aparecem nas solicitações pendentes, como convite de grupo.)
3. **Novo círculo:** nome, ícone e aviso de privacidade (todos veem o status de todos) com os limites. Sem interruptor de sala: ela é criada sempre.
4. **Detalhe do círculo:** Convidar pessoa, Adicionar contato existente, membros com papel (dono/admin podem promover e remover), convites pendentes com validade e opção de cancelar, abrir a sala, sair ou apagar.
5. **Remover / sair:** pergunta "Remover só do círculo" ou "Remover também dos contatos de todos do círculo".
6. **Convite:** QR, validade ("vale para uma pessoa · expira em 7 dias"), Compartilhar e Copiar link. Mesmo formato do convite atual (no Android, a tela do `EasyOnboardingInviteActivity`).
7. **Página do convite (servidor):** "Fulana te chamou para o círculo Família", com quem já está no círculo e o aviso de que vão se ver nos contatos.

## Métricas e visão de operação (`mod_isacloud_measure_circle`)

Pedido em 30/11/2026: saber, **de forma anônima**, quantos círculos existem, quantos membros, quais foram os últimos criados, e ver logo quando algo no uso de círculos merece atenção.

### Duas saídas, cada uma para o que serve

| Saída | Para quê | Onde |
|---|---|---|
| **Métricas** (números) | Gráficos ao longo do tempo e alertas | `http_openmetrics`, que já está ativo e já é coletado (mesmo caminho do `measure_muc2`, `measure_storage` etc.) |
| **Comando de shell** `isacloud:circles()` | Retrato do momento: totais, últimos criados, lista de pontos de atenção | `prosodyctl shell`, como o `isacloud:muc_info` e o `watch_invites_shell` |

"Últimos criados" é uma lista, não um número, então não cabe em métrica: fica no shell.

### Regras de anonimato

- **Nunca** aparece JID, nome de usuário, nome do círculo nem JID da sala, nem nas métricas, nem nos rótulos, nem no shell.
- Rótulos de métrica só com valores de uma lista fechada: o VirtualHost (`isacloud.im`, `xmpp.social.br`…) e categorias (`kind`, `reason`, `scope`, `size`).
- No shell, cada círculo aparece com um **rótulo de hash**: `c-` + os 6 primeiros caracteres de um HMAC do `id` com um segredo da config (`circle_measure_salt`). Dá para acompanhar o mesmo círculo entre duas consultas sem saber qual é. Trocar o segredo embaralha todos os rótulos.
- Datas no shell arredondadas para a hora.
- **Identificar um círculo** (abuso, pedido de suporte) só por um comando separado e explícito, `isacloud:circle_reveal("c-7f3a9b")`, que grava no log quem rodou e quando. Fora disso, ninguém precisa ver nomes.
- Cuidado conhecido: em host com pouquíssimos círculos (`camporedondo.social.br`, por exemplo), números baixos podem ser reconhecíveis por quem conhece as pessoas. Aceitável para uso interno; não publicar esses números por host.

### Métricas propostas

Os nomes saem com o prefixo do Prosody (`prosody_mod_isacloud_measure_circle__…`). Usar `module:metric(tipo, nome, unidade, descrição, rótulos)` (API com rótulos do Prosody 13), não o `module:measure` antigo.

**Estoque** (gauge, rótulo `host`; recontado a cada 10 minutos varrendo os stores dos círculos, que são pequenos):

| Métrica | O que é |
|---|---|
| `circles` | Círculos existentes |
| `circle_members` | Soma dos membros de todos os círculos |
| `circle_accounts` | Contas distintas em pelo menos um círculo |
| `circles_by_size{size}` | Círculos por tamanho: `1` (só o dono), `2-5`, `6-10`, `11-19`, `full` (no limite) |
| `accounts_by_circles{count}` | Contas por quantidade de círculos: `1`, `2-3`, `4+` |
| `circles_alone_7d` | Círculos com só o dono há mais de 7 dias (sinal de convite que não pegou) |
| `owners_at_limit` | Contas que já criaram o máximo de círculos |
| `pending_invites{kind}` | Convites pendentes, `new` (link) ou `existing` (conta) |
| `inconsistencies{kind}` | Achados da auditoria (seção abaixo); o normal é 0 |

**Fluxo** (counter, rótulo `host`; somados na hora em que o evento acontece):

| Métrica | O que é |
|---|---|
| `circles_created`, `circles_deleted` | Criações e exclusões |
| `invites_created{kind}` | Convites criados |
| `invites_accepted{kind}` | Aceitos (`new` = registro concluído; `existing` = entrou na sala) |
| `invites_declined`, `invites_expired`, `invites_cancelled` | Os outros destinos do convite |
| `invite_rejected{reason}` | Convites barrados, com o motivo do contrato: `members-limit`, `invites-limit`, `owned-limit`, `other-host`, `already-member`, `already-invited`, `unknown-account`, `forbidden` |
| `invite_accept_seconds` | Histograma do tempo entre convite e aceite (faixas: 1 h, 1 dia, 3 dias, 7 dias) |
| `registrations_via_circle` | Contas novas criadas por convite de círculo (comparar com `measure_registration` para saber a fatia) |
| `members_removed{scope}`, `members_left{scope}` | Remoções e saídas, por `circle-only` / `all-contacts` |
| `ownership_transfers{reason}` | `manual` ou `auto` (dono saiu e um admin herdou) |
| `roster_pairs_created`, `roster_pairs_removed` | Pares de contatos criados e desfeitos pelos círculos |
| `roster_pairs_user_removed` | Pares que a pessoa apagou na mão (e o servidor parou de recriar) |
| `errors{op}` | Falhas internas por operação (gravar no store, afiliação na sala, roster) |

**Custo** (rótulo `host`):

| Métrica | O que é |
|---|---|
| `bind_sync_seconds` | Histograma do tempo gasto refazendo as inscrições de círculo a cada `resource-bind`. Importante por causa do `ios_hibernation`, que faz muitos binds. |
| `bind_sync_pairs` | Pares conferidos por bind |

### Auditoria (o que gera `inconsistencies`)

Junto com a recontagem, o módulo confere a coerência entre círculo, sala e roster, sem corrigir nada sozinho (só conta e loga sem dados pessoais):

| `kind` | Situação |
|---|---|
| `missing-room` | Círculo sem sala |
| `orphan-room` | Sala em `groups.isacloud.cc` sem círculo |
| `affiliation-mismatch` | Membro sem afiliação na sala, ou afiliação sem ser membro, ou papel diferente da afiliação |
| `no-owner` | Círculo sem dono válido (por exemplo, conta apagada sem herdeiro) |
| `dangling-pending` | Convite pendente de círculo que não existe mais |
| `missing-origin` | Par de contatos de círculo sem registro de origem |

A correção fica para um comando de shell separado (`isacloud:circles_repair()`), rodado à mão depois de olhar.

### O que merece atenção (alertas)

Os limiares são sugestões iniciais, para ajustar depois de algumas semanas de uso real.

| Sinal | Como medir | Por quê |
|---|---|---|
| Inconsistência | `inconsistencies` > 0 | Bug no módulo ou estado quebrado |
| Erros internos | `errors` subindo | Falha de store, sala ou roster |
| Custo no login | p95 de `bind_sync_seconds` > 50 ms | Os círculos pesando no servidor |
| Muitos convites que não viram conta | `invites_created{kind=new}` alto e `invites_accepted{kind=new}` baixo | Convite sendo espalhado onde não devia |
| Explosão de contas por círculo | `registrations_via_circle` muito acima da média | Possível fábrica de contas usando convite de círculo |
| Convites recusados em excesso | taxa de `invites_declined` / `invites_created{kind=existing}` alta | Convite indesejado (incômodo ou assédio) |
| Bater no limite de convites pendentes | `invite_rejected{reason=invites-limit}` frequente | Abuso ou limite baixo demais |
| Círculos cheios | `circles_by_size{size=full}` crescendo | Sinal de produto: talvez 20 seja pouco |
| Círculos sozinhos | `circles_alone_7d` alto | Sinal de produto: o convite não está funcionando |
| Criar e apagar rápido | `circles_deleted` acompanhando `circles_created` | Uso estranho ou dificuldade de entender o recurso |

Onde o sinal aparece:

- **Painel e alertas** no mesmo lugar onde as outras métricas do Prosody já são vistas.
- **No shell**, a seção "Atenção" do `isacloud:circles()` lista os mesmos sinais com números do momento.
- **Aviso por XMPP** (opcional): para os casos graves (inconsistência, erro interno), mandar mensagem aos admins como o `watchregistrations` já faz, sem dados pessoais.

Para os sinais "por pessoa" (quem bateu no limite de convites pendentes, quem teve muitas recusas), o módulo guarda só contagens por hash da conta, por 7 dias, e o shell mostra "2 contas bateram no limite de convites pendentes em 3 dos últimos 7 dias", sem dizer quais. Se for preciso agir, o `circle_reveal` do círculo envolvido é o caminho, com registro no log.

### Exemplo do shell

```
> isacloud:circles()
isacloud.im         círculos 42   membros 187 (contas 160)   pendentes 9 (link 6, conta 3)
xmpp.social.br      círculos  7   membros  24 (contas  22)   pendentes 1 (link 1, conta 0)

Tamanhos: só o dono 6 · 2-5: 31 · 6-10: 9 · 11-19: 2 · cheio 1

Últimos criados (10):
  c-7f3a9b  isacloud.im     30/11 14h   3 membros   2 pendentes
  c-1d0e44  xmpp.social.br  30/11 09h   1 membro    1 pendente
  …

Atenção:
  - nenhuma inconsistência
  - 2 contas bateram no limite de convites pendentes em 3 dos últimos 7 dias
  - 6 círculos só com o dono há mais de 7 dias
```

### Como o módulo se liga ao `mod_isacloud_circles`

- **Separado** do módulo dos círculos, para poder desligar sem afetar o recurso.
- O `mod_isacloud_circles` **dispara eventos** sem dados pessoais (`isacloud-circle-created`, `-invite-created`, `-invite-accepted`, `-invite-rejected`, `-member-removed` etc., com `host`, `kind`, `reason`, `scope`) e o de métricas só escuta. A lista de eventos entra no código dos dois módulos ao mesmo tempo.
- A recontagem e a auditoria leem os stores pela API do `mod_isacloud_circles` (`module:depends`), nunca direto.
- Os counters zeram quando o Prosody reinicia; o painel usa taxa (`rate`), então isso não atrapalha.
- Não é parte do contrato com os apps: só servidor.

## App Link / Universal Link (opcional, depois)

Hoje, quem toca no link `https://isacloud.im/invites_page?…` no celular cai no navegador, na página do convite, e precisa tocar em "Abrir no app" (que chama o `xmpp:`). Com **App Link** (Android) e **Universal Link** (iOS), o sistema abre o app direto quando ele está instalado, sem passar pelo navegador. Para isso:

- o site publica um arquivo provando que o domínio pertence ao app (`/.well-known/assetlinks.json` para o Android e `/.well-known/apple-app-site-association` para o iOS);
- o app declara os domínios e caminhos que quer abrir.

É um passo a menos, não muda o funcionamento. O Universal Link já está pendente para a conferência Galene, então dá para fazer os dois de uma vez.

## Coordenação

- O servidor vem primeiro e precisa funcionar sozinho (fase 1, sem app novo), para que as versões antigas dos apps não quebrem.
- Depois iOS e Android no mesmo dia, como foi com os arquivados, porque o texto do convite com `circle-invite`, a exceção no filtro de desconhecidos, as etiquetas e as telas precisam bater.
- O isaCloud Web: os contatos e as solicitações aparecem lá também (é roster normal). A tela de círculos na Web fica para depois.
- Linha no `CHANGELOG-USERS` de cada app.

## Ordem sugerida

1. Ativar `groups_internal` + `invites_groups` com `groups_muc_host = "groups.isacloud.cc"`.
2. Testar com um círculo criado pelo shell (como admin, igual ao Snikket): convite → registro → roster → sala.
3. ~~Fechar o contrato~~ — feito: `docs/contrato-circulos.md`, aprovado em 30/11/2026.
4. Fazer o `mod_isacloud_circles`: papéis, limites, convite de pessoa nova preso ao host, convite de conta existente pela sala (pendente no servidor, afiliação só no aceite, `decline` descarta), origem dos pares, remoção com escopo e os eventos para as métricas.
4.1. Fazer o `mod_isacloud_measure_circle` junto (métricas, auditoria, `isacloud:circles()`), para o recurso já nascer observável.
5. Testar no iOS e no Android só com o que eles já têm (fase 1).
6. Fazer as telas no iOS e no Android, a partir dos mesmos mockups.
7. (Opcional) App Link / Universal Link.

## Referências

- Snikket server: `~/projects/lua/snikket-server` (`ansible/files/prosody.cfg.lua`, `snikket-modules/mod_invites_default_group`).
- Módulos da comunidade: `~/projects/lua/prosody-modules/mod_groups_internal`, `mod_invites_groups`.
- Prosody 13: `plugins/mod_invites.lua` (`create_group`) e `plugins/mod_invites_register.lua` (inscrição mútua com quem convidou).
- Snikket iOS: `~/projects/swift/snikket-ios` (só `preauth`, sem tela de círculos).
- isaCloud Android: `~/projects/isaCloud/isaCloudMessenger` (`EasyOnboardingInviteActivity`, `ListItemAdapter`, `AppSettings.SHOW_DYNAMIC_TAGS`).
