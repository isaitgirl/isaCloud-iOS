# Contrato: amigos do fediverso (`urn:xmpp:isacloud:fediverse:0`)

Escrito em 22/12/2026. **Estado: servidor em produção, Android validado com contas reais, iOS em implementação.** Redesenhado no mesmo dia: **a lista de quem a pessoa segue fica só no aparelho dela**, e o servidor nunca a recebe. É a regra que o servidor (`mod_isacloud_fediverse`, em `isacloud-custom-plugins`), o isaCloud iOS e o isaCloud Android seguem no fio. Se algo aqui mudar, muda nos três.

- Plano do iOS: `docs/implementacao-fediverso-ios.md`
- Guia do Android: `docs/guia-fediverso-android.md`
- Guia para admins de instâncias (chamadas HTTP e o que liberar): `docs/fediverso-para-admins.md`. **Mudou uma chamada aqui, muda lá.**

## 1. O que é

A pessoa conecta a conta do fediverso (`@fulana@mastodon.social`) à conta XMPP. O app lê quem ela segue, direto da instância, e descobre quem também está no isaCloud. O endereço XMPP de alguém só aparece depois que **o app dessa pessoa** confirma que ela também segue quem procura. O app oferece "Adicionar", que é o pedido de contato de sempre.

### Como funciona, com Ana procurando e Bia sendo encontrada

1. As duas conectam a conta. O servidor confere que o endereço é mesmo delas, com uma permissão que **não** lê a lista de seguidos.
2. O app de cada uma lê a própria lista direto da instância e a guarda só no aparelho.
3. O app da Ana baixa do servidor os códigos de quem ligou "me encontrem" e compara com a lista, no aparelho.
4. A Bia está lá: o app da Ana pede confirmação ao servidor, que entrega a pergunta ao app da Bia.
5. O app da Bia vê que ela segue a Ana e confirma, sem incomodar a Bia.
6. A Ana vê o endereço XMPP da Bia. Se a Bia não seguisse a Ana, o app dela ficaria em silêncio, e a Ana não saberia de nada.

### Decisões

1. **Só mútuos.** O JID de alguém só aparece para quem essa pessoa também segue, e quem confirma é o app dela.
2. **Aparecer é opcional e começa desligado:** "Permitir que meus mútuos do fediverso me encontrem".
3. **Procurar e ser encontrado são independentes.** Dá para procurar com a opção desligada.
4. **Digitar o endereço não basta.** O vínculo só existe depois da autorização na instância.
5. **A lista de seguidos nunca passa pelo servidor**, e ele só pede a permissão que não a lê. No snac, que não aplica escopos, o token daria acesso a tudo: ali a garantia é o nosso código, que só confere a identidade e revoga.
6. **Uma tela só, "Fediverso"**, com dois caminhos: a conta (configurações) e os contatos ("Encontrar amigos no fediverso"). Não entra no cadastro.
7. **O vínculo não é publicado** em vCard nem PEP.
8. **Conta supervisionada não usa e não aparece.**
9. Vale entre `isacloud.im`, `voz.social.br` e `xmpp.social.br`: uma conta de um domínio encontra contas dos outros dois.

### O que cada um fica sabendo (não prometer mais do que isto)

| Quem | Fica sabendo | Não fica sabendo |
|---|---|---|
| Operadora do servidor | O endereço do fediverso de cada conta vinculada; quem pediu confirmação sobre quem (ou seja, que provavelmente segue); quem confirmou | O resto da lista de ninguém. Nem se a falta de resposta é "não segue" ou "não abriu o app" |
| Outra conta vinculada, com conhecimento técnico | Se um endereço que ela **já conhece** está no isaCloud com a opção ligada | O endereço XMPP, sem a confirmação |
| App de quem é encontrado | O endereço do fediverso de quem perguntou. **Nunca é mostrado na tela** | O endereço XMPP de quem perguntou |

## 2. Regras gerais do protocolo

- Namespace: `urn:xmpp:isacloud:fediverse:0`. Mudança incompatível vira `:1`.
- **Descoberta:** o `disco#info` do **domínio da própria conta** traz `<feature var='urn:xmpp:isacloud:fediverse:0'/>`. Sem ela, o app esconde tudo.
- Todos os pedidos são IQs para a **própria conta** (sem `to`). O servidor só aceita sessão c2s da própria conta.
- Endereço no fio: `fulana@mastodon.social`, em minúsculas e **sem** o `@` inicial. O servidor aceita com ou sem o `@` e com espaços nas pontas. Os apps mostram com o `@`.
- Datas em UTC, ISO 8601. Booleanos: `true` ou `false`.

| Pedido | Tipo | Resposta | Para quê |
|---|---|---|---|
| `<fediverse/>` | get | `<fediverse/>` | ler o vínculo (seção 3) |
| `<start/>` | set | `<authorize/>` | começar a autorização (seção 4.1) |
| `<finish/>` | set | `<fediverse/>` | confirmar o vínculo (seção 4.3) |
| `<directory/>` | get | `<directory/>` | códigos de quem pode ser encontrado (seção 5.2) |
| `<ask/>` | set | vazia | pedir confirmação sobre os encontrados (seção 5.3) |
| `<inbox/>` | get | `<inbox/>` | perguntas para mim e amigos confirmados (seção 5.4) |
| `<confirm/>` | set | vazia | confirmar que sigo quem perguntou (seção 5.5) |
| `<settings/>` | set | `<fediverse/>` | ligar ou desligar "me encontrem" (seção 6) |
| `<unlink/>` | set | `<fediverse/>` | desvincular (seção 6) |

## 3. Ler o vínculo

```xml
<iq type='get' id='f1'>
  <fediverse xmlns='urn:xmpp:isacloud:fediverse:0'/>
</iq>

<!-- vinculada -->
<iq type='result' id='f1'>
  <fediverse xmlns='urn:xmpp:isacloud:fediverse:0'
             address='fulana@mastodon.social' api='mastodon.social'
             discoverable='true' linked='2026-12-22T14:00:00Z'/>
</iq>

<!-- não vinculada -->
<iq type='result' id='f1'>
  <fediverse xmlns='urn:xmpp:isacloud:fediverse:0'/>
</iq>
```

`api` é o host da API da instância, que pode ser diferente do domínio do endereço. O app lê o vínculo ao conectar e ao abrir a tela.

**Servidores parceiros.** Quando os admins de dois servidores combinam uma parceria, o vínculo traz também:

```xml
<fediverse xmlns='urn:xmpp:isacloud:fediverse:0' address='…' api='…' discoverable='true' linked='…'>
  <peers accepted='false'>
    <peer domain='parceiro.example'/>
  </peers>
</fediverse>
```

- Sem parceiros, o servidor não manda `<peers/>`, e o app **não mostra** a opção.
- É uma opção só, para todos os parceiros, e começa desligada. Vale para procurar e, com "me encontrem" ligado, para ser encontrado.

## 4. Conectar

Este fluxo só cria ou troca o vínculo. Logo depois dele, o app carrega a lista (seção 5.1), que pede uma **segunda autorização** na instância. São duas porque uma vale para o servidor, sem acesso à lista, e a outra só para o app.

### 4.1. Começar

```xml
<iq type='set' id='f2'>
  <start xmlns='urn:xmpp:isacloud:fediverse:0' address='fulana@mastodon.social' discoverable='false'/>
</iq>

<iq type='result' id='f2'>
  <authorize xmlns='urn:xmpp:isacloud:fediverse:0' session='Zk3…'
             url='https://mastodon.social/oauth/authorize?…' expires='2026-12-22T14:10:00Z'/>
</iq>
```

- `discoverable` é opcional. Sem ele, vale o que já está salvo; sem vínculo, `false`.
- **Nada é gravado no vínculo aqui.** Endereço e opção só valem depois do `<finish/>`.
- A sessão pertence ao JID que a abriu, vale 10 minutos e serve uma vez. Um novo `<start/>` da mesma conta cancela a anterior.
- O servidor consulta a instância antes de responder. O app espera até 30 segundos.
- O app só abre `url` se ela for `https`.

### 4.2. Navegador e volta ao app

1. O app abre `url` num navegador do sistema (nunca numa WebView própria).
2. A pessoa autoriza. A instância volta para `https://<domínio da conta>/isacloud_fediverse/callback`.
3. O servidor mostra uma página curta que leva de volta ao app, com um botão "Voltar ao app" caso a volta automática falhe:

```
isacloud-fediverse://done?session=Zk3…&code=9fQ…
isacloud-fediverse://done?session=Zk3…&error=access_denied
```

- `code` é gerado **pelo nosso servidor** (128 bits ou mais). Não é o código OAuth da instância, que nunca vai para o app.
- `error`: `access_denied` (a pessoa recusou) ou `failed` (qualquer outro caso).
- O app só aceita a volta se `session` for a que **ele mesmo** abriu e que ainda está pendente. Senão, ignora em silêncio.

### 4.3. Confirmar

```xml
<iq type='set' id='f3'>
  <finish xmlns='urn:xmpp:isacloud:fediverse:0' session='Zk3…' code='9fQ…'/>
</iq>

<iq type='result' id='f3'>
  <fediverse xmlns='urn:xmpp:isacloud:fediverse:0'
             address='fulana@mastodon.social' api='mastodon.social'
             discoverable='false' linked='2026-12-22T14:02:00Z'/>
</iq>
```

- O servidor só troca o código da instância por um token **neste momento**, confere a identidade, revoga o token e grava o vínculo. O app espera até 30 segundos.
- Se a conta já tinha outro endereço, o novo substitui o antigo.

**Por que existe este passo:** sem ele, alguém poderia abrir uma sessão na própria conta, mandar a `url` para outra pessoa e, se ela autorizasse, ficar com o endereço dela vinculado ao próprio JID. Com o `<finish/>`, o `code` só chega ao aparelho de quem autorizou, e só a conta que abriu a sessão pode usá-lo.

## 5. Encontrar amigos

### 5.1. Carregar a lista (o app e a instância, sem o nosso servidor)

O app fala **direto** com o host `api` do vínculo, sempre por `https`:

1. `POST /api/v1/apps`, com `client_name=isaCloud`, `redirect_uris=isacloud-fediverse://list` e `scopes=read:accounts`. Um registro novo a cada carga; `client_id` e `client_secret` ficam só na memória do app.
2. PKCE com `S256`, se `/.well-known/oauth-authorization-server` anunciar suporte. Qualquer 3xx, 4xx ou corpo inesperado significa "sem PKCE".
3. Abrir `/oauth/authorize` no navegador do sistema, com `state` aleatório. A volta é `isacloud-fediverse://list?code=…&state=…`. `state` diferente: ignorar em silêncio.
4. Trocar o código por token em `/oauth/token`.
5. `GET /api/v1/accounts/verify_credentials`: a conta tem de ser a do vínculo. O `username` tem de ser igual à parte local de `address`, sem diferenciar maiúsculas. Senão, texto de `identity-mismatch`.
6. `GET /api/v1/accounts/:id/following?limit=80`, seguindo o cabeçalho `Link` **somente** para o mesmo host e o mesmo caminho. Parar em 5.000 contas, em 126 páginas ou em URL repetida.
7. Revogar o token em `/oauth/revoke`, **também em caso de falha**.

Regras:

- Guardar só `address` e `name` de cada conta, com a data da carga. `acct` sem domínio recebe o domínio de `address`. Tudo em minúsculas, com domínio internacional em ASCII.
- A lista fica em arquivo do app, por conta XMPP, **fora do backup e da sincronização**. A lista nova só troca a anterior se a carga terminou.
- Apagar ao desvincular, ao remover a conta do app e quando o vínculo lido tiver outro `address` ou não existir.
- Não seguir redirecionamentos nas chamadas à API. Até 10 segundos por pedido e 2 MB por resposta.
- **A lista, o token e os segredos nunca vão para o nosso servidor nem para o log.**
- Cada aparelho tem a sua lista. Um aparelho sem lista não procura nem confirma, mas mostra os amigos já confirmados.

### 5.2. Comparar no aparelho

```xml
<iq type='get' id='f4'>
  <directory xmlns='urn:xmpp:isacloud:fediverse:0'/>
</iq>

<iq type='result' id='f4'>
  <directory xmlns='urn:xmpp:isacloud:fediverse:0' salt='c2FsLWRlLXRlc3Rl' count='2'>BASE64</directory>
</iq>
```

- O texto é o base64 (padrão, com `=`) de `count` códigos de 32 bytes, juntos e em ordem crescente.
- Código: `SHA-256(salt + "\0" + endereço)`, em UTF-8, com `salt` usado **como texto**, sem decodificar. O `salt` pode mudar a qualquer momento: usar sempre o da mesma resposta.
- Vetor de teste: `salt` = `c2FsLWRlLXRlc3Rl` e endereço = `bia@bolha.us` dão `VzmE5mJ3hbV8iWXlAJ8EFA3b0BqW17suW6EkZ5Yt7X0=`.
- O app calcula o código de cada seguido e procura na resposta. **Não guarda a resposta.**
- Os códigos não são segredo: quem já conhece um endereço consegue testá-lo. Por isso só uma conta vinculada pode pedir, e com limite.

**Os encontrados nesta etapa nunca aparecem na tela**, nem em número. Eles ainda não confirmaram nada.

### 5.3. Pedir confirmação

```xml
<iq type='set' id='f5'>
  <ask xmlns='urn:xmpp:isacloud:fediverse:0'>
    <to address='bia@bolha.us'/>
    <to address='caio@mastodon.social'/>
  </ask>
</iq>

<iq type='result' id='f5'/>
```

- Até 100 endereços por pedido.
- A resposta é **sempre vazia e igual**, mesmo que o endereço não exista, esteja escondido ou tenha bloqueado quem pergunta.
- O app guarda, junto da lista, quando perguntou por cada endereço, e só repete depois de **7 dias**. Assim o limite diário (seção 7.6) sobra para os novos.
- Repetir a pergunta não cria outra: só renova o prazo de 30 dias. Se já houve confirmação, nada muda.

### 5.4. Perguntas e amigos confirmados

```xml
<iq type='get' id='f6'>
  <inbox xmlns='urn:xmpp:isacloud:fediverse:0'/>
</iq>

<iq type='result' id='f6'>
  <inbox xmlns='urn:xmpp:isacloud:fediverse:0'>
    <question address='ana@mastodon.social'/>
    <match jid='bia@voz.social.br' address='bia@bolha.us'/>
  </inbox>
</iq>
```

- `<question/>`: alguém com esse endereço quer saber se é seguido de volta. Só vem com "me encontrem" ligado.
- `<match/>`: confirmado. É o que a tela mostra. Vale por 30 dias.
- `<match … peer='parceiro.example'/>`: o amigo foi confirmado por esse servidor parceiro. O app usa este atributo, e não o domínio do JID, porque um parceiro pode ter vários domínios.
- Os elementos e os atributos vêm em qualquer ordem. O app ordena por nome.
- O nome vem da lista local, pelo endereço; sem nome, mostrar o endereço.
- O mesmo endereço pode vir em dois `<match/>`, se a pessoa conectou duas contas XMPP.
- O app lê **ao conectar**, ao abrir a tela e ao receber o aviso:

```xml
<message type='headline' from='ana@isacloud.im' to='ana@isacloud.im/celular'>
  <changed xmlns='urn:xmpp:isacloud:fediverse:0'/>
</message>
```

O aviso só vale se vier da **própria conta** (sem `from`, ou com o próprio JID simples). Não vai para o histórico nem gera push. **Consequência:** a confirmação só acontece quando o app da outra pessoa conectar.

### 5.5. Confirmar

```xml
<iq type='set' id='f7'>
  <confirm xmlns='urn:xmpp:isacloud:fediverse:0'>
    <to address='ana@mastodon.social'/>
  </confirm>
</iq>

<iq type='result' id='f7'/>
```

- Para cada `<question/>`, o app procura o endereço na lista local. Está nela: confirma sozinho. **Não está, ou não há lista: não faz nada**, não avisa o servidor e não mostra nada.
- A pergunta sem resposta continua no servidor até vencer. Se a pessoa passar a seguir quem perguntou e atualizar a lista, o app confirma na próxima leitura.
- Depois de carregar uma lista nova, o app lê o `<inbox/>` de novo.
- Uma confirmação vale para todas as contas XMPP com aquele endereço que perguntaram.
- O servidor só aceita confirmação de pergunta aberta. Endereço sem pergunta: ignorado, com a mesma resposta vazia.

### 5.6. Adicionar

É a inscrição de presença normal (RFC 6121). Não há comando novo, nem "adicionar todos". Quem já é contato também aparece: o app compara com o roster e mostra "Já é seu contato" ou "Pedido enviado".

## 6. Mudar a opção e desvincular

```xml
<iq type='set' id='f8'>
  <settings xmlns='urn:xmpp:isacloud:fediverse:0' discoverable='true'/>
</iq>

<iq type='set' id='f9'>
  <unlink xmlns='urn:xmpp:isacloud:fediverse:0'/>
</iq>
```

- Os dois respondem com o `<fediverse/>` atualizado (vazio depois do `<unlink/>`) e valem na hora.
- **Desligar:** a pessoa sai do `<directory/>`, as perguntas para ela são apagadas e as confirmações que ela deu deixam de aparecer para os outros. Religar **não** as traz de volta. Ela continua vendo os amigos que encontrou.
- **Desvincular:** o mesmo, e apaga também o que ela encontrou. O que ela perguntou deixa de valer na hora e é apagado das caixas dos outros em até uma hora. O app apaga a lista local.
- **Servidores parceiros:** `<settings discoverable='true'><peers accepted='true'/></settings>`. Sem `<peers/>`, essa opção fica como está. Ao ligar, o app esquece as perguntas já feitas e procura na hora e de novo 75 s depois; ao desligar, o servidor esquece as perguntas aos parceiros. Desvincular também desliga a opção.
- `<settings/>` sem vínculo: erro `not-linked`. `<unlink/>` sem vínculo: sucesso.
- `<unlink/>` também cancela uma autorização em andamento.
- Desvincular não mexe nos contatos já adicionados.

## 7. Obrigações do servidor

### 7.1. Endereço e instância

1. Validar o formato `usuario@dominio`, converter domínio internacional para ASCII e passar tudo para minúsculas.
2. WebFinger em `https://dominio/.well-known/webfinger?resource=acct:usuario@dominio`.
3. O endereço canônico é o `subject` da resposta. **Se o domínio do `subject` for diferente do digitado, repetir o WebFinger no domínio do `subject` e exigir o mesmo `rel=self`.** Sem isso, um servidor malicioso poderia se declarar `fulana@mastodon.social`.
4. O host do `rel=self` (`application/activity+json`) é o host da API.

### 7.2. Autorização

- Registrar o app em `POST /api/v1/apps` **a cada `<start/>`**, e guardar `client_id` e `client_secret` só na sessão, em memória. Nada de reaproveitar: o snac apaga o app ao revogar o token e guarda no app quem autorizou, então duas pessoas com o mesmo registro se confundiriam.
- Escopo: **`profile`**, e só ele. Ele confirma quem é a pessoa e **não** lê a lista de seguidos.
- **Nunca trocar por `read:accounts`** quando a instância não aceitar `profile`: responder `unsupported-instance`. O campo `scope` da resposta do token tem de ser exatamente `profile`; senão, revogar e responder `unsupported-instance`.
- Revogar o token logo após conferir a identidade, também em caso de falha.
- PKCE com `S256` quando a instância anunciar suporte em `/.well-known/oauth-authorization-server` (Mastodon 4.3 ou mais novo).
- `state` aleatório, ligado à sessão.

### 7.3. Identidade

`GET /api/v1/accounts/verify_credentials` com o token. A conta devolvida tem de ser a mesma do `rel=self`: comparar o `uri` da conta quando existir; senão, o `username` com a parte local do endereço canônico, sem diferenciar maiúsculas. Diferente: `identity-mismatch`, e nada é gravado.

### 7.4. Perguntas e confirmações

- O `<directory/>` traz só quem está `discoverable`, com conta existente, habilitada e não supervisionada. A própria conta fica de fora. Bloqueios **não** mudam o `<directory/>`, para não dar pista; valem na entrega.
- Entregar ou mostrar qualquer pergunta ou confirmação exige, **conferido na hora da leitura**: as duas contas existem, estão habilitadas e vinculadas ao mesmo endereço de quando o registro foi criado; quem é encontrado está `discoverable`; nenhuma é supervisionada; nenhuma bloqueou a outra (store `blocklist` do host de cada uma, por JID ou domínio). **Erro de leitura: não entregar.**
- Um registro mais antigo que o vínculo de qualquer uma das partes, ou que a última vez que a opção foi ligada, não vale.
- Quem confirma revela **o próprio** JID, e só para quem perguntou. O JID de quem perguntou não vai para o outro lado.
- Uma instância mentirosa não ganha nada: a confirmação vem do app da outra pessoa, nunca da instância de quem procura.
- Nada que o servidor responde pode diferenciar "não segue", "bloqueou", "escondida" e "ainda não abriu o app".

### 7.5. Armazenamento

| Store (por VirtualHost, `keyval`) | Conteúdo |
|---|---|
| `isacloud_fediverse` | usuário → `{ address, api, discoverable, since, linked }`; `since` é quando a opção foi ligada |
| `isacloud_fediverse_inbox` | usuário → perguntas recebidas e confirmações obtidas, com datas. Some em 30 dias |

- O índice `endereço → { jid = true }` fica em memória, **compartilhado entre os três VirtualHosts**. Cada host o monta ao carregar o módulo e retira a sua parte ao descarregar.
- `user-deleted`: apagar o vínculo, o `inbox` e a entrada do índice.
- Trocar de endereço: apagar o `inbox` no `<finish/>`.
- Sessões e tokens: só em memória.

### 7.6. Rede e abuso

O servidor acessa hosts digitados por usuários. Em **toda** requisição, inclusive após redirecionamento:

- só `https`, porta 443, com certificado válido;
- recusar IP literal e nomes que resolvam para endereço privado, loopback, link-local, CGNAT ou reservado (IPv4 e IPv6), **e conectar no IP que foi conferido**;
- no máximo 3 redirecionamentos, 10 segundos por requisição e 2 MB por resposta;
- por conta: no máximo 5 `<start/>` e 20 `<directory/>` por hora, 200 endereços perguntados por dia e 500 perguntas guardadas (acima disso, a nova é descartada em silêncio);
- requisições assíncronas, para nunca travar o Prosody.

`User-Agent` do servidor: `isaCloud-fediverso/1.0 (+https://isacloud.com.br)`. Dos apps, na seção 5.1: `isaCloud-iOS/<versão> (+https://isacloud.com.br)` e `isaCloud-Android/<versão> (+https://isacloud.com.br)`.

Nunca registrar em log: token, `code`, endereço do fediverso, JID, perguntas ou confirmações. Métricas só com contagens. O domínio de uma instância com problema pode ir para o log (ver "Diagnóstico nos apps").

### 7.7. Implantação

- O módulo entra nos três VirtualHosts públicos. Os domínios reservados ficam sem a feature, menos o `im.isacloud.cc`, usado nos testes (seção 11).
- O proxy de cada domínio precisa encaminhar `/isacloud_fediverse/` ao Prosody.
- O servidor de reserva usa o mesmo módulo, a mesma configuração e a mesma versão do Prosody. Os IPs de saída dos dois estão em `docs/fediverso-para-admins.md`: mudou um IP, ou o servidor ganhou IPv6, atualizar lá e avisar os admins.
- A política de privacidade precisa explicar o vínculo e o quadro da seção 1 antes do lançamento.

## 8. Erros

O elemento específico vem dentro do `<error>`, no namespace do contrato. O app usa o próprio texto quando reconhece o elemento; o `<text>` do servidor é reserva.

| Condição XMPP | Elemento | Quando | Texto nos apps |
|---|---|---|---|
| `bad-request` | `<invalid-address/>` | Formato errado | "Confira o endereço. Ele é assim: @usuario@instancia.com" |
| `item-not-found` | `<unknown-address/>` | A instância respondeu que não conhece a conta | "Não achamos esse endereço no fediverso." |
| `remote-server-timeout` | `<instance-unreachable/>` | Instância fora do ar, lenta ou recusada pela seção 7.6 | "Não conseguimos falar com essa instância. Tente de novo mais tarde." |
| `feature-not-implemented` | `<unsupported-instance/>` | Sem a API do Mastodon ou sem o escopo `profile` | "Essa instância ainda não é compatível com a busca de amigos." |
| `forbidden` | `<identity-mismatch/>` | Autorizou com outra conta | "Você entrou com outra conta do fediverso. Entre com a conta que digitou e tente de novo." |
| `item-not-found` | `<session-expired/>` | Sessão vencida, usada, desconhecida ou de outra conta | "A conexão demorou demais. Tente de novo." |
| `item-not-found` | `<not-linked/>` | `<settings/>`, `<directory/>`, `<ask/>` ou `<confirm/>` sem vínculo | "Conecte sua conta do fediverso primeiro." |
| `resource-constraint` | `<rate-limit/>` | Tentativas demais | "Muitas tentativas seguidas. Tente de novo daqui a uma hora." |
| `forbidden` | `<supervised/>` | Conta supervisionada | "Esta conta é supervisionada e não pode fazer isso." |

Os mesmos textos valem quando o próprio app fala com a instância (seção 5.1).

Outros erros: "Algo deu errado. Tente de novo em instantes." Volta com `error=access_denied`: "Você não autorizou o acesso. Nada foi alterado."

```xml
<iq type='error' id='f2'>
  <error type='cancel'>
    <item-not-found xmlns='urn:ietf:params:xml:ns:xmpp-stanzas'/>
    <unknown-address xmlns='urn:xmpp:isacloud:fediverse:0'/>
  </error>
</iq>
```

## 9. Tela "Fediverso" (igual nos dois apps)

| Estado | O que mostra |
|---|---|
| **Carregando** | indicador, enquanto lê o vínculo |
| **Não vinculada** | explicação, campo do endereço, opção "me encontrem" desligada, botão "Conectar" |
| **Conectando** | botão desligado e indicador, do `<start/>` até o fim do `<finish/>` |
| **Vinculada** | "Conectado como", opção, "Encontrar amigos" ou "Atualizar lista", data da lista, amigos confirmados (ou o texto de lista vazia), "Desvincular" |
| **Carregando a lista** | a tela vinculada, com "Lendo sua lista…" |

- Fechar o navegador sem autorizar volta ao estado anterior, sem erro.
- Depois do `<finish/>`, mostrar o texto da segunda autorização com "Continuar" e "Agora não". Sem a lista, a conta fica vinculada e o botão é "Encontrar amigos".
- Com lista, a tela procura ao abrir (seções 5.2 e 5.3), sem autorização nova. "Atualizar lista" repete a seção 5.1.
- A opção muda só depois da resposta; em erro, volta ao valor anterior.
- Opção ligada sem lista neste aparelho: mostrar o aviso "Sem lista", porque ninguém será confirmado por ele.
- Para trocar de endereço, a pessoa desvincula e conecta de novo.
- Com mais de uma conta: quem vem das configurações já chega com a conta certa; quem vem dos contatos escolhe entre as contas com a feature.

### Textos oficiais (pt-BR)

| Onde | Texto |
|---|---|
| Título | Fediverso |
| Atalho nos contatos | Encontrar amigos no fediverso |
| Explicação | Conecte sua conta do Mastodon ou de outra rede do fediverso e veja quem você segue, e segue você de volta, que também está por aqui. |
| Campo | Seu endereço no fediverso |
| Exemplo no campo | @usuario@instancia.com |
| Opção | Permitir que meus mútuos do fediverso me encontrem |
| Abaixo da opção | Quem você segue e segue você de volta poderá ver seu endereço {jid} e te mandar um pedido de contato. |
| Opção, com parceiros | Usar também servidores parceiros |
| Abaixo dela | Encontre amigos que têm conta em outros servidores XMPP. Se a opção acima estiver ligada, eles também podem te encontrar. (linha em branco) Para isso, seu endereço do fediverso e {jid} são enviados ao servidor de quem você encontrar por lá. |
| Botão, com parceiros | Ver servidores parceiros |
| Diálogo dos parceiros | Servidores parceiros · Servidores XMPP onde você também pode encontrar amigos. · {domínios, um por linha, em ordem alfabética} · Essa lista pode mudar. (Fechar) |
| Linha, amigo de parceiro | Confirmado por {domínio} |
| Privacidade | A lista de quem você segue fica só neste aparelho. Nosso servidor guarda seu endereço do fediverso e, por até 30 dias, os pedidos de confirmação entre você e quem encontrar. Não publicamos nada no seu perfil. |
| Segunda autorização | Falta só mais um passo! Sua instância vai pedir mais uma autorização, desta vez para o app ler quem você segue. Ela pode pedir o login de novo, e isso é normal. Essa lista não passa pelo nosso servidor. (Continuar · Agora não) |
| Botão | Conectar |
| Vinculada | Conectado como {endereço} |
| Botão | Encontrar amigos |
| Botão, com lista | Atualizar lista |
| Abaixo do botão | Lista lida em {data}. Atualize quando seguir ou deixar de seguir alguém. |
| Carregando | Lendo sua lista… |
| Sem lista | Carregue sua lista neste aparelho para encontrar amigos e ser encontrado. |
| Título da lista | Amigos encontrados |
| Lista vazia | Ninguém confirmado ainda. Seus mútuos aparecem aqui conforme o app deles se conectar, e isso pode levar um tempo. Que tal convidar alguém? |
| Carga falhou | Sua conta está conectada, mas não conseguimos ler sua lista. Tente de novo mais tarde. |
| Lista cortada | Você segue muita gente! Lemos as primeiras {n} contas. |
| Linha | Adicionar · Pedido enviado · Já é seu contato |
| Botão | Desvincular |
| Confirmação | Desvincular {endereço}? Seus mútuos não vão mais te encontrar por aqui. Seus contatos continuam como estão. |

## 10. Casos de teste (iguais nos três lados)

1. Servidor sem a feature → nada de fediverso aparece.
2. Conectar com a opção desligada → vínculo salvo, e a pessoa **não** está no `<directory/>`.
3. A e B se seguem, B está visível e com lista → A encontra B, inclusive com B em outro dos três domínios.
4. A segue B, mas B não segue A → o app de B fica em silêncio, A não vê nada e B não vê nada.
5. B desliga a opção ou desvincula → some do `<directory/>` e dos amigos de A. Religar não traz a confirmação antiga de volta.
6. B bloqueou A no XMPP → B não recebe a pergunta, e A recebe a mesma resposta de sempre.
7. Digitar `@fulana@…` e autorizar como `@outra@…` → `identity-mismatch`, nada salvo. O mesmo na segunda autorização: a lista não é gravada.
8. Recusar na instância → mensagem própria, nada salvo. Fechar o navegador → volta sem erro.
9. A abre uma sessão e manda a `url` para B, que autoriza → o app de B ignora a volta e nada é vinculado a A nem a B.
10. `<finish/>` repetido, ou feito por outra conta → `session-expired`.
11. Voltar da autorização depois de 10 minutos → `session-expired`.
12. Instância com domínio do endereço diferente do host da API → funciona, salva o endereço canônico e informa o `api` certo.
13. WebFinger que declara `subject` de outro domínio sem confirmação de lá → recusado.
14. Endereço que resolve para `127.0.0.1`, rede interna ou redireciona para ela → `instance-unreachable`, sem conexão.
15. Conta que esconde a lista de seguidos → a carga funciona, porque o token é da própria dona.
16. Conta supervisionada → não vê a tela; um pedido feito à mão recebe `supervised`; não está no `<directory/>`.
17. Adicionar um encontrado → chega como pedido de contato comum; a linha vira "Pedido enviado".
18. B está desconectada quando A pergunta → a confirmação sai quando o app de B conectar, e A recebe o aviso.
19. Conta XMPP apagada → somem o vínculo, o índice, as perguntas e as confirmações.
20. Nenhum token, endereço ou lista aparece nos logs do servidor e dos apps. O domínio da instância pode aparecer no log dos apps (seção abaixo).
21. **Confirmação forjada:** B confirma um endereço que não perguntou → nada acontece.
22. B passa a seguir A e atualiza a lista → o app confirma a pergunta que estava aberta.
23. **O servidor não vê a lista:** o escopo pedido por ele é só `profile`, e nenhuma chamada dele vai a `/following`. Instância que só oferece `read:accounts` → `unsupported-instance`.
24. O vetor da seção 5.2 dá o mesmo código nos três lados.
25. Dois aparelhos da B, só um com lista → esse confirma, e o outro não faz nada.
26. `<changed/>` vindo de outro JID → ignorado.
27. `<ask/>` para endereço inexistente, escondido, bloqueado ou válido → respostas idênticas.

## 11. O que ainda precisa ser conferido

- **Conferido em 22/12/2026:** o escopo `profile` existe no Mastodon a partir da 4.3 (documentação) e no GoToSocial 0.22.3 (código), onde `verify_credentials` aceita `profile` e `/following` exige `read:accounts`. Mastodon anterior à 4.3 fica em `unsupported-instance`. O **snac** repete o escopo pedido, mas não o aplica. O **Sharkey** (branch `develop`) ignora `profile` e cria um app sem permissões, então `verify_credentials` deve ser negado e a pessoa recebe `unsupported-instance`.
- **A testar em instâncias reais:** o caso 15, o `redirect_uri` com esquema próprio, o campo `scope` do token e a compatibilidade com Akkoma/Pleroma, Pixelfed e Friendica. O Misskey usa outra API e deve cair em `unsupported-instance`.
- **Tamanho do `<directory/>`:** cerca de 43 bytes por pessoa visível. Até 5.000 pessoas cabe numa resposta; antes disso, definir paginação.
- **Resolvido, no Prosody 13:** a conexão é fixada no IP conferido com um resolvedor próprio sobre `net.connect`, sem alterar o núcleo e sem `net.http`.
- **Primeira instância real de teste:** `transverso.org` (GoToSocial, sem metadata OAuth, portanto sem PKCE).

### Ordem e teste com contas reais (decidido em 22/12/2026)

1. Servidor, depois **Android**, depois iOS. As pessoas que usam snac, Sharkey e Mastodon testam pelo app Android.
2. As contas de teste da operadora ficam em `isacloud.im`, `xmpp.social.br` e `im.isacloud.cc`. O `guest.isacloud.cc` **não** é usado.
3. Para isso, o `im.isacloud.cc` também recebe o módulo e entra em `isacloud_fediverse_hosts`, na mesma lista em todos os hosts. É a exceção à regra dos domínios reservados (seção 7.7).

## 12. Fora do escopo

Endereço no perfil (vCard4), atualização automática da lista, push para acordar o app de quem vai confirmar, sincronizar a lista entre aparelhos, aviso de "seu amigo entrou", isaCloud Web (precisa de outra forma de volta do navegador) e suporte à API do Misskey.

## Diagnóstico nos apps

Vai para o log longo do iOS (linhas `isaCloud fediverse:`) e para o log de diagnóstico do Android (categoria `FEDI`). Serve para descobrir bloqueios e orientar admins de instância.

- **Entra:** etapa, começo, duração, motivo da falha, tamanho da lista, número de amigos confirmados e, em cada pedido à instância, método, **domínio**, caminho (sem o id da conta), código HTTP e tempo. Quando a resposta não é um JSON de sucesso, entram também o tipo de conteúdo e os cabeçalhos `Server`, `cf-mitigated` e `Retry-After`, limpos e cortados em 40 caracteres.
- **Fica de fora:** nome de usuário do fediverso, `code`, `state`, token, segredo do aplicativo, corpo das respostas, nomes e endereços de amigos.
- **Também fica de fora:** quantas pessoas bateram com o diretório e quantas perguntas chegaram. Esses números diriam que alguém que não é mútuo está por aqui ou procura a pessoa.

| O que aparece | O que costuma ser | O que pedir ao admin |
|---|---|---|
| 403 ou 503 com tipo `text/html`, ou `cf-mitigated=challenge` | Desafio de navegador ou firewall | Liberar os caminhos da API para `isaCloud-` |
| 200 com tipo `text/html` | Página de desafio no lugar da API | O mesmo |
| 301 ou 302 | Redirecionamento na API | Responder a API direto no host, sem redirecionar |
| 404 em `/api/v1/apps` | Software sem API do Mastodon, ou proxy sem o caminho | Conferir o software e o proxy |
| 429, com ou sem `retry-after` | Limite de requisições | Nada; tentar mais tarde |
| Sem resposta útil | DNS, certificado, tempo esgotado ou IP bloqueado | Conferir certificado e firewall |

**Bloqueio ao servidor:** o log do app mostra só os pedidos que o app faz. Um bloqueio ao IP do servidor aparece no app apenas como o motivo (`instance-unreachable`, por exemplo). O detalhe fica no log do Prosody, em `warn`, na linha `instância precisa de atenção`, com domínio, etapa e código, sem usuário nem conta. A tabela acima vale para os dois.
