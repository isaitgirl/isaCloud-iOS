# Análise: Comunidades (grupos e canais com dono, admins e entrada por convite)

Data: 02/12/2026. Análise, sem código. **Nenhuma decisão tomada ainda**: as questões em aberto estão no fim, com uma recomendação em cada uma.

Base: o desenho dos círculos (`docs/analise-circulos.md` e `docs/contrato-circulos.md`), a XEP-0503 (Server-side spaces) e o recurso Spaces do Movim, que implementa essa XEP.

## Objetivo

Uma pessoa cria uma comunidade (por exemplo, "Coletivo Sul"). A comunidade tem **um dono e vários admins** e reúne **grupos e canais**. Para entrar, a pessoa precisa de **convite**. Quem é membro **circula livremente** pelos grupos e canais da comunidade, sem convite para cada sala. Vale para o isaCloud iOS e o isaCloud Android, e a Web vem depois.

A referência de produto são as Comunidades do WhatsApp, os servidores do Discord e os Spaces do Matrix. A XEP-0503 cita esses mesmos exemplos.

## Diferença para os círculos

Os círculos são um **grafo de contatos**: até 20 pessoas que se conhecem viram contatos umas das outras e dividem uma sala. A comunidade é um **recipiente de salas**: muito mais gente, quase sempre desconhecidos entre si, e ser membro funciona como passaporte para as salas.

| | Círculo | Comunidade |
|---|---|---|
| Membros viram contatos | Sim, todos com todos | **Não.** Com estranhos e centenas de pessoas, isso seria vazamento de presença. |
| Salas | Uma, que existe sempre | **Várias** (grupos e canais), mais uma sala fixa de **Avisos** |
| Tamanho | 20 | Centenas. Os canais grandes entram no canal leve (`urn:xmpp:isacloud:muc-light:0`). |
| Convite | De uso único (link ou conta existente) | O mesmo, mais um **link reutilizável** com validade, limite de usos e revogação |
| Saída forçada | Remover | Remover **e banir** (quem foi banido não volta pelo link) |
| Lista de membros | Todos veem todos | A decidir (ver as decisões em aberto) |

O que deu certo nos círculos e vale repetir: módulo próprio no servidor, namespace `urn:xmpp:isacloud:…:0`, descoberta no domínio da conta com os limites num formulário, uma leitura única, um aviso `headline` quando algo muda, comandos ad-hoc em uma ida e volta, erros com elemento específico, convite de conta existente pelas solicitações pendentes, componente de salas em que só o módulo cria salas, e o módulo de métricas separado e anônimo.

## O norte: XEP-0503 (Server-side spaces)

Fonte: https://xmpp.org/extensions/xep-0503.html, lida em 02/12/2026.

- **Estado:** Experimental, versão 0.3.0 de 03/05/2026. Autores: Nicolas Cedilnik e Timothée Jaussoin (mantenedor do Movim). A 0.2.0 (13/09/2025) reescreveu a XEP sobre PubSub.
- **Modelo:** um *space* é um **nó PubSub** (XEP-0060) com `pubsub#type` = `urn:xmpp:spaces:0`, num serviço PubSub que pode ter vários spaces. A configuração exige `notify_retract`, `persist_items` = true e `purge_offline` = false, e recomenda que o `publish_model` não seja `open`.
- **Conteúdo:** cada item do nó é uma coisa do space.
  - Sala: o item usa o `<conference>` dos favoritos (XEP-0402, `urn:xmpp:bookmarks:1`), com o JID da sala como id. A fixação usa `urn:xmpp:bookmarks-pinning:0`.
  - Outro nó PubSub, como um sub-space: `<subscription xmlns='urn:xmpp:pubsub:subscription:0'>` (XEP-0330).
  - Link: `jabber:x:oob`.
  - Avatar e banner: itens com ids fixos (`urn:xmpp:spaces:avatar:metadata:0` e `urn:xmpp:spaces:banner:metadata:0`) e payload XEP-0084.
- **Nome:** `pubsub#title` nos metadados do nó. A XEP não define um campo para a descrição.
- **Público ou privado:** público usa `access_model` = `open`; privado usa `authorize` ou `whitelist`.
- **Entrar num space** é **assinar o nó**.
- **A sala diz a qual space pertence:** no `disco#info`, a sala traz a feature `urn:xmpp:spaces:0` e um formulário com o campo `parent` (por exemplo `xmpp:spaces.exemplo.com?;node=dev`). Também deve ter `muc#roomconfig_pubsub` com o mesmo URI.
- **O que a XEP deixa de fora, de propósito:** controle de acesso, permissões, a relação entre os membros do space e as afiliações nas salas, papéis além de dono, a lista "meus spaces" e convites. A seção de segurança só diz que o assunto está fora do escopo.

Ou seja: a XEP-0503 dá o **formato do catálogo de salas**, que é a parte de interoperabilidade. Toda a parte de **regras** que nos interessa (convite, papéis, banimento, quem circula por onde) fica fora dela.

## O que o Movim fez

Fontes:

- Design: https://mov.im/community/pubsub.movim.eu/Movim/fb46d699-adc1-4fda-a76e-71ca1d246b80 (05/03/2026)
- Lançamento: https://mov.im/community/pubsub.movim.eu/Movim/a1f5a954-e80c-45bd-911b-62e1bf98f8da (24/04/2026)
- Histórico de versões: https://github.com/movim/movim/blob/master/CHANGELOG.md

O que foi apurado:

- **Desde a 0.33 "Halley"** (24/04/2026). As versões seguintes corrigiram um XSS no convite (0.34.1), ativaram o MAM nas salas dos spaces "de um jeito improvisado" (0.35.2) e corrigiram a sincronização de afiliações (0.35.3). Na `master`, ainda sem versão lançada, entrou um link de convite.
- **Servidor:** PubSub comum, sem módulo próprio. O Movim só mostra a função quando acha um serviço PubSub cujo nome **começa com `spaces.`**, porque ainda não implementou o filtro da XEP-0462. O guia de configuração deles é para o ejabberd.
- **Só spaces privados com `authorize`:** a pessoa cola a "chave" (`xmpp:spaces.…?;node=<id>`), pede para assinar o nó, e um dono aprova ou recusa. `whitelist` e `open` ficaram para depois.
- **A sincronização das afiliações é feita pelo próprio cliente:** quando entra uma sala, o Movim copia os membros e donos do space para ela. Quando entra um membro ou alguém vira dono, o Movim aplica a mudança em todas as salas. Eles mesmos reconhecem que outros clientes podem dessincronizar isso e falam num futuro "módulo de Space" no servidor.
- **A lista "meus spaces"** fica num nó privado da conta, com namespace do Movim (`spaces_subscriptions_node`), ainda não padronizado.
- **Papéis:** promover membro a admin e gerenciar os convites. Também dá para trocar ícone, descrição e notificação por space (nunca, só menção ou sempre). Os hats ainda não estavam integrados na 0.33.

Não conferimos: qual versão da XEP o Movim segue (a 0.33 é anterior à XEP 0.3.0) e se ele publica os campos `parent` e `muc#roomconfig_pubsub`. O código do Movim está no GitHub, mas a busca por código exige login.

## E o Prosody

Conferido no clone local `~/projects/lua/prosody-trunk`, revisão `92b881186e99`, de 10/10/2026:

- O **`authorize`** entrou só no trunk, em 31/03/2026, na revisão 14118 ("Support for 'authorize' access model"). **Não está no ramo 13.0, que é o que roda nos nossos servidores.** Por isso o fluxo de entrada do Movim (pedir para assinar e o dono aprovar) **não funciona hoje no nosso servidor**.
- **`open` e `whitelist` existem no 13.0.**
- O `util.pubsub` dispara eventos para nó criado ou apagado, item publicado ou retirado e assinatura pedida, criada ou removida, mas **não dispara evento em `set_affiliation`**. Se um cliente de fora mudar as afiliações do nó direto pelo PubSub, o módulo não fica sabendo sem um gancho próprio.

## Proposta: catálogo no formato da XEP-0503, regras no `mod_isacloud_communities`

Seguir a XEP-0503 no que ela define e manter fora dela o que ela deixa de fora, com o mesmo molde dos círculos:

1. **O catálogo é um space da XEP-0503.** Cada comunidade é um nó num serviço PubSub próprio (`spaces.isacloud.cc`, com prefixo `spaces.` para o Movim reconhecer, anunciado no `disco#items` de cada VirtualHost). As salas entram como itens `<conference>`, o nome vai em `pubsub#title` e o avatar e o banner usam os itens da 0.3.0. As salas anunciam o `parent` e o `muc#roomconfig_pubsub`. Isso custa pouco e deixa um Movim (ou outro cliente que adote a XEP) enxergar a comunidade.
2. **O dono do nó e das salas é o módulo.** Só o `mod_isacloud_communities` cria nós, publica itens e muda afiliações. Os papéis da comunidade são mostrados em `pubsub#owner` e nas afiliações das salas, mas a fonte da verdade é o store do módulo. Assim não há duas fontes divergindo e o problema do evento que falta em `set_affiliation` não existe.
3. **O nó usa `access_model` = `whitelist`,** e a lista de permitidos é mantida pelo módulo a partir dos membros. Isso funciona no Prosody 13 e combina com a entrada por convite.
4. **As afiliações nas salas são sincronizadas pelo servidor,** que é o "módulo de Space" que o Movim descreve como futuro. Quem entra na comunidade ganha afiliação em todas as salas abertas a ela, e quem sai ou é removido perde todas, com saída forçada (código 321). Como rede de segurança, o `muc-occupant-pre-join` confere se a pessoa é membro e se não está banida. Com os limites abaixo, cada entrada custa no máximo umas 20 gravações.
   - Isso corrige a recomendação inicial da conversa, que era dar a afiliação só na hora de entrar na sala. A sincronização completa é melhor para a interoperabilidade: o Movim e os outros clientes veem a lista de membros certa.
5. **As regras são do contrato isaCloud** (`urn:xmpp:isacloud:community:0`), igual aos círculos: descoberta, leitura `<communities/>`, aviso `community-changed`, comandos ad-hoc e erros. Os nossos apps leem **a nossa leitura**, que já vem com papel, salas, se a pessoa está em cada uma, contagens, pendentes e banidos, e não precisam falar PubSub. O nó da XEP-0503 é o espelho para os clientes de fora.

### Papéis e permissões (rascunho)

| Ação | owner | admin | member |
|---|---|---|---|
| Ver a comunidade e o catálogo de salas | sim | sim | sim |
| Entrar e sair de qualquer sala aberta à comunidade | sim | sim | sim |
| Falar nos grupos | sim | sim | sim |
| Falar nos canais e na sala de Avisos | sim | sim | não (entra sem voz) |
| Convidar | sim | sim | decisão 4 |
| Link reutilizável (criar e revogar) | sim | sim | não |
| Criar, renomear e apagar salas | sim | sim | não |
| Moderar mensagens (XEP-0425) | em todas as salas | em todas as salas | não |
| Remover membro | qualquer um | só `member` | não |
| Banir e desbanir | qualquer um | só `member` | não |
| Promover e rebaixar admin | sim | não | não |
| Transferir a posse | sim | não | não |
| Editar nome, descrição, avatar e banner | sim | sim | não |
| Apagar a comunidade | sim | não | não |
| Sair | sim, com as mesmas regras de transferência do círculo | sim | sim |

Afiliações nas salas: o dono da comunidade é `owner`, os admins são `admin`, os membros são `member` e os banidos são `outcast`, em todas as salas. Nos canais e na sala de Avisos, a sala é moderada: o membro entra como `visitor`.

### Salas

- **A sala de Avisos existe sempre:** é criada e apagada junto com a comunidade, só dono e admins falam nela, e ela já nasce nos favoritos de todo membro. Ela é também a **porta** do convite de conta existente, como a sala do círculo.
- **Grupos e canais** são criados por dono e admins, com um limite por comunidade. O servidor **não** põe todas as salas nos favoritos, para não encher a lista de conversas. O membro escolhe em quais entrar, e o favorito só entra quando ele entra na sala.
- **Componente das salas:** num host onde só o módulo cria salas (`restrict_room_creation = true`), separado do `groups.isacloud.cc` dos círculos (por exemplo `comunidades.isacloud.cc`). É a mesma razão dos círculos: o app só confia na marca `<community-invite>` quando ela vem desse domínio. A configuração também é outra: histórico, MAM, push e canal leve para salas grandes.
- **Canal leve automático** a partir de um tamanho (o `muc-light` já existe), porque é aí que as comunidades crescem.
- **Salas privadas dentro da comunidade** (só para alguns membros): decisão 7. A XEP prevê um atributo para isso no item da sala.

### Convites

- **Pessoa nova:** um convite XEP-0401 de registro com a comunidade embutida, como o `invite` dos círculos, devolvendo `uri`, `landing-url` e `expire`. Ao se registrar, a pessoa já entra na comunidade.
- **Conta existente:** convite mediado vindo da sala de Avisos com a marca `<community-invite>`. Cai nas solicitações pendentes e passa pelo filtro de desconhecidos, com a mesma regra de confiança do círculo: marca presente **e** domínio do `from` igual ao host das salas das comunidades. Aceitar é entrar na sala de Avisos; recusar é o `<decline>`.
- **Link reutilizável** (decisão 6): validade, limite de usos e revogação. Quem já tem conta abre o link e cai na mesma tela de aceite. A página do link pode mostrar também a "chave" `xmpp:spaces.isacloud.cc?;node=<id>` para quem usa Movim, mas o pedido de assinatura dele só funciona quando houver `authorize` no nosso Prosody (ver "E o Prosody").
- **Pedido de entrada** (a pessoa pede e um admin aprova): depois. É o fluxo `authorize` da XEP, e dá para fazer pelo nosso módulo sem depender do Prosody.
- **Banido** não entra por convite nem por link, e quem convida recebe um erro neutro. O banimento também fica valendo se a pessoa sair e for convidada de novo.

### Privacidade

- Entrar na comunidade **não** expõe a presença da pessoa. Ela só aparece nas salas em que entrar.
- **JID visível ou não** (decisão 5): em sala não anônima, todo mundo vê o JID de todo mundo, e numa comunidade de desconhecidos isso é vazamento. Em sala semi-anônima, só os moderadores veem o JID, mas aí o **OMEMO não funciona** (ele exige sala não anônima). O WhatsApp esconde o número em comunidades pelo mesmo motivo.
- **Lista de membros** (decisão 8): completa para dono e admins. O membro vê o número de membros e quem está em cada sala, pelo apelido.

### Leitura (rascunho do formato, não é contrato)

```xml
<iq type='get' id='m1'>
  <communities xmlns='urn:xmpp:isacloud:community:0'/>
</iq>

<iq type='result' id='m1'>
  <communities xmlns='urn:xmpp:isacloud:community:0'>
    <community id='k2p8' name='Coletivo Sul' role='admin' members='184'
               node='xmpp:spaces.isacloud.cc?;node=k2p8'
               announce='k2p8-avisos@comunidades.isacloud.cc'>
      <room jid='k2p8-geral@comunidades.isacloud.cc' kind='group' name='Geral' joined='true'/>
      <room jid='k2p8-vagas@comunidades.isacloud.cc' kind='channel' name='Vagas' joined='false'/>
    </community>
  </communities>
</iq>
```

- A lista de membros, os convites pendentes e os banidos **não** vêm aqui, porque podem ser grandes. Ficam numa consulta paginada separada, só para quem pode ver.
- `joined` é calculado pelo servidor a partir da afiliação e do favorito da pessoa.

### Comandos (rascunho)

`create`, `edit` (nome, descrição, avatar), `delete`, `room-create`, `room-edit`, `room-delete`, `invite`, `invite-existing`, `invite-link` (criar e revogar), `cancel-invite`, `set-role`, `transfer`, `remove`, `ban`, `unban`, `leave` e `members` (consulta paginada). Todos seguem as regras comuns do contrato dos círculos (seção 6).

### Limites (proposta inicial)

| Limite | Valor |
|---|---|
| `max-owned` | 2 comunidades por conta, porque comunidade atrai mais abuso que círculo |
| `max-members` | 500 |
| `max-rooms` | 20 salas por comunidade, contando a de Avisos |
| `max-pending-invites` | 50 por conta convidante, somando as comunidades |

O link reutilizável tem limite de usos e validade (por exemplo, 100 usos ou 30 dias), e o convite de comunidade passa pelo `registration_guard`, como o de círculo.

## No app (iOS e Android, iguais)

1. **Lista de comunidades,** ao lado do botão Círculos.
2. **Tela da comunidade:** cabeçalho com avatar, banner, nome e descrição; a sala de Avisos fixa; as salas com o botão "Entrar"; e, conforme o papel, Convidar, Membros e Configurações.
3. **Na lista de conversas,** as salas de uma comunidade levam a etiqueta da comunidade, como as etiquetas de círculo. Vale avaliar um filtro "Comunidades" na `ChatListFilterBar`.
4. **Na tela da sala:** "Grupo da comunidade Coletivo Sul", com atalho para a tela da comunidade.
5. **Convite recebido:** "Fulana te chamou para a comunidade Coletivo Sul", nas solicitações pendentes.
6. **Remoção ou banimento:** as salas da comunidade somem sem aviso, como a sala do círculo.

Os apps antigos recebem o convite da sala de Avisos como convite de grupo comum (o `<reason>` explica) e só enxergam as salas para as quais forem convidados. Dá para aceitar isso, como foi aceito nos círculos.

## Métricas (`mod_isacloud_measure_community`)

Mesmas regras de anonimato do `mod_isacloud_measure_circle`: nada de JID, nome ou sala, rótulos de hash no shell e um `reveal` com registro no log. Os pontos novos para acompanhar:

- banimentos;
- usos de link reutilizável e de quem pede entrada;
- comunidades que crescem rápido (sinal de spam);
- tamanho das salas, para o canal leve;
- divergência entre o store, as afiliações das salas e o nó da XEP-0503, na auditoria.

## Riscos

- **A XEP-0503 é experimental** e mudou duas vezes em um ano. Como os nossos apps leem o nosso contrato, uma mudança na XEP só afeta o espelho, não os apps.
- **O Movim escrevendo no nó ou nas salas:** um admin que use o Movim pode tentar mudar afiliações ou adicionar salas pelo PubSub. Na v1, o módulo é o único dono e o resto fica só para leitura. Na v2, dá para aceitar as edições do Movim validando no `item-published`, e as afiliações exigiriam um gancho próprio, porque o Prosody não dispara evento para elas.
- **Carga:** salas grandes com centenas de pessoas são o caso que exigiu o canal leve. Comunidades vão gerar várias salas assim.
- **Moderação:** com estranhos, aparecem denúncias e spam. A XEP-0425 já está no app, mas falta um caminho de denúncia (XEP-0377) e de recurso.

## Decisões em aberto

Marque cada uma. A recomendação vem primeiro.

1. **Membros viram contatos?** Recomendado: não.
2. **Quais contas podem entrar?** Recomendado: as de todos os hosts do nosso servidor (`isacloud.im`, `xmpp.social.br`, `voz.social.br`), sem federação na v1. Federação depois, se houver pedido.
3. **Quem cria comunidades?** Recomendado: qualquer conta, com `max-owned` = 2.
4. **Quem convida?** Recomendado: dono e admins, com a opção "membros podem convidar" nas configurações de cada comunidade.
5. **JID visível nas salas?** Recomendado: semi-anônimas (sem OMEMO) nos canais e na sala de Avisos. Nos grupos, a escolher: semi-anônimo também, ou não anônimo com OMEMO e um aviso na entrada.
6. **Link reutilizável?** Recomendado: sim, só para dono e admins, com validade, limite de usos e revogação.
7. **Salas privadas dentro da comunidade?** Recomendado: v2. Na v1, toda sala fica aberta a todos os membros.
8. **Quem vê a lista completa de membros?** Recomendado: só dono e admins.
9. **Espelho XEP-0503 na v1?** Recomendado: sim, só para leitura (o Movim enxerga, mas não edita).
10. **Quem usa Movim pode criar comunidade no nosso `spaces.`?** Recomendado: não na v1 (só o módulo cria nós).

## Ordem sugerida

1. Fechar as decisões acima e escrever o `docs/contrato-comunidades.md`, no molde do contrato dos círculos.
2. Servidor: `mod_isacloud_communities` (store, papéis, sincronização de afiliações, convites, banimento, sala de Avisos, comandos, leitura e aviso) e o componente das salas.
3. Servidor: o espelho XEP-0503 em `spaces.isacloud.cc`. Testar se o Movim (0.35 ou mais novo) enxerga a comunidade e entra nas salas.
4. Servidor: o `mod_isacloud_measure_community`.
5. Testar a fase 1 nos apps atuais: convite pela sala de Avisos e entrada nas salas convidadas.
6. Telas no iOS e no Android, a partir dos mesmos mockups.
7. Depois: salas privadas, pedido de entrada, denúncias e a Web.

## Referências

- XEP-0503: https://xmpp.org/extensions/xep-0503.html (0.3.0, 03/05/2026).
- Movim, design dos Spaces: https://mov.im/community/pubsub.movim.eu/Movim/fb46d699-adc1-4fda-a76e-71ca1d246b80
- Movim 0.33: https://mov.im/community/pubsub.movim.eu/Movim/a1f5a954-e80c-45bd-911b-62e1bf98f8da
- Movim, histórico de versões: https://github.com/movim/movim/blob/master/CHANGELOG.md
- Movim, configuração do ejabberd: https://github.com/movim/movim/wiki/Configure-ejabberd
- Prosody: `~/projects/lua/prosody-trunk`, `util/pubsub.lua` (`get_default_affiliation`, eventos) e a revisão 14118 (`authorize`, só no trunk).
- Círculos: `docs/analise-circulos.md`, `docs/contrato-circulos.md`.
- Canal leve: `docs/analise-canal-leve.md`.
