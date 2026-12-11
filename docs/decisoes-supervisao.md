# Conta supervisionada no isaCloud Android: decisões e plano

Implementação da **conta supervisionada** (crianças) no Android, extensão da seção 13 do
contrato dos círculos (`isaCloud-iOS/docs/contrato-circulos.md`) e do guia
`isaCloud-iOS/docs/guia-supervisao-android.md` (versão de 05/12/2026, "o que a implementação
do iOS ensinou").

- **Contrato manda:** em qualquer dúvida, a seção 13 do contrato vence este documento.
- **Referência de comportamento:** iOS (PR 115, `Monal/Classes/CirclesView.swift` e `xmpp.m`).
- **Servidor:** `mod_isacloud_supervision` em `isacloud-custom-plugins`, já em produção na
  srv-01. Nada muda no servidor por causa do app.
- **Saída junto com o iOS**, como nos círculos: os casos 17 a 24 são combinados entre os dois.

## 1. Escopo

- A conta só nasce supervisionada pelo **convite por link** do círculo, criado pela **dona**.
- O servidor faz a trava; o app só mostra o estado, esconde o que não vale e traduz os erros.
- Fora do escopo: transformar conta existente (decidido que não), saber qual é o círculo de
  origem e controlar links abertos fora do app (Galene, sites).

## 2. Decisões de comportamento

### 2.1 Descoberta

Feature `urn:xmpp:isacloud:circle:0#supervision` no disco#info do domínio da conta, lida por
`CircleManager.isSupervisionSupported()`. Sem ela, **nada** de supervisão aparece (nem no
convite, nem nos membros, nem a linha da conta).

**Retomada de sessão (o cuidado novo do guia):** no Android o disco#info do servidor **não é
persistido**. O `DiscoManager` guarda só em memória, por conexão, e a cada bind faz
`clear()` e `infoOrCache(domínio, hash de caps)` (`XmppConnection.sendPostBindInitialization`),
caindo no cache SQLite `caps_cache`, **indexado pelo hash de caps anunciado pelo servidor**.
Como o hash muda quando o servidor ganha a feature, o cache erra e a consulta é refeita —
por isso a "geração" do iOS **não** é necessária aqui. Pendências:
- testar com uma conta que já tinha sessão salva antes de instalar a versão nova;
- uma sessão retomada no mesmo processo mantém a lista em memória; se o servidor ganhar a
  feature com o app conectado por dias, só um rebind completo atualiza. Se isso aparecer no
  teste, a saída é um "probe" de disco uma vez por versão do app, nunca a geração do iOS.

### 2.2 Convite (só dona)

- A opção **"Conta supervisionada (para crianças)"** (desligada por padrão) aparece **antes**
  de gerar o link: a tela mostra o switch, a explicação e o botão **"Criar convite"**; só ao
  tocar o app chama `#invite` com `supervised=true`. Para admin e membro o fluxo continua
  como hoje (gera ao abrir).
- A tela de convite recebe `canSupervise` do `CircleDetailsActivity` (que já conhece o papel),
  em vez de reler o cache; o estado sobrevive à rotação.
- O campo vai **como string `"true"`**, só quando ligado. `Data` converte `Boolean` em
  `"1"/"0"`, o que não é o que o contrato manda.

### 2.3 Leitura e cache

- Atributos `supervised` e `guardian` no `Member`; `guardian` só vem no próprio membro.
- **Sem migração de banco:** `members` é JSON opaco na tabela `circles`; os campos entram no
  `CircleMemberJson` e o GSON tolera linhas antigas (DB continua na versão 3).
- `CircleManager.isSelfSupervised()` e `selfGuardian()` derivam do cache (vale offline e
  depois de retomada). Enquanto o cache não chegou, o app age como não supervisionado; o
  servidor continua travando tudo, então é só um piscar visual.

### 2.4 Membros do círculo

- Selo **"Supervisionada"** para todos do círculo, pílula discreta no mesmo estilo das
  etiquetas.
- Para membro supervisionado, esconder **"Tornar administrador"**, **"Remover administrador"**
  e **"Transferir o círculo"**.
- Para a dona, num membro supervisionado: **"Tirar supervisão"** (confirmação: "A conta de
  {nome} vai poder conversar com qualquer pessoa. Continuar?") e **"Passar supervisão"**
  (lista de candidatos = membros **não supervisionados**, exceto a própria dona; sem
  candidato, a ação não aparece).
- Comandos novos no `CircleManager`: `unsupervise(jid)` e `transferSupervision(jid, guardian)`,
  pelo mesmo `command()/form()` (refresh automático no sucesso).

### 2.5 A própria conta supervisionada

- Banner **só na tela da conta** (`EditAccountActivity`) — decisão de 07/12/2026: a lista de
  Círculos não mostra mais a linha. Visual do iOS: fundo rosa claro com borda, selo circular rosa
  com cadeado branco, título "Conta supervisionada" em negrito e "Responsável: {nome}" embaixo
  (nome do roster, caindo no JID); sem `guardian` no cache, só o título.
- **Esconder:** adicionar contato, adicionar via QR, convidar para o isaCloud, criar grupo,
  criar canal, entrar em canal, descobrir/buscar canais, criar círculo (inclusive no estado
  vazio), a seção de convites do círculo (link e conta existente), convidar para sala (detalhes
  da sala, menu da conversa e menu de participante) e apagar conta — **exceto** quando a conta
  **não está online** (ver o bullet seguinte).
- **Conta que não conecta (decisão de 07/12/2026):** quando a conta **não está online** (por
  exemplo, foi removida do servidor e nunca mais conecta), a tela da conta mostra **"Excluir
  conta"** e a remoção é **só local** — o checkbox "remover do servidor" fica oculto no
  diálogo, porque sem conexão não há como falar com o servidor. Vale inclusive para conta
  supervisionada, senão ela ficaria presa no aparelho para sempre. Enquanto a conta estiver
  **online**, a regra de esconder continua valendo (conta supervisionada conectada não tem
  "Excluir conta").
- **Manter:** conversar, arquivos, ligações com quem é do círculo, trocar a senha e sair de
  círculos (o servidor recusa o de origem e o app mostra o texto).
- **Esconder também (decisão de 11/12/2026):** GIF (menu de anexos e atalho da galeria de
  figurinhas), envio de localização, criar conferência e pré-visualização de links (sem nenhuma
  requisição para o site ou para o oEmbed), sempre por conta da conversa. O lembrete de segurança
  online aparece uma vez por conta e fica em "Dicas de segurança" no banner. Detalhe em
  `docs/correcoes-conta-supervisionada.md`.
- **Conta supervisionada única (decisão de 11/12/2026):** a conta supervisionada só é criada em um
  app sem nenhuma outra conta e, com ela, o app não oferece "Adicionar conta" (nem por link ou
  restauração de backup). O app passa a ter uma conta só, e ela é supervisionada. Detalhe e
  decisões em `docs/analise-conta-supervisionada-unica.md`.
- **Várias contas no aparelho:** as entradas que **escolhem conta** (tela da conta, detalhes da
  sala, convite de círculo) seguem a conta da própria tela. As que **não escolhem** (popover
  "+", convite do menu, descoberta de canais) só somem quando **todas** as contas habilitadas
  são supervisionadas (`CircleManager.allSupervised`), para não esconder ação válida de uma
  conta livre. O `AccountPickerDialog.EasyInvite` nunca oferece conta supervisionada. Desde
  11/12/2026 o app não deixa mais chegar nesse estado (conta supervisionada única); a regra
  `allSupervised` continua valendo para instalações que já estavam com mais de uma conta.
- A aba "Canais" da lista de contatos **não** é mexida: some só o caminho de entrar/descobrir,
  para não quebrar o pager e a lista de canais já existentes.

### 2.6 Erros

- `CircleErrorText` ganha os elementos `supervised`, `not-guardian`, `not-supervised`,
  `guardian-not-in-circle`, `guardian-supervised`, `same-guardian`, sempre preferindo o
  `<text>` do servidor.
- **Ordem:** os elementos específicos são lidos por `CircleError.read` **antes** do fallback
  genérico de `forbidden`; é exatamente o que o iOS precisou corrigir e o Android já faz
  assim. Regra extra do contrato: `supervised` com condição `conflict` usa "Antes, tire a
  supervisão ou passe-a para outra pessoa"; com `forbidden` e sem `<text>`, "Esta conta é
  supervisionada e não pode fazer isso."
- **Mensagem recusada** (`policy-violation` + `<supervised/>`): o `MessageParser` marca a
  mensagem como falha com um sentinela (mesmo padrão de `ERROR_MESSAGE_CANCELLED`), e o texto
  "Esta conta só conversa com as pessoas dos seus círculos." aparece **embaixo do balão**
  (`MessageAdapter.getAdditionalStatusInfo`) **e** no diálogo "Mostrar erro" — onde fica mais
  visível.
- **Entrada em sala recusada:** `MultiUserChatManager.handleErrorPresence` reconhece o
  `<supervised/>` e usa um erro próprio de `MucOptions`, com o mesmo texto no snackbar da
  conversa. Sem isso hoje cai em `UNKNOWN`.

## 3. Mapa de código

| Área | Arquivo | Ponto |
|---|---|---|
| Feature | `xml/Namespace.java` | constante ao lado de `ISACLOUD_CIRCLE` |
| Manager | `xmpp/manager/CircleManager.java` | `isSupervisionSupported`, `isSelfSupervised`, `selfGuardian`, `invite(…, supervised)`, `unsupervise`, `transferSupervision` |
| Modelo | `model/circle/Member.java` | `supervised`/`guardian` |
| Cache | `persistance/IsacloudDatabase.java` | `CircleMemberJson`, gravação e leitura dos membros |
| Convite | `ui/circles/CircleInviteActivity.java` + `activity_circle_invite.xml` | pré-etapa da dona e botão "Criar convite" |
| Membros | `ui/circles/CircleDetailsActivity.java` + `item_circle_member.xml` | selo, ações, seção de convites, linha da conta |
| Círculos | `ui/circles/CirclesActivity.java` | `canCreate()` (o banner da supervisão fica só na tela da conta) |
| Erros de comando | `model/circle/CircleError.java`, `ui/circles/CircleErrorText.java` | elementos e textos |
| Popover | `ui/adapter/StartConversationActionAdapter.java`, `ui/StartConversationActivity.java` | filtro dos itens |
| Convite de conta | `ui/AccountMenuSheet.java`, `ui/widget/AccountPickerDialog.java` | caminho do `EasyOnboardingInviteActivity` |
| Conta | `ui/EditAccountActivity.java` | linha fixa e "Apagar conta" |
| Sala | `ui/ConferenceDetailsActivity.java`, `ui/ConversationFragment.java`, `ui/MucDetailsContextMenuHelper.java` | "Convidar" escondido |
| Mensagem | `parser/MessageParser.java`, `ui/adapter/MessageAdapter.java`, `ui/ConversationFragment.java` | sentinela e textos |
| MUC | `xmpp/manager/MultiUserChatManager.java`, `entities/MucOptions.java` | erro de entrada supervisionada |

## 4. Textos (en + pt-BR)

Seguem o padrão do Conversations: inglês em `values/strings_circles.xml`, pt-BR em
`values-pt-rBR/strings_circles.xml`.

| Chave | Inglês | pt-BR |
|---|---|---|
| opção | Supervised account (for children) | Conta supervisionada (para crianças) |
| explicação | This person will only talk to the people in your circles. You will be responsible for the account. | Esta pessoa só vai conversar com quem está nos seus círculos. Você será a responsável pela conta. |
| selo | Supervised | Supervisionada |
| linha | Supervised account, responsible: %1$s | Conta supervisionada, responsável: %1$s |
| linha sem nome | Supervised account | Conta supervisionada |
| botão | Create invite | Criar convite |
| ação | Remove supervision | Tirar supervisão |
| confirmação | %1$s's account will be able to talk to anyone. Continue? | A conta de %1$s vai poder conversar com qualquer pessoa. Continuar? |
| ação | Transfer supervision | Passar supervisão |
| erro de conversa | This account only talks to the people in its circles. | Esta conta só conversa com as pessoas dos seus círculos. |
| erro sem text (forbidden) | This account is supervised and cannot do this. | Esta conta é supervisionada e não pode fazer isso. |
| conflict | Remove the supervision or transfer it first. | Antes, tire a supervisão ou passe-a para outra pessoa. |
| not-guardian | Only the current guardian can do this. | Só a responsável atual pode fazer isso. |
| not-supervised | This account is not supervised. | Essa conta não é supervisionada. |
| guardian-not-in-circle | The new guardian has to be in the origin circle. | A nova responsável tem de estar no círculo de origem. |
| guardian-supervised | A supervised account cannot be a guardian. | Esta conta é supervisionada e não pode ser responsável. |
| same-guardian | This person is already the guardian. | Essa pessoa já é a responsável. |

## 5. Armadilhas (lições dos círculos e do iOS)

- **`Data` converte `Boolean` em `"1"/"0"`.** Para `supervised` usar `String "true"`.
- **Elemento vindo do parser é imutável**: `setAttribute` só em objetos novos (restauração do
  banco). Nunca mutar o `Member` lido da rede.
- **A tela de convite gera o link ao abrir.** A pré-etapa da dona precisa acontecer antes do
  `#invite`, inclusive depois de rotação e de retomada da tela.
- **Estado derivado do cache**: enquanto a leitura não volta, `isSelfSupervised()` é falso.
  Não mostrar/ esconder com animação; só atualizar quando o cache chegar.
- **`Condition` é uma lista fechada** e não tem `policy-violation`; para achar `<supervised/>`
  procurar o filho no namespace do círculo (mesma técnica do `CircleError.read`).
- **Não mexer nas abas** de Contatos/Grupos/Canais ao esconder itens do popover.

## 6. Testes e pronto quando

- Unitários: parse de `supervised`/`guardian` (`CircleParsingTest`) e round-trip do cache
  (`IsacloudDatabaseMigrationTest`) — verdes.
- Roteiro 17 a 24 do contrato, com contas de `isacloud.im` e uma conta supervisionada criada
  pelo link (tirar a supervisão e apagar a conta de teste no fim).
- Casos extras: app reaberto offline (linha vem do cache), retomada de sessão e conta
  supervisionada saindo de um círculo que não é o de origem (conversas passam a falhar com o
  texto certo).
- Strings en/pt-BR, `docs/CHANGELOG.md`, `docs/CHANGELOG-users.md` (um item com emoji) e o
  `changelog_users.json` regenerado.
- `.dev` instalado no emulador e no isaFashionPhone2, dados preservados.

## 7. Validação feita (emulador, 05/12/2026)

- Convite supervisionado criado pela dona (`poli@isacloud.im`, círculo Família) com o switch
  ligado: o servidor aceitou `supervised=true` e devolveu link/QR.
- Conta de teste registrada **pelo próprio link** (`xmpp:…?register;preauth=…` → cadastro com
  preauth no app), entrou no círculo automaticamente.
- Na conta supervisionada: linha "Conta supervisionada, responsável: poli"; sem "criar
  círculo"; detalhes do círculo sem a seção de convites; selo "Supervisionada" na lista de
  membros; papel "Membro".
- Na conta da dona: menu do membro supervisionado com "Tirar supervisão", "Passar supervisão"
  e "Remover do círculo" (sem promoção/transferência do círculo).
- "Tirar supervisão" com a confirmação oficial: badge e linha sumiram, "criar círculo" voltou.
- Conta de teste apagada pelo app, inclusive do servidor (`<remove/>`), ao fim.

Pendente de teste manual no isaFashionPhone2: mensagem recusada para fora dos círculos
(texto embaixo do balão) e entrada em sala recusada — dependem de uma conta supervisionada
ativa; o caminho de código é o do contrato §13.5.

## 8. Link de troca de senha (06/12/2026)

Complemento do §13.4 do contrato (`#reset-password`, caso 25) e do
`isaCloud-iOS/docs/guia-link-senha-supervisao-android.md`. O servidor já está em produção com o
`mod_password_reset`; não há mudança no servidor nem no cadastro.

- **Cadastro:** não muda. A senha auto-gerada do Android continua (o PARS exige uma senha); o
  link é o caminho de recuperação quando ninguém sabe a senha, para entrar em outro aparelho e
  para retomar o controle. Não escondemos o campo da senha.
- **Comando:** `urn:xmpp:isacloud:circle:0#reset-password`, campo `jid` (bare), resposta com
  `reset-url` e `expire` (ISO 8601, hoje 24 h). Mesmo `command()/form()` do `CircleManager`.
- **Quem vê a ação:** dona do círculo, em membro supervisionado, nunca nela mesma, só com a
  feature `#supervision`. O app não sabe quem é a responsável atual; se a dona não for, o
  servidor devolve `not-guardian` e o app mostra o `<text>`.
- **Tela:** **Activity** (decisão de 06/12/2026), não folha/diálogo — mesmo visual e fluxo do
  convite por link (`CircleInviteActivity`), com voltar na toolbar, para reaproveitar layout,
  QR, compartilhar e copiar. Se um dia virar folha, o botão de sair passa a ser "Fechar"
  (o link já foi gerado).
- **Conteúdo:** título "Troca de senha de {nome}", QR do `reset-url`, "Compartilhar link" e
  "Copiar link", validade com **data e hora** (o link dura horas, não dias), a explicação
  "Abra este link em qualquer aparelho para escolher a senha nova." e o aviso "Ao trocar a
  senha, a conta sai de todos os aparelhos.".
- **Ciclo de vida:** cada abertura gera um link novo (o servidor mantém os anteriores válidos
  até uso/expiração); não há cancelamento. Na rotação, guardamos o link já gerado no estado
  para não criar outro sem necessidade.
- **Erros:** sempre o `<text>` do servidor primeiro. `not-guardian`, `not-supervised` e
  `supervised` já são lidos pelo `CircleErrorText`; o `forbidden` genérico continua por último.
  `service-unavailable` (domínio sem o módulo) ganha um texto próprio **só nessa tela** —
  "A troca de senha por link não está disponível neste servidor." — porque o erro genérico
  cairia no nome da condição ("service-unavailable").
- **Do lado da conta supervisionada:** nada a implementar; após a troca ela perde a sessão e
  mostra erro de autenticação, e a senha nova é digitada na tela da conta. Conferir que a
  mensagem de erro de autenticação está clara.
- **Testes:** caso 25 do contrato — dona gera, link abre a página, senha nova vale e a antiga
  não, sessões derrubadas; admin/membro não veem a ação; depois de "Passar supervisão" a
  antiga dona recebe `not-guardian`. Conta de teste removida no fim.
- **Release:** nova seção no `CHANGELOG.md`/`CHANGELOG-users.md` (sugestão 2.21.2-106, ajustada
  na publicação; um item com 🔑).

## 9. Validação do link de senha (emulador, 06/12/2026)

- Conta supervisionada de teste (`ligasenha@isacloud.im`) criada pelo link supervisionado do
  círculo Família (`poli`), entrou supervisionada e com a linha da responsável.
- A dona viu a ação no menu do membro (com "Tirar supervisão" e "Remover do círculo"; sem
  "Passar supervisão" porque não havia candidato — as outras supervisionadas também não
  podem ser responsáveis).
- A tela (Activity) mostrou título, validade com data e hora, QR, link, explicação, aviso,
  "Copiar link" e "Compartilhar convite", no mesmo desenho do convite.
- A senha foi trocada pela página (`POST /password_reset/reset`): a conta perdeu a sessão na
  hora (`CredentialsExpired` e falha de SCRAM) e entrou com a senha nova, confirmando o efeito
  de "sair de todos os aparelhos".
- No fim: supervisão removida e conta de teste apagada pelo app, inclusive do servidor.
- Observação (não é desta feature): depois de "Tirar supervisão", o selo do membro na tela já
  aberta não atualizou sozinho; ao reabrir a tela/aba o estado estava correto. Vale investigar
  o refresh do `CircleDetailsActivity` numa próxima passada.
- Fora do teste: erro `not-guardian` depois de "Passar supervisão" e o `service-unavailable`
  sem o módulo (não dá para provocar no `isacloud.im`); os textos estão cobertos pelo servidor
  e pelo `CircleErrorText.resolveResetPassword`.

## 10. Senha automática no cadastro supervisionado (07/12/2026)

Muda o §8 (que dizia "não escondemos o campo da senha") e alinha o Android ao iOS e à seção
13.8 do contrato, atualizada em 07/12/2026. O servidor agora põe
`;isacloud-supervised=1` no `uri` do convite supervisionado (no `#invite`, no QR e na página),
e o app que faz o cadastro usa esse parâmetro para **gerar a senha sozinho e não mostrar campo
de senha** — nem desativado, para o Android/Autofill não oferecer salvar.

Decisões:

- **Armazenamento (decisão da Isadora em 07/12/2026):** a senha continua no **banco de contas
  do app**, como as demais contas. Não entra keystore/`EncryptedSharedPreferences` específico
  para a supervisionada nesta feature.
- **Parâmetro é só dica de tela:** quem decide a supervisão é o servidor, pelo token. O app
  aplica o comportamento sempre que o parâmetro vier `1` (como o iOS), sem exigir a feature
  `#supervision` no disco (no cadastro ainda não há sessão). Um parâmetro forjado só esconde o
  campo; a responsável sempre pode usar o `#reset-password`.
- **Senha:** 24 caracteres de um alfabeto de 56 sem `I`, `l`, `O`, `0`, `1` (mesmo alfabeto do
  iOS). Sorteia de novo se contiver o nome de usuário escolhido (sem diferenciar maiúsculas),
  porque a política do servidor recusa — o usuário pode vir fixo do link ou ser digitado na
  hora. O gerador atual do `MagicCreateActivity` (12 caracteres, com símbolos) continua valendo
  só para o cadastro comum; o supervisionado usa o novo.
- **Campo fixo no lugar do campo de senha:** linha com cadeado "Senha: ••••••••••" e
  "Criada automaticamente. Quem cuida da conta pode gerar um link para trocá-la.". O valor
  gerado continua no campo escondido (para registrar e para o `accountInfoEdited()` não achar
  que mudou); o `TextInputLayout` fica `GONE`, não `INVISIBLE`/desativado.
- **Nunca revelar depois:** o olho de mostrar senha (`password_toggle`) fica desligado na tela
  da conta supervisionada, inclusive depois do login (o `OPTION_MAGIC_CREATE` hoje o mantém
  ligado). `ChangePasswordActivity` já esconde a senha atual de contas magic create.
- **Como o sinal chega:** `MiniUri.Xmpp` ganha o parâmetro e um `isSupervised()`;
  `SignupUtils.getTokenRegistrationIntent(..., supervised)` leva o extra ao
  `MagicCreateActivity`, que cria a conta com um novo `Account.OPTION_SUPERVISED` (valor 12 no
  bitmask de opções, persistido). A opção é a fonte de verdade na tela (rotação, morte de
  processo e reabertura); o extra cobre o relançamento do Magic Create quando o
  `EditAccountActivity` descarta a conta ao voltar.
- **Caminhos que chegam ao cadastro:** `YuriLauncherActivity` (`xmpp:`), QR em
  `QrCodeProcessingActivity`, colar link/QR e instal referrer em `WelcomeActivity` — todos
  passam por `getTokenRegistrationIntent`; não há app link próprio para a página do convite.
- **O que não muda:** servidor, `#invite` (o `supervised=true` já vai), QR/link (o `uri` já vem
  do servidor) e o cadastro sem o parâmetro.
- **Textos:** inglês em `values/strings.xml` e pt-BR em `values-pt-rBR/strings.xml`, no padrão
  do Conversations.
- **Testes:** caso 26 do contrato (link com o parâmetro → sem campo de senha; sem o parâmetro →
  cadastro comum), senha sorteada de novo se contiver o usuário, os caminhos do link, rotação e
  morte de processo na tela de cadastro, nenhuma tela revelando a senha, e o caso 25 (link de
  troca de senha já implementado) de ponta a ponta.
