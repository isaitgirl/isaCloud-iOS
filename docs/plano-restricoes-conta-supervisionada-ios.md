# Plano — restrições da conta supervisionada no iOS

Data: **11/12/2026**. Branch: `feature/restricoes-conta-supervisionada` (a partir da `isaCloud`).
Base: `docs/guia-restricoes-conta-supervisionada-ios.md` (regras e textos exatos),
`docs/analise-conta-supervisionada-unica.md` e `docs/decisoes-supervisao.md` (Android),
`docs/contrato-circulos.md` §13 (caso 19).

Nada muda no servidor. Nada novo é lido do disco#info (não subir `ISACLOUD_DISCO_GENERATION`).

## 0. Peça central: saber se uma conta é supervisionada

Hoje o iOS só sabe pelo cache dos círculos (`IsaCloudCircle.selfGuardian`, `CirclesView.swift:103`),
que chega depois do primeiro sync. O Android grava um marcador local na criação. Fazemos igual:

- **Marcador local:** coluna nova `isacloud_supervised BOOL DEFAULT false` na tabela `account`
  (migração em `DataLayerMigrations.m`, no padrão da `isacloud_muc_light_gap_start`, `:1362`).
  - Gravada `true` no cadastro pelo link com `isacloud-supervised=1` (`RegisterAccount.swift`,
    dicionário passado a `addAccount(with:)`).
  - **Autocorreção:** quando o cache dos círculos disser que a própria conta é supervisionada e o
    marcador estiver falso, gravar `true` (cobre link sem o parâmetro). **Depois de cada leitura
    bem-sucedida dos círculos, o marcador segue o servidor:** liga se o cache diz supervisionada,
    desliga se não diz (a responsável tirou a supervisão), para a conta voltar ao normal, inclusive
    "Apagar conta no servidor". Servidor sem a feature não mexe no marcador. Sozinho, o marcador só
    vale até a primeira leitura (logo depois do cadastro, ou sem conexão).
    Exceção: as restrições 2–6 e o caso 19 seguem o **cache** quando ele existe (ver abaixo).
- **Helper único** (Swift, `@objc` para as telas em Objective-C), num arquivo novo
  `Monal/Classes/IsaCloudSupervision.swift`:
  - `isSupervised(accountID:) -> Bool` — marcador **ou** cache (`isaCloudCircles(forAccount:)` do
    `DataLayer`, procurando o próprio JID com `supervised`). Funciona com conta desativada.
  - `hasSupervisedAccount() -> Bool` — alguma conta da lista do `DataLayer` (habilitada ou não).
  - `allEnabledSupervised() -> Bool` — há conta habilitada e todas são supervisionadas (telas que
    não escolhem conta).
  - `accountCount() -> Int` — todas as contas da lista (desativadas contam).
  - `canAddAccount(supervised: Bool) -> String?` — `nil` se pode; senão o texto da recusa
    (regra A: supervisionada com conta existente; regra B: qualquer conta com supervisionada
    presente).
  - `syncSupervisionMarker(accountID:serverSupportsSupervision:)` — a autocorreção, que agora segue
    o servidor nos dois sentidos (liga e desliga; ver a revisão de 11/12/2026). A decisão está em
    `IsaCloudSupervisionRules.markerChange` (função pura, com testes).
  - Notificação: depois de `kMonalIsaCloudCirclesUpdated`, quem esconde coisas relê o helper.
- **Restrições de recurso (2–6, caso 19)** usam `isSupervised(accountID:)` da **conta da conversa**
  ou da tela. Enquanto nada se sabe, a conta é livre (só pisca; o servidor trava o que importa).

## 1. Restrição 1 — conta supervisionada única (regras A e B)

**Armadilha:** em `RegisterAccount.swift` o cadastro no servidor acontece **antes** do
`addAccount(with:)` (`:242`). A recusa precisa vir **antes de registrar**, senão fica uma conta
órfã no servidor. A barreira no `DataLayer` é só a última defesa.

- **Regra A (entrar):**
  - `MonalAppDelegate.m:681–743` (link `xmpp:…?register;…;isacloud-supervised=1`): se
    `canAddAccount(supervised:YES)` recusar, alerta com o texto e não abre o cadastro.
  - `RegisterAccount.swift`: no início (`onAppear`/`init`) e de novo antes de enviar o cadastro, a
    mesma checagem quando `isaCloudSupervised`; mostra o alerta e não registra.
- **Regra B (permanecer):** com `hasSupervisedAccount()`:
  - Configurações → linha "Add Account" (`MLSettingsTableViewController.m:254`): **esconder**
    (ajustar a contagem de linhas da seção).
  - Link `xmpp:` de cadastro sem o parâmetro (`MonalAppDelegate.m`), `OneClickRegistration.swift`,
    `WelcomeLogIn.swift` e a criação avançada do `XMPPEdit.m:391` (conta nova, `accountID` nil):
    recusar com o texto da regra B antes de qualquer conexão.
- **Barreira no funil:** `DataLayer addAccountWithDictionary` (`DataLayer.m:497`) devolve `nil`
  quando a nova conta violaria a invariante (a chave do marcador no dicionário diz se é
  supervisionada). Os chamadores já tratam `nil`; trocar a mensagem de "Account already configured"
  pela recusa quando o motivo for a supervisão (o helper diz).
- **Backup:** o iOS não tem restauração de backup de conta. Nada a fazer.
- **Excluir conta** (`XMPPEdit.m`, linhas `SettingsRemoveAccountRow`/`SettingsDeleteAccountRow`):
  - Conta supervisionada: **sem** "Delete Account on Server" (o servidor recusa o `<remove/>`).
  - "Remove Account from this Device": escondida enquanto a conta está **online**; aparece quando
    não está (conta que não conecta não pode ficar presa). A confirmação usa o texto do guia
    ("Remover esta conta libera o aparelho…").

## 2. Restrição 2 — lembrete de segurança

- Coluna `isacloud_safety_tips_seen BOOL DEFAULT false` na tabela `account` (por conta; conta
  adicionada de novo é linha nova, então o lembrete volta). **Não** usar `@defaultsDB` (C18).
- Mostrar o alerta "Antes de conversar" (só botão "Entendi") quando a lista de conversas aparece
  (`ActiveChatsViewController`) ou quando chega `kMonalIsaCloudCirclesUpdated`, para cada conta
  supervisionada habilitada que ainda não viu; ao tocar "Entendi", gravar `true`. Um alerta por vez.
- "Dicas de segurança": linha/botão dentro do cartão rosa do `XMPPEdit.m:803`, que reabre o mesmo
  texto (sem gravar nada).

## 3. Restrições 3, 4 e 6 — menu de anexos

`ChatInputBar.swift` (`:162` GIF, `:167` Location, `:180` Create conference): o `ChatInputBar`
recebe um `isSupervised` (calculado no `ChatView` pela conta do contato e recalculado em
`kMonalIsaCloudCirclesUpdated`) e não mostra os três itens.

- GIF, defesa extra: `GifPickerView` não abre para conta supervisionada; o "With GIF" do
  `Stickers.swift:364` some (a galeria precisa saber a conta da conversa; se não souber, usar
  `allEnabledSupervised()`). Figurinhas locais continuam.
- GIF nas Configurações (`GeneralSettings.swift`, provedor e chave): esconder só com
  `allEnabledSupervised()`.
- Localização, defesa extra: `ChatView.sendLocation` (`:1398`) e `chatViewController.m:1468/1644`
  (tela antiga) não enviam para conta supervisionada.
- Conferência, defesa extra: `ChatView.createConferenceFromInputBar` (`:1144`) não roda.
- Receber localização e chamadas de voz/vídeo continuam.

## 4. Restrição 5 — sem prévia de links

- `ChatView.swift:2047`: `.linkPreviewsEnabled(showURLPreview && !isSupervised)`.
- `chatViewController.m:2224`, `MLContactCell.m:343`, `MLNotificationManager.m:1033`: mesma regra
  pela conta da mensagem.
- **Conferir no fork do ExyteChat** que, com `linkPreviewsEnabled(false)`, nenhuma requisição sai
  (nem ao site, nem a oEmbed de YouTube/Vimeo) — inclusive cache/prefetch. Se sair, relatar (não
  mexer no fork sem combinar: ele tem fluxo de PR próprio).
- Recalcular ao chegar `kMonalIsaCloudCirclesUpdated`.

## 5. Caso 19 do contrato — o que falta no iOS

- Popover "+" da lista de contatos (`ContactsView.swift:701–710`): com `allEnabledSupervised()`,
  esconder "Add New Contact", "Invite to isaCloud", "Add via QR code", "Create contact group" e
  "List channels". Se todos sumirem, esconder o botão "+".
- Link `xmpp:` de adicionar contato (`ActiveChatsViewController.m:1515`, `showAddContactWithJid`):
  com a conta pré-escolhida supervisionada, ou sem conta e `allEnabledSupervised()`, não abrir;
  alerta "Esta conta é supervisionada e não pode fazer isso.".
- Convite na sala (`MemberList.swift:~262–275`, "Add members to group"/"Invite participants to
  channel"): esconder quando a conta da sala é supervisionada.
- Circles (`CirclesView.swift`): já esconde criar círculo e convites; nada a fazer além do texto.
- As abas/listas já existentes não mudam (só os caminhos de criar/entrar).

## 6. Textos (inglês no `NSLocalizedString`, pt-BR em `isaCloud/localization/pt-BR.lproj/Localizable.strings`)

| Inglês (chave) | pt-BR |
|---|---|
| Supervised account (under 16) | Conta supervisionada (menores de 16 anos) |
| Before you chat | Antes de conversar |
| Only talk to people you know. Don't send your address, your school, passwords or photos you wouldn't show your family. If someone makes you uncomfortable, tell the person responsible for your account. | Converse só com quem você conhece. Não mande seu endereço, sua escola, senhas ou fotos que você não mostraria para a sua família. Se alguém te deixar desconfortável, conte para quem é responsável pela sua conta. |
| Understood | Entendi |
| Safety tips | Dicas de segurança |
| This device already has an account. The supervised account has to be the only one on the device — delete the other account or use another device. | Este aparelho já tem uma conta. A conta supervisionada precisa ser a única do aparelho — apague a outra conta ou use outro aparelho. |
| This device has a supervised account and does not accept other accounts. | Este aparelho tem uma conta supervisionada e não aceita outras contas. |
| Removing this account frees the device for other accounts. The messages and keys of this account are deleted. | Remover esta conta libera o aparelho para outras contas. As mensagens e as chaves desta conta são apagadas. |
| This account is supervised and cannot do this. | Esta conta é supervisionada e não pode fazer isso. (conferir se já existe) |

- Trocar o toggle `"Supervised account (for children)"` (`CirclesView.swift:1081`) pela chave nova
  e remover a tradução antiga. Nenhum "children"/"criança" novo em código ou tradução.
- Se a tradução do Weblate tiver a chave inglesa, o override do isaCloud vence (ver
  `docs/traducoes.md`).

## 7. Changelogs

- `CHANGELOG.md` (técnico) e `CHANGELOG-USERS.md` (tom simpático, um emoji por item, sem jargão),
  na seção da próxima versão; regenerar o JSON de Novidades como o processo já faz.

## 8. Testes e pronto quando

- Unitário (`-only-testing:MonalXMPPUnitTests`): a lógica de `canAddAccount` com as combinações
  (vazio + supervisionada; livre + supervisionada; supervisionada + qualquer; desativada conta).
  Se o helper depender do `DataLayer`, separar a decisão numa função pura testável.
- Build nos dois simuladores (iOS 18.6 e 27).
- No simulador (validação visual pela revisora): conta livre sem mudança; menu de anexos e popover
  normais; textos novos em pt-BR.
- No `.dev` do iPhone: conta supervisionada de teste criada pelo link (app vazio), lembrete, menu
  de anexos sem GIF/Localização/Conferência, link do YouTube sem cartão, popover sem itens,
  "Add Account" sumido, convite supervisionado com "menores de 16 anos".

## Fora do escopo

- Restauração de backup (não existe no iOS).
- Bloquear a remoção da conta supervisionada (furo aceito, com confirmação).
- Mudanças no fork do ExyteChat (só se a conferência da §4 achar requisição).

## Revisão da implementação (11/12/2026)

- **Marcador segue o servidor (11/12/2026, depois da primeira versão):** a autocorreção só ligava o marcador e nunca o desligava, então, quando a responsável tirava a supervisão, a conta continuava fechada (sem "Apagar conta no servidor", com as demais restrições). Agora `syncSupervisionMarker(accountID:serverSupportsSupervision:)` roda depois de cada leitura bem-sucedida dos círculos (e não no caminho de erro): liga ou desliga o marcador conforme o cache, só grava quando o valor muda, e não mexe nada se o servidor não tem a feature (um servidor que perdeu a feature por um tempo não pode abrir o aparelho). A decisão é `IsaCloudSupervisionRules.markerChange`, com testes unitários.

- **Linhas de excluir conta (`XMPPEdit.m`):** as linhas exibidas ficam guardadas (`isaCloudEditRowsShown`) quando a tabela conta as linhas; célula e toque leem essa lista com checagem de índice. Recalcular no toque derrubaria o app se a conta conectasse com a tela aberta.
- **`ChatView`:** o estado supervisionado nasce no `init`, para nenhuma prévia de link começar antes do `onAppear`.
- **Link de adicionar contato:** contato que já está no roster abre a conversa; só o cadastro de contato novo é recusado.
- **Lista de conversas e notificações:** continuam com "🔗 A Link" (só texto, sem rede); a checagem por célula foi retirada.
- **Aceito:** login de uma conta supervisionada já existente num aparelho com conta livre passa (o app só sabe depois do primeiro sync; daí em diante a regra B fecha o aparelho). "With GIF" das figurinhas usa `allEnabledSupervised()`.
