# Análise: conta supervisionada (menor de idade) nos círculos

**Pedido (04/12/2026):** num círculo, marcar um membro como menor de idade. Essa conta só pode conversar com as pessoas do próprio círculo.

**Resumo:** é possível. Funciona de verdade só se a trava for **no servidor**: o app pode esconder botões, mas a conta continuaria livre se entrasse por outro cliente (Gajim, Conversations, Web, um app modificado). O `mod_isacloud_circles` já sabe quem está em cada círculo, então a trava cabe nele (ou num módulo irmão, `mod_isacloud_supervision`). Os apps só mostram o estado e escondem o que não vale. A parte mais delicada não é técnica: é **quem pode marcar quem**, porque a mesma trava que protege uma criança isolaria um adulto se fosse usada contra ele.

Nome sugerido para o usuário: **"conta supervisionada"** (o app não precisa afirmar a idade de ninguém, e serve também para outros casos de tutela).

## 1. O que "só conversa com o círculo" precisa cobrir

Tudo o que sai e chega para a conta passa pelo servidor. A regra é uma lista de permitidos por conta:

**Permitidos** = a própria conta (outros aparelhos), o próprio servidor (upload, push, PEP, bookmarks, disco), os membros dos círculos de que a conta participa, as salas desses círculos, e uma pequena lista fixa na configuração (ex.: `reports@isacloud.im`, contas de avisos do isaCloud).

| Canal | Hoje | Com a supervisão |
|---|---|---|
| Mensagem 1:1 | qualquer JID | só permitidos; fora disso o envio volta com erro |
| Mensagem recebida de fora | entra | descartada; para quem mandou, a conta "não existe" (`service-unavailable`), sem revelar que há uma criança ali |
| Pedido de contato (presença `subscribe`) | qualquer um | só entre permitidos (os do círculo o servidor já cria sozinho) |
| Grupos e canais (MUC) | entra em qualquer sala | só nas salas dos seus círculos; canais públicos e grupos comuns bloqueados, inclusive a lista de canais |
| Convite de sala vindo de fora | chega como pendente | descartado |
| Ligação (Jingle, XEP-0353) | qualquer contato | só permitidos (a sinalização é mensagem/iq, cai na mesma regra) |
| Perfil (vCard, avatar, status) | vCard público | só permitidos leem |
| Federação (outros servidores) | aberta | fechada |
| Outros domínios nossos (`xmpp.social.br`, `voz.social.br`) | abertos | fechados (o círculo já é de um domínio só) |
| Convidar gente para o isaCloud / criar círculo / convidar para círculo | pode | não pode |
| Upload, push, mensagens agendadas, figurinhas, enquetes | normais | normais (são da própria conta ou vão para permitidos) |

O que **não** é coberto (e não deve ser prometido): link de conferência Galene ou de site aberto fora do app, outros apps no aparelho e o conteúdo das conversas. Com OMEMO o servidor não lê as mensagens, nem a pessoa responsável; supervisionar o conteúdo seria outro produto e quebraria a criptografia de ponta a ponta.

## 2. Quem marca, quem tira (a parte que exige decisão)

### 2.1 Como a conta vira supervisionada

| Opção | Como | Risco |
|---|---|---|
| **A. Na criação (recomendada)** | No convite por link do círculo, a dona escolhe "Convidar criança / conta supervisionada". A conta já nasce supervisionada pela dona. | Baixo: quem cria a conta é a família; a criança nunca teve uma conta livre. |
| B. Conta existente, com aceite | A dona pede; a conta recebe "Fulana quer supervisionar esta conta" e precisa aceitar. | Médio: um adulto pode ser pressionado a aceitar. |
| C. Conta existente, sem aceite | A dona marca e pronto. | **Alto: vira ferramenta de controle de um adulto por outro.** Não recomendo. |

Recomendação: **A** agora; **B** depois, se pedirem (para quem já criou a conta da criança antes da função existir), com o aviso claro do que muda e um prazo para desistir.

### 2.2 Quem é a pessoa responsável

Recomendação: a **dona do círculo que convidou** (não os admins). A supervisão guarda `{ responsável, círculo }`.

- Passar o círculo para outra pessoa **não** passa a supervisão sozinho: a responsável escolhe passar junto ou não.
- Apagar o círculo de onde vem a supervisão: o servidor recusa enquanto houver conta supervisionada por ele ("Antes, tire a supervisão ou passe-a para outra pessoa").
- A responsável sai do círculo: mesma regra (recusa até resolver a supervisão).

### 2.3 Como a supervisão termina

- A responsável tira quando quiser.
- Sem data de término (decisão de 04/12/2026): dura até a responsável tirar.
- Escape: a administração do servidor tira por comando no shell (caso de abuso ou de responsável que sumiu), registrado na auditoria do `mod_isacloud_measure_circle`.
- A conta supervisionada **não** tira sozinha, **não** sai do círculo de origem e **não** apaga a própria conta (o pedido de exclusão vai para a responsável). Pode trocar a própria senha e sair de outros círculos (decisão de 04/12/2026).

### 2.4 Outros círculos

A conta supervisionada pode estar em mais de um círculo (ex.: família da mãe e do pai). Recomendação: só a responsável pode pôr a conta em outro círculo (o `invite-existing` para uma conta supervisionada é recusado para qualquer outra pessoa, com `<supervised/>`). Assim, todos os permitidos foram aprovados por ela.

## 3. O que muda no servidor

**Onde fica (decidido em 04/12/2026):** num módulo novo, `mod_isacloud_supervision`, que depende do `mod_isacloud_circles`. Motivos: o módulo dos círculos já é grande (cerca de 1.360 linhas); a trava mexe em todo o tráfego da conta e é outro assunto; o módulo à parte liga por host e sai da configuração sem tocar nos círculos, que já estão em produção; os testes ficam separados.

O `mod_isacloud_circles` ganha só **pontos de extensão** (família de eventos `isacloud-circles/`, separada dos eventos de métricas), que não mudam nada enquanto ninguém os ouve:
- vetos: `pre-create`, `pre-leave`, `pre-remove`, `pre-delete`, `pre-transfer`, `pre-invite-existing` (comando e menu da sala) e `pre-invite-new`, este podendo acrescentar dados ao convite (`additional_data`);
- extensão: `layout` (campos a mais nos formulários, como o `supervised` do `#invite`), `member-attrs` (atributos a mais no `<member>`), `joined-by-invite` (pessoa entrou por convite, com os dados do convite) e `changed` (círculo mudou ou foi apagado, para refazer o cache);
- função exportada `circle_peers(username)`: membros e salas dos círculos da conta (base da lista de permitidos).

No `mod_isacloud_supervision`:

- **Store** `isacloud_supervision` (keyval): usuário → `{ guardian, circle, since }`.
- **Lista de permitidos** em cache por conta (membros dos círculos + salas + lista fixa), refeita quando um círculo muda (o módulo já dispara eventos para isso).
- **Saída:** ganchos `pre-message/*`, `pre-presence/*` e `pre-iq/*` da sessão c2s da conta supervisionada. Destino fora da lista volta como erro `policy-violation` com `<supervised xmlns='urn:xmpp:isacloud:circle:0'/>`. Iq para o próprio servidor e para a própria conta passa.
- **Entrada:** ganchos `message/*`, `presence/*` e `iq/*` destinados à conta, com prioridade alta: remetente fora da lista é descartado como se a conta não existisse.
- **Salas:** a entrada numa sala é presença para o JID da sala, então já cai na regra de saída (só salas dos seus círculos). A descoberta de canais (disco items do componente) também.
- **Convites:** a conta supervisionada não cria convites (`#invite`, `#invite-existing`, o convite do `mod_invites` "Convidar para o isaCloud", o menu de convidar da sala) nem círculos.
- **Registro:** pelo `pre-invite-new`, o convite de pessoa nova leva `isacloud_supervised = true` nos dados extras; pelo `joined-by-invite`, a supervisão é gravada junto com a entrada no círculo.
- **Contrato** (`urn:xmpp:isacloud:circle:0`, versão nova, combinada com o Android):
  - disco#info: feature `...#supervision`;
  - leitura: `<member jid='…' supervised='true'/>` (os membros veem o selo; a própria conta vê quem é a responsável);
  - comandos: `#unsupervise`, `#transfer-supervision`; campo `supervised` no `#invite` de pessoa nova (a supervisão só nasce na criação da conta);
  - erro `<supervised/>` com os textos oficiais.
- **Bloqueios da própria conta:** `leave` do círculo de origem recusado; exclusão da conta pelo cliente (XEP-0077 `<remove/>`) recusada.
- **Testes** no Docker (`circles/teste/run.sh`): envio e recebimento bloqueados, sala de fora, convite de fora, federação, vCard, saída do círculo de origem e exclusão da conta recusadas, apagar círculo com supervisionada.

O `mod_firewall` já está instalado e conseguiria parte disso com regras, mas a lista de permitidos depende dos círculos; num módulo junto dos círculos fica mais simples de manter e de testar.

## 4. O que muda nos apps (iOS e Android no mesmo dia)

- **Responsável:** no convite por link, a escolha "Conta supervisionada"; na tela do círculo, o selo na pessoa (visto por todos do círculo) e as ações tirar ou passar a supervisão.
- **Conta supervisionada:** uma linha em Configurações, "Conta supervisionada por Fulana"; sem "Adicionar contato", "Criar grupo", "Canais", "Convidar para o isaCloud" e "Criar círculo"; erro amigável se algo for recusado ("Esta conta só conversa com as pessoas dos seus círculos").
- Sem notificação nova: o resto do app segue igual.

## 5. Questões legais (referência)

A Isadora decidiu seguir sem checagem jurídica (04/12/2026). Ficam aqui as leis que tratam do tema, como referência:
- **ECA Digital (Lei 15.211/2025)**, que trata de crianças e adolescentes em serviços digitais e fala em ferramentas de supervisão pelos responsáveis e no vínculo da conta do menor com um responsável;
- **LGPD, art. 14** (dados de crianças com consentimento de um responsável);
- os termos de uso do isaCloud (idade mínima, quem responde pela conta supervisionada).

A função vai na direção dessas regras (vínculo com uma pessoa responsável e ferramenta de supervisão), mas não garante sozinha o cumprimento delas.

## 6. Tamanho

- Servidor: a maior parte (ganchos de entrada e saída, store, comandos, testes). É o equivalente a uma etapa grande dos círculos.
- Apps: pequeno a médio (um campo no convite, um selo, uma linha em Configurações, esconder quatro entradas e um texto de erro).
- Pode sair em fases: **0** pontos de extensão no `mod_isacloud_circles` (sem efeito sozinhos); **1** o `mod_isacloud_supervision` (criação supervisionada, trava, comandos); **2** apps.

## 7. Decisões (04/12/2026)

1. **Como a conta vira supervisionada:** só na criação, pelo convite por link do círculo (opção A). Conta existente não vira supervisionada.
2. **Responsável:** só a dona do círculo que convidou.
3. **Data de término:** não há; dura até a responsável tirar (ou a administração, em caso de abuso).
4. **Outros círculos:** só a responsável põe a conta em outro círculo; convite de qualquer outra pessoa é recusado com `<supervised/>`.
5. **A conta supervisionada não pode:** sair do círculo de origem nem apagar a própria conta. Pode trocar a senha e sair dos outros círculos.
6. **Selo "supervisionada":** visto por todos do círculo.
7. **Permitidos fora dos círculos:** só `reports@isacloud.im`.
8. **Checagem jurídica:** a Isadora decidiu que não precisa.

## 8. Fase 1 no servidor (04/12/2026)

Implementada e testada no Docker, sem implantação, no repositório isacloud-custom-plugins: branches `feature/circulos-pontos-de-extensao` (pontos de extensão) e `feature/supervisao` (módulo, ver `supervision/README.md`). O que a revisão acrescentou ao desenho:

- **Trava também pelo remetente:** o servidor tem `mod_rest` e `mod_post_msg`, que mandam stanzas por HTTP sem passar pelo app; por isso qualquer stanza com remetente supervisionado para destino não permitido é descartada, inclusive para a federação. Isso também impede que o status online chegue a um ex-colega que ficou no roster depois de sair do círculo com "manter contatos".
- **Avatar por HTTP:** o `mod_http_avatar` e o `mod_http_pep_avatar` serviam a foto de qualquer conta por URL; nas nossas cópias, a conta supervisionada não mostra avatar.
- **Nem admin nem dona:** a supervisionada não pode ser promovida a admin nem receber a posse, nem por transferência nem por herança (dois pontos de extensão novos nos círculos: `pre-set-role` e `can-own`). Se só restarem supervisionadas num círculo cuja dona saiu ou foi apagada, o círculo é apagado.
- **Gravação no registro:** se gravar a supervisão falhar, a conta recém-criada é apagada (nunca nasce livre).
- **Lista de permitidos:** aceita domínios; na implantação entram os hosts de upload.
- **Fase 2 (apps):** o fio está na seção 13 do `docs/contrato-circulos.md`; o guia do Android, em `docs/guia-supervisao-android.md`, vale como especificação também para o iOS.
