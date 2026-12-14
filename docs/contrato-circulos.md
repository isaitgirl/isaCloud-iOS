# Contrato: círculos (`urn:xmpp:isacloud:circle:0`)

Escrito e **aprovado em 30/11/2026.** É a regra que o servidor (`mod_isacloud_circles`), o isaCloud iOS e o isaCloud Android seguem no fio. Cada um implementa do seu jeito, mas o que vai e vem nos stanzas é igual. Se algo aqui mudar, muda nos três.

Base: `docs/analise-circulos.md` (decisões de 30/11/2026).

## 1. Namespace e versão

- Namespace: **`urn:xmpp:isacloud:circle:0`**. O `:0` é a versão do contrato: mudança que quebra compatibilidade vira `:1`, e o servidor anuncia as duas enquanto houver app antigo.
- Segue o padrão do `urn:xmpp:isacloud:muc-light:0`, que já está em uso.
- Os comandos ad-hoc usam o namespace como prefixo: `urn:xmpp:isacloud:circle:0#create`, `#invite` etc. (como o `urn:xmpp:invite#invite`).
- Observação: o prefixo `urn:xmpp:` é, pela regra da XSF, reservado a namespaces registrados por ela. Na prática não quebra nada, e já temos precedente. Se um dia virar XEP, troca de nome junto com a versão.

## 2. Descoberta

O app pergunta ao **domínio da própria conta** (`disco#info` para `isacloud.im`, por exemplo). Com círculos ativos, a resposta tem:

```xml
<iq type='result' from='isacloud.im' to='isadora@isacloud.im/iPhone' id='d1'>
  <query xmlns='http://jabber.org/protocol/disco#info'>
    …
    <feature var='urn:xmpp:isacloud:circle:0'/>
    <x xmlns='jabber:x:data' type='result'>
      <field var='FORM_TYPE' type='hidden'><value>urn:xmpp:isacloud:circle:0</value></field>
      <field var='rooms-host'><value>groups.isacloud.cc</value></field>
      <field var='max-owned'><value>5</value></field>
      <field var='max-members'><value>20</value></field>
      <field var='max-pending-invites'><value>30</value></field>
    </x>
  </query>
</iq>
```

- **Sem a `feature`, o app esconde tudo de círculos** (menu, etiquetas, textos).
- **`rooms-host`** é o domínio onde ficam as salas dos círculos: `groups.isacloud.cc` para todos os VirtualHosts. Só o módulo cria salas nele (`restrict_room_creation = true`), e é isso que torna a regra de confiança da seção 7.2 segura. O app usa esse valor para confiar na marca de convite (seção 7) e para reconhecer uma sala de círculo.
- Os limites vêm do servidor; os apps **não** fixam números no código, só mostram o que vier aqui.

## 3. Conceitos

| Item | Regra |
|---|---|
| `id` do círculo | Gerado pelo servidor, opaco, `[A-Za-z0-9_-]{1,32}`. Nunca mostrado. |
| `name` | 1 a 40 caracteres depois de tirar espaços das pontas, sem quebra de linha. Nomes repetidos são permitidos (duas "Família" acontecem: lado da mãe e lado do pai). |
| `icon` | Uma chave da lista fixa: `home`, `heart`, `users`, `star`, `briefcase`, `school`, `ball`, `paw`, `plane`, `music`. Cada app mapeia para o ícone nativo (SF Symbols / Material). Chave desconhecida = `users`. |
| `role` | `owner` (um só), `admin` (vários), `member`. |
| `room` | JID da sala do círculo, em `rooms-host`. Existe sempre, criada e apagada junto com o círculo. |
| Host | O círculo pertence ao VirtualHost de quem o criou. Só contas desse host entram. |
| Vagas | `max-members` conta **membros + convites pendentes**. |

Permissões:

| Ação | owner | admin | member |
|---|---|---|---|
| Ver o círculo, membros e pendentes | sim | sim | sim |
| Convidar (pessoa nova ou conta existente) | sim | sim | sim |
| Cancelar convite | qualquer um | qualquer um | só os próprios |
| Renomear / trocar ícone | sim | sim | não |
| Remover membro | qualquer um | só `member` | não |
| Promover / rebaixar admin | sim | não | não |
| Transferir posse | sim | não | não |
| Apagar o círculo | sim | não | não |
| Sair | sim (seção 6.9) | sim | sim |

## 4. Leitura: os meus círculos

Um `iq get` para a própria conta (sem `to`) devolve tudo de uma vez. É a **fonte das etiquetas** nos apps: o app **não** deduz círculo pelo grupo do roster, porque nomes podem se repetir.

```xml
<iq type='get' id='c1'>
  <circles xmlns='urn:xmpp:isacloud:circle:0'/>
</iq>

<iq type='result' id='c1' to='isadora@isacloud.im/iPhone'>
  <circles xmlns='urn:xmpp:isacloud:circle:0' invites-left='22'>
    <circle id='f3k9x2' name='Família' icon='home' role='owner'
            room='f3k9x2@groups.isacloud.cc'>
      <member jid='isadora@isacloud.im' role='owner'/>
      <member jid='mae@isacloud.im' role='admin'/>
      <member jid='pai@isacloud.im' role='member'/>
      <pending id='inv-7Qa' kind='existing' jid='vo.lurdes@isacloud.im'
               invited-by='isadora@isacloud.im' created='2026-11-30T14:00:00Z' expires='2026-12-07T14:00:00Z'/>
      <pending id='inv-2Zk' kind='new' label='Vó Lurdes' supervised='true'
               invited-by='mae@isacloud.im' created='2026-11-29T09:30:00Z' expires='2026-12-06T09:30:00Z'/>
    </circle>
    <circle id='q81mzt' name='Vôlei de quinta' icon='ball' role='member'
            room='q81mzt@groups.isacloud.cc'>
      …
    </circle>
  </circles>
</iq>
```

- `role` no `<circle>` é o **meu** papel naquele círculo.
- `<pending kind='new'>` é convite de pessoa nova (link): não tem `jid`. `kind='existing'` tem o `jid` convidado.
- `created`: a hora em que o convite foi criado, em UTC e no mesmo formato de `expires`. Convite criado antes dessa mudança não traz o atributo.
- `supervised='true'`: só em `kind='new'`, e só quando o convite é de conta supervisionada (seção 13). Quando não é, o atributo não vem.
- `label`: a descrição livre que a pessoa que convidou escreveu (seção 6.3, por exemplo "Vó Lurdes"). Só em `kind='new'`, e **visível a todos os membros do círculo**. Tem no máximo 60 caracteres. Sem descrição, o atributo não vem.
- Sem círculos: `<circles/>` vazio. Sem suporte: erro `service-unavailable`.
- **Quando buscar:** depois do login (com o roster já carregado) e sempre que chegar o aviso da seção 5. O app guarda em cache e mostra o cache enquanto não chega a resposta.

## 5. Aviso de mudança

Quando algo muda num círculo (entrou ou saiu alguém, papel, nome, ícone, convite criado, cancelado ou expirado, círculo apagado), o servidor manda para **todas as sessões online de todos os membros**:

```xml
<message type='headline' from='isacloud.im' to='pai@isacloud.im'>
  <circles-changed xmlns='urn:xmpp:isacloud:circle:0' circle='f3k9x2'/>
</message>
```

- O app só aceita esse aviso com `from` igual ao **domínio da própria conta**.
- Ao receber, refaz a leitura da seção 4. Não mostra notificação, não cria conversa.
- Sem `<body>` e `type='headline'`: não entra no MAM nem gera push. Quem estava offline se atualiza pela leitura no login.
- Quem sai ou é removido também recebe o aviso (e, na leitura, o círculo some).

## 6. Ações (comandos ad-hoc, XEP-0050)

Regras comuns:

- Os comandos aparecem em `disco#items` do domínio da conta, nó `http://jabber.org/protocol/commands`.
- **Uma ida e volta:** o app manda o `execute` **já com o formulário preenchido** (`<x type='submit'>`) e recebe `status='completed'`. O servidor também aceita o fluxo padrão em dois passos (execute → formulário → submit), para clientes genéricos (Gajim, Converse) usarem pelo menu de comandos.
- Toda resposta de sucesso traz um `<note type='info'>` em pt-BR (para clientes genéricos) e, quando há algo a devolver, um formulário `type='result'`.
- Erros: seção 9.

Exemplo de ida e volta (os outros comandos seguem o mesmo formato):

```xml
<iq type='set' to='isacloud.im' id='a1'>
  <command xmlns='http://jabber.org/protocol/commands'
           node='urn:xmpp:isacloud:circle:0#create' action='execute'>
    <x xmlns='jabber:x:data' type='submit'>
      <field var='FORM_TYPE' type='hidden'><value>urn:xmpp:isacloud:circle:0</value></field>
      <field var='name'><value>Família</value></field>
      <field var='icon'><value>home</value></field>
    </x>
  </command>
</iq>

<iq type='result' from='isacloud.im' id='a1'>
  <command xmlns='http://jabber.org/protocol/commands'
           node='urn:xmpp:isacloud:circle:0#create' status='completed' sessionid='…'>
    <note type='info'>Círculo "Família" criado.</note>
    <x xmlns='jabber:x:data' type='result'>
      <field var='FORM_TYPE' type='hidden'><value>urn:xmpp:isacloud:circle:0</value></field>
      <field var='circle'><value>f3k9x2</value></field>
      <field var='room'><value>f3k9x2@groups.isacloud.cc</value></field>
    </x>
  </command>
</iq>
```

### 6.1. Tabela dos comandos

Todos os formulários têm `FORM_TYPE` = `urn:xmpp:isacloud:circle:0`.

| Nó (`…#`) | Quem | Campos de entrada | Devolve |
|---|---|---|---|
| `create` | qualquer conta | `name`, `icon` | `circle`, `room` |
| `invite` | membro | `circle`, `label` (opcional, seção 6.3) | `uri`, `landing-url`, `expire`, `invite`, `label` (só se houver) |
| `invite-existing` | membro | `circle`, `jid` | `invite`, `expire` |
| `cancel-invite` | ver seção 3 | `circle`, `invite` | — |
| `invite-link` | a mesma regra do `cancel-invite` (seção 6.5.1) | `circle`, `invite` | `uri`, `landing-url`, `expire`, `invite` |
| `rename` | owner, admin | `circle`, `name` (opcional), `icon` (opcional) | — |
| `set-role` | owner | `circle`, `jid`, `role` (`admin` ou `member`) | — |
| `transfer` | owner | `circle`, `jid` | — |
| `remove` | owner, admin | `circle`, `jid`, `scope` | — |
| `leave` | qualquer membro | `circle`, `scope` | — |
| `delete` | owner | `circle`, `scope` | — |

### 6.2. `create`

- Cria o círculo, a sala (nome = nome do círculo, fechada, oculta, persistente) e põe quem criou como `owner` do círculo e da sala, com favorito.
- Conta contra `max-owned` (círculos em que a conta é `owner`).

### 6.3. `invite` (pessoa nova)

- Cria um convite XEP-0401 de registro, **de uso único**, no host do círculo, com validade de 7 dias.
- Os campos `uri`, `landing-url` e `expire` têm **o mesmo nome e formato** do `urn:xmpp:invite#invite`, para os dois apps reaproveitarem o parser e a tela de QR. `invite` é o id do pendente (o mesmo de `<pending id>`).
- Campo opcional `label` (formulário "Descrição (opcional)", até 60 caracteres): uma descrição livre para o convite, por exemplo "Vó Lurdes". O servidor tira os espaços das pontas, descarta o campo se ficar vazio, corta em 60 caracteres sem partir acento e grava no pendente. Volta na leitura (seção 4) e no resultado deste comando e do `invite-link`, só quando existe. Não muda a página do convite nem o token.
- Descoberta: o servidor anuncia a feature `urn:xmpp:isacloud:circle:0#invite-label` no `disco#info` do domínio. Sem ela, o app não manda `label`.
- Conta contra `max-members` e contra `max-pending-invites` de quem convidou: o convite pendente ocupa uma vaga até ser aceito, cancelado ou vencer.
- A página do convite (`landing-url`) mostra "Fulana te chamou para o círculo Família" e quem já está no círculo.
- Ao registrar pelo convite: a conta entra no círculo, ganha os contatos de todos (roster push) e o favorito da sala. **O app não faz nada além do registro com `preauth` que já faz.**

### 6.4. `invite-existing` (conta que já existe)

- O servidor confere: mesmo host, conta existe, não está no círculo, não tem convite pendente para esse círculo, vagas e limite de convites pendentes.
- Se passar, grava o pendente e manda **o convite da sala** para a pessoa (seção 7).
- Conta contra `max-members` e `max-pending-invites`.
- Se a pessoa bloqueou quem convidou, o servidor responde sucesso e **não entrega** o convite (não revela o bloqueio); o pendente expira sozinho.

### 6.5. `cancel-invite`

- Apaga o pendente. Convite de pessoa nova: o token é invalidado. Convite de conta existente: a entrada na sala passa a ser recusada (a mensagem já entregue fica no app; aceitar dá o erro da seção 7.4).

### 6.5.1. `invite-link` (link de um convite pendente)

- Devolve de novo o link de um convite de pessoa nova (`kind = new`) que ainda vale, para o app copiar o link depois da criação. Os campos `uri`, `landing-url`, `expire` e `invite` são os de `invite` (6.3) e têm o mesmo valor da criação, inclusive o `;isacloud-supervised=1` quando a conta é supervisionada (seção 13.2). Quando o convite tem descrição (6.3), o `label` volta igual.
- Quem pode: a mesma regra do `cancel-invite`. Dono e admin veem o link de qualquer convite; membro só o de convite que mandou (`forbidden`).
- Só convite de pessoa nova tem link. Convite de conta existente dá `bad-request` (`Esse convite não tem link.`).
- Convite que não existe, venceu, foi cancelado ou foi aceito dá `item-not-found`. O comando também roda a expiração do círculo, como os outros comandos de convite.
- Descoberta: o servidor anuncia a feature `urn:xmpp:isacloud:circle:0#invite-link` no `disco#info` do domínio. Sem ela, o app não mostra "copiar link" para convites pendentes.

### 6.6. `rename`

- Muda nome e/ou ícone do círculo e o nome da sala. O grupo do roster de todos os membros muda junto (roster push).

### 6.7. `set-role` e `transfer`

- `set-role`: só entre `admin` e `member`. A afiliação na sala acompanha (`admin` ↔ `member`).
- `transfer`: o destino vira `owner`, e quem era `owner` vira `admin`. Afiliações na sala acompanham.

### 6.8. `remove`

- `scope` = `circle-only`: sai do círculo e perde a afiliação na sala; os contatos ficam como contatos comuns.
- `scope` = `all-contacts`: além disso, desfaz os contatos entre a pessoa e cada membro, **menos** os pares que já existiam antes do círculo ou que outro círculo em comum ainda sustenta (análise, seção "Remoção").
- `admin` não remove `admin` nem `owner`. Ninguém remove o `owner` (precisa de `transfer` antes).

### 6.9. `leave`

- Mesmo `scope` do `remove`, aplicado à própria conta.
- `owner` saindo: a posse passa para o `admin` mais antigo. Sem `admin` e com outros membros: erro `owner-must-transfer`. Sozinho no círculo: o círculo é apagado.

### 6.10. `delete`

- Apaga o círculo, a sala e os pendentes. `scope` como no `remove`, aplicado a todos os pares do círculo. Padrão nos apps: `circle-only`.

## 7. Convite para conta existente (o que chega no app)

### 7.1. O stanza

É um convite mediado de sala (XEP-0045) **com a marca do círculo**:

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
</message>
```

- O `<circle-invite>` fica **fora** do `<x>`, como filho direto da `<message>`.
- **Convite feito pelo menu normal de "convidar para o grupo" dentro da sala** (apps atuais, fase 1): o servidor intercepta, aplica as mesmas checagens do `invite-existing` e entrega o mesmo stanza acima. Se as checagens falharem, quem convidou recebe o erro da seção 9.
- O servidor **não** dá afiliação na sala ao convidar (troca o comportamento padrão do Prosody nas salas de círculo).

### 7.2. Regra de confiança no app

O app só trata como convite de círculo quando **as duas** coisas valem:

1. tem o `<circle-invite>`;
2. o domínio do `from` é igual ao `rooms-host` do servidor da própria conta (seção 2).

Senão, trata como convite de grupo comum (com o filtro de desconhecidos normal).

### 7.3. O que o app faz

| Situação | iOS (`isaCloudHandleInviteToRoom:`) e Android (`PendingInviteManager`) |
|---|---|
| Convite de círculo válido | Guarda nas solicitações pendentes, **mesmo se "Mostrar convites de desconhecidos" estiver desligado**. Guarda junto `circle`, `name`, `icon` e `expires`. |
| Texto da solicitação | "Isadora te chamou para o círculo Família" + o aviso de privacidade do `<reason>`. |
| `expires` já passou | Descarta, como já faz com convite velho. |
| Aceitar | Entra na sala, como hoje. Depois refaz a leitura da seção 4. |
| Recusar | Manda o `<decline>` mediado para a sala, como hoje. |
| Já está no círculo (leitura da seção 4) | Descarta. |

### 7.4. O que o servidor faz na resposta

- **Entrada na sala com pendente válido:** põe a conta no círculo (contatos com todos, afiliação `member`, favorito), apaga o pendente e manda o aviso da seção 5 a todos.
- **Entrada sem pendente válido** (expirou, foi cancelado): a sala recusa com `registration-required`, como qualquer sala fechada. O app mostra: "Esse convite não vale mais. Peça um novo a quem te convidou."
- **`<decline>`:** apaga o pendente, manda o aviso da seção 5 e repassa o `decline` a quem convidou (comportamento padrão da XEP-0045).

## 8. Roster e sala

- **Grupo do roster:** o servidor põe os contatos do círculo no grupo com o nome do círculo. Serve para clientes de fora (Gajim, Dino, Web). **Os apps isaCloud não usam o grupo para decidir etiquetas**; usam a leitura da seção 4.
- **Etiquetas nos apps:** um contato mostra uma etiqueta por círculo em comum (nome + ícone). Aparecem sempre, sem depender de opção. Tocar na etiqueta filtra a lista por aquele círculo (pelo `id`, não pelo nome).
- **Contato de círculo apagado na mão:** o servidor não recria o par nos logins seguintes. Antes de apagar, o app avisa: "Fulana continua no círculo Família. Para sair do círculo, use a tela do círculo."
- **Reconhecer a sala de um círculo:** sala cujo JID está em algum `room` da leitura da seção 4. Na tela da sala, o app mostra "Grupo do círculo Família" com atalho para a tela do círculo.
- **Sair da sala ≠ sair do círculo.** Sair da sala só tira a presença e o favorito; a afiliação e os contatos continuam. Para sair do círculo é o `leave`.

## 9. Erros

Erros padrão do XMPP, com um elemento específico no namespace quando o app precisa de um texto próprio:

| Condição XMPP | Elemento específico | Quando | Texto sugerido nos apps |
|---|---|---|---|
| `forbidden` | — | Papel insuficiente | "Só quem administra o círculo pode fazer isso." |
| `item-not-found` | `<unknown-circle/>` | Círculo não existe ou a conta não é membro | "Esse círculo não existe mais." |
| `item-not-found` | `<unknown-account/>` | `jid` não existe no host | "Não achamos essa conta." |
| `not-acceptable` | `<other-host/>` | `jid` de outro domínio | "Só contas de isacloud.im podem entrar neste círculo." (com o domínio do círculo) |
| `not-acceptable` | `<invalid-name/>` | Nome vazio, longo demais ou com quebra de linha | "Escolha um nome de até 40 letras." |
| `conflict` | `<already-member/>` | A pessoa já está no círculo | "Essa pessoa já está no círculo." |
| `conflict` | `<already-invited/>` | Já há convite pendente para ela | "Já tem um convite esperando resposta dessa pessoa." |
| `conflict` | `<owner-must-transfer/>` | Dono saindo sem admin para herdar | "Antes de sair, passe o círculo para outra pessoa." |
| `resource-constraint` | `<members-limit/>` | Vagas esgotadas (membros + pendentes) | "O círculo já tem 20 pessoas, contando os convites." |
| `resource-constraint` | `<owned-limit/>` | `max-owned` atingido | "Você já criou 5 círculos." |
| `resource-constraint` | `<invites-limit/>` | `max-pending-invites` atingido (convites pendentes da conta, somando os círculos) | "Você já tem 30 convites esperando resposta. Cancele algum ou espere a pessoa aceitar." (o número vem de `max-pending-invites`; sem ele, a frase sem número) |
| `service-unavailable` | — | Servidor sem círculos | (o app nem mostra a opção) |

Exemplo:

```xml
<iq type='error' from='isacloud.im' id='a7'>
  <error type='modify'>
    <not-acceptable xmlns='urn:ietf:params:xml:ns:xmpp-stanzas'/>
    <other-host xmlns='urn:xmpp:isacloud:circle:0'/>
    <text xmlns='urn:ietf:params:xml:ns:xmpp-stanzas' xml:lang='pt-BR'>Só contas de isacloud.im podem entrar neste círculo.</text>
  </error>
</iq>
```

- O servidor **não** repete o `<command>` na resposta de erro (é o comportamento do ad-hoc do Prosody). O app identifica o comando pelo `id` do IQ que mandou. (Ajuste de 30/11/2026, na implementação.)
- Os números nos textos (20, 5) vêm dos limites da seção 2, não fixos.
- O `<text>` do servidor é só fallback; o app usa o texto próprio quando reconhece o elemento específico.

## 10. Casos de teste iguais nos três lados

1. Criar "Família" → a sala aparece nos favoritos, a leitura mostra o círculo com `role='owner'`.
2. Convidar pessoa nova → QR/link → registro pelo link → a conta nova já tem os contatos de todos e a sala; todos recebem o aviso e veem a pessoa nova.
3. Convidar conta existente **que não é contato**, com "Mostrar convites de desconhecidos" **desligado** → a solicitação aparece com o texto de círculo.
4. Convidar conta existente **que já é contato mútuo** → a solicitação aparece e a entrada **não** acontece sozinha.
5. Recusar → o pendente some para todos; quem convidou recebe o `decline`.
6. Aceitar depois de `cancel-invite` → erro "Esse convite não vale mais".
7. Convite falso: `<circle-invite>` vindo de uma sala fora do `rooms-host` → tratado como convite de grupo comum.
8. `remove` com `all-contacts` de alguém que já era contato antes → esse par continua.
9. `remove` com `all-contacts` de alguém que divide outro círculo → esse par continua.
10. Apagar contato de círculo na mão → não volta no próximo login; continua no círculo.
11. Sair da sala → continua no círculo e nos contatos.
12. Dono sai com um admin → o admin vira dono. Dono sai sem admin e com membros → `owner-must-transfer`.
13. Dois círculos chamados "Família" → duas etiquetas distintas, filtro separado por `id`.
14. Estourar `max-members` contando pendentes, `max-owned` e `max-pending-invites` → erros da seção 9.
15. Conta de outro domínio do nosso servidor (`xmpp.social.br` num círculo de `isacloud.im`) → `other-host`.
16. App antigo (sem suporte): convite de conta existente aparece como convite de grupo com o `<reason>`; aceitar funciona.

## 11. Transição (a ordem importa)

1. Servidor com o módulo, **antes** dos apps. Os apps atuais já funcionam: convite de pessoa nova pelo link e convite de conta existente pela sala.
2. iOS e Android no mesmo dia: leitura, aviso, etiquetas, regra de confiança, textos, telas.
3. Web depois.

## 12. Em aberto

- **Valores dos limites:** proposta inicial `max-owned` = 5, `max-members` = 20, `max-pending-invites` = 30 (convites pendentes por conta convidante, somando os círculos; a vaga volta ao aceitar, cancelar ou vencer), validade do convite = 7 dias.
- **Revelar se a conta existe:** o `<unknown-account/>` diz a um membro se um nome de usuário existe no host. O registro já revela isso, então a proposta é manter.
- **Nome do namespace:** ver a observação da seção 1.

## 13. Extensão: conta supervisionada (`#supervision`)

Escrita em 04/12/2026, com o servidor pronto (`mod_isacloud_supervision`, em `isacloud-custom-plugins`, pasta `supervision/`). Decisões em `docs/analise-menores-circulos.md`. É uma extensão do mesmo namespace: app sem suporte continua funcionando, só não mostra nem cria contas supervisionadas.

Uma **conta supervisionada** (pensada para crianças) só conversa com as pessoas e as salas dos seus círculos. A trava é do servidor; o app só mostra o estado e esconde o que não vale.

### 13.1. Descoberta

Com a extensão ativa, o disco#info do domínio da conta tem também:

```xml
<feature var='urn:xmpp:isacloud:circle:0#supervision'/>
```

Sem essa feature, o app não mostra nada de supervisão.

### 13.2. Criação (só no convite de pessoa nova)

O formulário do `#invite` ganha o campo booleano opcional `supervised`. Com `supervised = true`, a conta criada pelo link já nasce supervisionada, com a **dona do círculo** como responsável.

```xml
<x xmlns='jabber:x:data' type='submit'>
  <field var='FORM_TYPE'><value>urn:xmpp:isacloud:circle:0</value></field>
  <field var='circle'><value>f3k9x2</value></field>
  <field var='supervised'><value>true</value></field>
</x>
```

- Só a **dona** (`role='owner'`) pode mandar `supervised = true`; os outros recebem `forbidden` + `<supervised/>`. O app só mostra a opção para a dona.
- Uma conta que já existe **nunca** vira supervisionada.
- O resto do convite (QR, página, registro com `preauth`) é igual ao da seção 6.3, com uma diferença no link: o servidor acrescenta `;isacloud-supervised=1` ao `uri` do convite supervisionado (por exemplo `xmpp:isacloud.im?register;preauth=TOKEN;isacloud-supervised=1`). O mesmo link aparece no campo `uri` do `#invite`, no QR e na página do convite. Desde 07/12/2026; convites mais antigos não têm o parâmetro.
- O parâmetro é **só uma dica de tela** para o app que faz o cadastro: com ele, o app gera a senha sozinho e não a mostra (seção 13.8). Quem decide a supervisão é o servidor, pelo token; um parâmetro forjado não dá nem tira supervisão. Clientes que não o conhecem o ignoram e fazem o cadastro comum.

### 13.3. Leitura

Na leitura da seção 4, o `<member>` de uma conta supervisionada traz `supervised='true'`. **Só no próprio membro** (quando quem lê é a conta supervisionada) vem também `guardian`:

```xml
<!-- lido pela família -->
<member jid='bia@isacloud.im' role='member' supervised='true'/>
<!-- lido pela própria Bia -->
<member jid='bia@isacloud.im' role='member' supervised='true' guardian='isadora@isacloud.im'/>
```

O app sabe que **a própria conta** é supervisionada quando o seu `<member>`, em qualquer círculo, tem `supervised='true'`. A supervisão não tem data para acabar.

### 13.4. Comandos da responsável

| Comando | Quem | Campos | Efeito |
|---|---|---|---|
| `#unsupervise` | a responsável atual | `jid` (a conta supervisionada) | a conta fica livre |
| `#transfer-supervision` | a responsável atual | `jid`, `guardian` (nova responsável) | troca a responsável; a nova tem de estar no círculo de origem, ser deste domínio e não ser supervisionada |
| `#reset-password` | a responsável atual | `jid` | devolve `reset-url` (página web para definir a senha nova, sem saber a atual) e `expire` (ISO 8601; hoje 24 h). Trocar a senha encerra todas as sessões abertas da conta. Precisa do `mod_password_reset` no domínio; sem ele, `service-unavailable` |
| `#delete-supervised` | a responsável atual | `jid` | **exclui a conta supervisionada de vez** (seção 13.9): derruba as sessões, tira a conta dos círculos e apaga a conta e os dados dela no servidor. Não tem volta |

Mesmo formato dos outros comandos (seção 6). A conta supervisionada não roda nenhum deles.

### 13.5. O que o servidor recusa

**À conta supervisionada:** criar círculo, convidar (pessoa nova, conta existente, pelo menu da sala, e os convites do `urn:xmpp:invite`), sair do **círculo de origem**, apagar a própria conta (XEP-0077 `<remove/>`), virar admin ou dona. Ela pode trocar a senha e sair dos outros círculos.

**Aos outros:** convidar a supervisionada para outro círculo (só a responsável pode), removê-la do círculo de origem, e, enquanto houver supervisão com origem num círculo, a responsável sair dele, ser removida dele ou apagá-lo.

**Trava de conversa:** a supervisionada só troca mensagem, presença e iq com a própria conta, o próprio servidor, as pessoas e salas dos seus círculos e uma lista fixa do servidor (hoje `reports@isacloud.im` e o upload de arquivos). Quando ela tenta falar com outra pessoa ou entrar em outra sala, o envio volta com erro `policy-violation` + `<supervised/>`. Quem está de fora e tenta falar com ela recebe `service-unavailable`, como se a conta não existisse. O avatar dela também não aparece pelas URLs públicas de avatar.

### 13.6. Erros

| Condição XMPP | Elemento | Quando | Texto nos apps |
|---|---|---|---|
| `forbidden` | `<supervised/>` | Ação proibida para ou sobre conta supervisionada | o `<text>` do servidor (vem em pt-BR e explica o caso); sem `<text>`: "Esta conta é supervisionada e não pode fazer isso." |
| `conflict` | `<supervised/>` | Responsável saindo, sendo removida ou apagando o círculo de origem | "Antes, tire a supervisão ou passe-a para outra pessoa." |
| `forbidden` | `<not-guardian/>` | `#unsupervise`/`#transfer-supervision`/`#reset-password`/`#delete-supervised` por quem não é a responsável | "Só a responsável atual pode fazer isso." |
| `item-not-found` | `<not-supervised/>` | A conta não é supervisionada | "Essa conta não é supervisionada." |
| `not-acceptable` | `<guardian-not-in-circle/>` | Nova responsável fora do círculo de origem | "A nova responsável tem de estar no círculo de origem." |
| `not-acceptable` | `<guardian-supervised/>` | Nova responsável é supervisionada | "Esta conta é supervisionada e não pode ser responsável." |
| `not-acceptable` | `<same-guardian/>` | Nova responsável é a atual | "Essa pessoa já é a responsável." |
| `item-not-found` | `<unknown-circle/>` | O círculo de origem não existe mais | "O círculo de origem não existe mais." |
| `policy-violation` | `<supervised/>` | Mensagem, presença ou iq da supervisionada para fora dos círculos | "Esta conta só conversa com as pessoas dos seus círculos." |

### 13.7. Casos de teste (iguais nos três lados)

17. Dona cria convite com "Conta supervisionada" → registro pelo link → a leitura mostra o selo para todos e `guardian` só para a própria conta.
18. Admin ou membro tenta criar convite supervisionado → `forbidden` + `<supervised/>` (o app nem mostra a opção para quem não é dona).
19. Conta supervisionada: sem "Adicionar contato", "Criar grupo", "Canais", "Convidar" e "Criar círculo"; com a linha "Conta supervisionada, responsável: …".
20. Supervisionada manda mensagem para quem não é do círculo (por exemplo, colando um endereço) → a mensagem falha com "Esta conta só conversa com as pessoas dos seus círculos."
21. Supervisionada tenta sair do círculo de origem → erro do servidor; sai de outro círculo → funciona.
22. Responsável tira a supervisão → a conta volta a ter tudo; passa a supervisão para outra pessoa do círculo → a nova responsável vê as ações.
23. Responsável tenta sair do círculo de origem ou apagá-lo → `conflict` + `<supervised/>`.
24. Conta supervisionada num app sem suporte (versão antiga ou outro cliente XMPP): as opções aparecem, mas o servidor recusa cada uma e a trava vale do mesmo jeito.
25. A responsável gera o link de troca de senha (`#reset-password`): o link abre a página, a senha nova vale, a antiga não, e os aparelhos da conta supervisionada são desconectados; outra pessoa recebe `not-guardian`.
26. Cadastro pelo link supervisionado (com `isacloud-supervised=1`): o app não mostra campo de senha, a conta é criada e entra; ninguém sabe a senha; a responsável troca pelo `#reset-password`. Link sem o parâmetro: cadastro comum.
27. A responsável exclui a conta supervisionada (`#delete-supervised`), confirmando com o nome de usuário: a conta some dos círculos para todos, o aparelho da supervisionada é desconectado e não entra mais (a tela da conta oferece "Remover do aparelho"), o mesmo nome de usuário fica livre para um cadastro novo; admin, membro ou outra pessoa recebem `not-guardian` (o app só mostra a ação para a dona do círculo); a conta supervisionada não roda o comando.

### 13.8. Senha automática no cadastro

Com `isacloud-supervised=1` no link, o app que faz o cadastro:

- gera uma senha forte (no iOS, 24 caracteres de um alfabeto sem caracteres ambíguos) e a usa no registro;
- **não mostra campo de senha**, nem desativado (o sistema poderia oferecer "Salvar senha" e guardá-la num gerenciador de senhas): no lugar, uma linha "Senha: ••••••••••" e a explicação "Criada automaticamente. Quem cuida da conta pode gerar um link para trocá-la.";
- sorteia de novo se a senha contiver o nome de usuário escolhido (a política de senha do servidor recusa);
- guarda a senha só no armazenamento seguro do app, sem tela que a revele.

Ninguém sabe a senha; para trocar, a responsável usa o `#reset-password` (seção 13.4).

### 13.9. Exclusão pela responsável (`#delete-supervised`)

Escrita em 11/12/2026. A conta supervisionada não pode se apagar (seção 13.5), e antes disso o único caminho era tirar a supervisão e esperar a conta, já livre, se apagar no próprio aparelho. Com este comando a responsável encerra a conta direto do app dela, inclusive quando não tem acesso ao aparelho (perdido, trocado, conta abandonada), sem a janela em que a conta fica livre.

```xml
<x xmlns='jabber:x:data' type='submit'>
  <field var='FORM_TYPE'><value>urn:xmpp:isacloud:circle:0</value></field>
  <field var='jid'><value>bia@isacloud.im</value></field>
</x>
```

- **Quem:** só a responsável atual (`not-guardian` para os outros; `not-supervised` se a conta não for supervisionada; `forbidden` + `<supervised/>` se quem pede for supervisionada). Só contas do mesmo domínio.
- **Ordem no servidor:**
  1. confere a responsável;
  2. derruba todas as sessões da conta, com o texto "Esta conta foi excluída pela responsável.";
  3. apaga a conta (`usermanager.delete_user`): o `user-deleted` tira a supervisão (`by = "guardian-deleted"`) e a conta sai dos círculos;
  4. apaga os dados que ficam no servidor: arquivo de mensagens, vCard/avatar, roster, PEP/OMEMO e, se possível, os arquivos enviados.
- **Resposta:** `status = "completed"`, com o texto "Conta excluída.". O círculo avisa os membros pelo fluxo normal de saída de membro (seção 5).
- **Sem prazo de carência:** a exclusão é imediata. A proteção contra engano é a confirmação forte no app (digitar o nome de usuário).
- **No aparelho da conta excluída:** a conexão cai e o login passa a falhar com erro de autenticação; o app trata como conta que não conecta (no iOS, "Remover do aparelho" aparece com a conta fora do ar).
- **Disco:** sem feature nova. Quem tem `#supervision` e o comando registrado oferece a ação; servidor antigo responde `item-not-found`/`feature-not-implemented` ao nó desconhecido, e o app mostra "A exclusão pela responsável não está disponível neste servidor."

