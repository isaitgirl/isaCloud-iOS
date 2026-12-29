# Plano de implementação: amigos do fediverso no iOS

- **Contrato (a regra do fio, os textos e os testes):** `docs/contrato-fediverso.md`. Na dúvida, ele manda.
- **Android:** `docs/guia-fediverso-android.md`.

**Estado em 22/12/2026:** servidor em produção (isacloud.im, voz.social.br, xmpp.social.br e im.isacloud.cc) e Android validado com contas reais (GoToSocial e Mastodon). iOS em implementação na branch `feature/amigos-fediverso`.

> **A seção 6 vale mais que as seções 2 a 4 quando houver diferença:** ela traz o que o Android ensinou e as interfaces finais.

## 1. Resumo

IQs novos em `xmpp.m`, um cliente da API da instância, um arquivo local com a lista, a confirmação automática, uma tela SwiftUI e dois atalhos. **Não há** tabela nova, migração, mudança no `Info.plist`, push nem trabalho na extensão de notificação.

## 2. Mapa do código

Nomes conferidos no código em 22/12/2026, na branch `isaCloud`.

| Onde | O que existe | O que muda |
|---|---|---|
| `Monal/Classes/xmpp.m` e `xmpp.h` | `supportsCircles`; `isaCloudCircleCommand:…`, com `finish` na fila principal, checagem de conexão e tradução de erro | `supportsFediverse`, os pedidos e o aviso `<changed/>`, no mesmo molde |
| `Monal/Classes/MLIQProcessor.m` | já grava `serverDiscoFeatures` | nada |
| `Monal/Classes/FediverseView.swift` | — | arquivo novo, com a tela |
| `Monal/Classes/FediverseService.swift` | — | arquivo novo: cliente da instância, lista local e confirmação automática |
| `Monal/Monal.xcodeproj/project.pbxproj` | registra cada arquivo à mão (ver `CirclesView.swift`, 4 entradas) | registrar os dois arquivos novos |
| `Monal/Classes/SwiftuiHelpers.swift` | `SwiftuiInterface`, com `makeBlockedUsersViewFor` | `makeFediverseViewFor` |
| `Monal/Classes/XMPPEdit.m` | seção General com senha, OMEMO e bloqueados | linha "Fediverse" |
| `Monal/Classes/ContactsView.swift` | menu "+" com `addMenuRow` e `navigationDestination` | item "Find friends on the fediverse" |
| `Monal/Classes/IsaCloudSupervision.swift` | `isSupervised(accountID:)` | nada, só usar |
| `isaCloud/localization/pt-BR.lproj/Localizable.strings` | traduções | textos novos |

## 3. Passos

### Passo 1: protocolo (`xmpp.m`)

```objc
//isaCloud fediverse (docs/contrato-fediverso.md). Every completion runs on the main queue; errorText is the text for the user
-(BOOL) supportsFediverse;
-(void) isaCloudFediverseLinkWithCompletion:(void (^)(NSDictionary* _Nullable link, NSString* _Nullable errorText)) completion;
//discoverable nil: the attribute is not sent and the server keeps the saved value
-(void) isaCloudFediverseStart:(NSString*) address discoverable:(NSNumber* _Nullable) discoverable completion:(void (^)(NSDictionary* _Nullable session, NSString* _Nullable errorText)) completion;
-(void) isaCloudFediverseFinish:(NSString*) session code:(NSString*) code completion:(void (^)(NSDictionary* _Nullable link, NSString* _Nullable errorText)) completion;
//salt and the raw hashes (32 bytes each, sorted)
-(void) isaCloudFediverseDirectoryWithCompletion:(void (^)(NSString* _Nullable salt, NSData* _Nullable hashes, NSString* _Nullable errorText)) completion;
-(void) isaCloudFediverseAsk:(NSArray<NSString*>*) addresses completion:(void (^)(NSString* _Nullable errorText)) completion;
-(void) isaCloudFediverseInboxWithCompletion:(void (^)(NSArray<NSString*>* _Nullable questions, NSArray<NSDictionary*>* _Nullable matches, NSString* _Nullable errorText)) completion;
-(void) isaCloudFediverseConfirm:(NSArray<NSString*>*) addresses completion:(void (^)(NSString* _Nullable errorText)) completion;
-(void) isaCloudFediverseSetDiscoverable:(BOOL) discoverable completion:(void (^)(NSDictionary* _Nullable link, NSString* _Nullable errorText)) completion;
-(void) isaCloudFediverseUnlinkWithCompletion:(void (^)(NSDictionary* _Nullable link, NSString* _Nullable errorText)) completion;
```

- São **IQs simples para a própria conta** (`initWithType:` sem `to`), como o `isaCloudRefreshCircles`. Não são comandos ad-hoc.
- Montar sempre com `MLXMLNode`, nunca juntando texto: o endereço vem da pessoa.
- Fazer um método interno único para enviar, checar `accountState >= kStateBound` e traduzir erros. Erro `nil` no handler significa que a conexão caiu.
- `<changed/>`: aceitar só da própria conta (contrato, seção 5.4), antes de a mensagem seguir para o histórico, e avisar o `FediverseService` por notificação interna.
- Função própria de erro, no molde da dos círculos, lendo o filho de `<error>` no namespace `urn:xmpp:isacloud:fediverse:0` e usando a tabela da seção 8 do contrato.
- `DDLog`: só o nome do pedido e do erro. **Nunca** endereço, `session`, `code`, URL, perguntas ou amigos.

### Passo 2: tela (`FediverseView.swift`)

- Recebe a conta (`xmpp`). Estados da seção 9 do contrato num `enum`, para não haver combinações impossíveis.
- `.onAppear`: ler o vínculo. Sem conexão: mostrar o texto do erro e "Tentar de novo".
- Campo com `.keyboardType(.emailAddress)`, `.textInputAutocapitalization(.never)` e `.autocorrectionDisabled()`.
- A opção "me encontrem" começa **desligada** e mostra o JID da conta no texto abaixo dela.
- Opção ligada sem lista neste aparelho: mostrar o texto "Sem lista" do contrato.
- Na tela vinculada, a opção só muda depois da resposta do servidor. Cuidado para o `onChange` não disparar um pedido quando o valor for restaurado após erro.

### Passo 3: autorização

O alvo mínimo é iOS 17, então dá para usar a API do SwiftUI, sem `presentationContextProvider`:

```swift
import AuthenticationServices

@Environment(\.webAuthenticationSession) private var webAuthenticationSession

let callback = try await webAuthenticationSession.authenticate(
    using: url,
    callbackURLScheme: "isacloud-fediverse"
)
```

1. Conferir que `url.scheme == "https"`.
2. Guardar `session` antes de abrir.
3. **Não registrar o esquema no `Info.plist`.** O sistema entrega a volta direto a quem abriu a sessão. Assim o `openURL:` do `MonalAppDelegate` não participa, e `.dev` e produção não disputam o link.
4. Não usar o modo efêmero: a pessoa aproveita o login que já tem no Safari.
5. `ASWebAuthenticationSessionError.canceledLogin`: voltar ao estado anterior, sem alerta.
6. Na volta, ler com `URLComponents`; exigir host `done` e `session` igual à guardada. Diferente: ignorar.
7. Com `error`, mostrar o texto do contrato. Com `code`, mandar o `<finish/>`.

O app pode ter perdido a conexão enquanto o navegador estava aberto. Se a conta não estiver conectada, esperar a reconexão por até 15 segundos antes do `<finish/>`.

A segunda autorização (passo 4) usa a mesma API e o mesmo esquema, com host `list` e o `state` no lugar de `session`. São duas chamadas seguidas: só abrir a segunda depois do toque em "Continuar".

### Passo 4: lista local e confirmação (`FediverseService.swift`)

**Carga da lista** (contrato, seção 5.1), com `URLSession` efêmera, sem cookies nem cache:

- recusar redirecionamento em `urlSession(_:task:willPerformHTTPRedirection:…)`, para o token nunca ir a outro host;
- conferir esquema `https` e host `api` em toda URL, inclusive a do `Link`;
- limite de 2 MB por resposta e 10 segundos por pedido;
- PKCE com `CryptoKit` e aleatórios de `SecRandomCopyBytes`;
- revogar o token num caminho único, que roda em sucesso, falha e cancelamento.

**Arquivo:** um JSON por conta em Application Support, na área do app (não no App Group), com `completeUntilFirstUserAuthentication` e `isExcludedFromBackup`. Gravar de forma atômica. Apagar nos casos da seção 5.1 do contrato, inclusive ao remover a conta.

**Procura:** calcular os códigos com `SHA256` do `CryptoKit` e comparar com os blocos de 32 bytes. Mandar `<ask/>` em grupos de 100. Fazer ao abrir a tela e depois de carregar a lista, no máximo uma vez a cada 10 minutos por conta, e sem repetir quem foi perguntado há menos de 7 dias. O número de encontrados **não vai para a tela**.

**Confirmação automática:** ao conectar e a cada `<changed/>`, ler o `<inbox/>` e confirmar os endereços que estão na lista. Precisa funcionar **sem a tela aberta**: o serviço é iniciado com o app. Só no app principal, nunca na extensão. Um pedido por vez por conta; vários avisos juntos viram uma leitura só. Pular contas sem a feature, supervisionadas, sem vínculo ou sem lista.

### Passo 5: amigos confirmados

- A tela mostra os `<match/>` do `<inbox/>` e se atualiza quando o serviço lê de novo. Nome pela lista local; sem nome, o endereço.
- Contato: `MLContact.createContact(fromJid:andAccountID:)`. Situação da linha:
  - `isSubscribedTo` → "Já é seu contato";
  - `ask == kAskSubscribe` → "Pedido enviado";
  - senão → "Adicionar".
- "Adicionar": `contact.addToRoster()`, o mesmo caminho do `ContactDetails.swift`. Trocar a linha na hora e impedir toque duplo.
- `name` e `address` com `Text(verbatim:)` e `lineLimit(1)`. **Não** usar `Text(LocalizedStringKey)`: ele interpretaria Markdown vindo de terceiros.
- Lista vazia: texto do contrato e atalho para o `InvitationMenu`.

### Passo 6: atalhos

**Configurações da conta (`XMPPEdit.m`)**

- Novo `SettingsFediverseRow` em `kSettingsGeneralRows`, **por último** (antes de `SettingsGeneralRowsCnt`), para não mudar os índices das outras.
- Mostrar só com `supportsFediverse` e conta não supervisionada.
- A conta pode conectar com a tela aberta e mudar o número de linhas. Guardar a decisão em `numberOfRowsInSection:` e usá-la na célula e no toque, como o `isaCloudEditRowsShown` já faz.
- Abrir com `[[SwiftuiInterface new] makeFediverseViewFor:xmppAccount]`.

**Contatos (`ContactsView.swift`)**

- `addMenuRow("Find friends on the fediverse", icon: "person.2.wave.2.fill")`, depois de "Add via QR code".
- Só quando existe conta conectada com `supportsFediverse()` e não supervisionada.
- Uma conta possível: abrir direto. Mais de uma: escolher antes, como no `InvitationMenu`.
- Na lista de contatos vazia, um convite discreto com o mesmo destino. A condição é a do `ContentUnavailableShimView` que já existe.

### Passo 7: textos e registro

- Chaves em inglês no código e tradução em `Localizable.strings` (regra em `docs/traducoes.md`). Os textos pt-BR são os da seção 9 do contrato, sem variações.
- `CHANGELOG.md` e `CHANGELOG-USERS.md`. Sugestão: "🐘 Descubra quais amigos do fediverso também estão por aqui e chame todo mundo para conversar!"
- `docs/decisoes.md` e `ROADMAP.md`.
- Antes de publicar, revisar as respostas de privacidade do app na App Store Connect.

## 4. Testes

Os casos da seção 10 do contrato que envolvem o app: **1 a 5, 7 a 11, 15 a 18, 20, 22 e 24 a 26**. Além deles:

- contas em `isacloud.im` e `voz.social.br` no mesmo aparelho: cada uma com o seu vínculo;
- `.dev` e produção instalados juntos: a volta cai no app que abriu;
- B com o app aberto em outra tela: confirma do mesmo jeito;
- sair da tela durante a carga: o token é revogado e a lista anterior continua;
- instância que redireciona a API para outro host: a carga falha e o token não vai junto;
- a lista não aparece no backup do aparelho;
- nome com Markdown, emoji, texto da direita para a esquerda e muito longo: a linha não quebra;
- VoiceOver e letra grande: a opção de visibilidade é lida junto com a explicação.

Para o caso 9, abrir a `url` no Safari comum de outro aparelho: depois de autorizar, o app dele não deve reagir.

## 5. Pronto quando

- [ ] Sem a feature ou com conta supervisionada, nada aparece.
- [ ] A lista nunca sai do aparelho: conferido no log de stanzas e no tráfego.
- [ ] A confirmação acontece sem a tela aberta.
- [ ] Conectar, procurar, mudar a opção e desvincular funcionam.
- [ ] A volta do navegador só vale para a sessão pendente.
- [ ] A lista distingue "Adicionar", "Pedido enviado" e "Já é seu contato".
- [ ] Erros e textos iguais aos do contrato.
- [ ] Nenhum dado sensível no log exportado.
- [ ] Traduções, changelogs, `docs/decisoes.md` e `ROADMAP.md`.
- [ ] Testes da seção 4 passando no `.dev`.

## 6. Decisões finais e interfaces (22/12/2026)

### 6.1. O que o Android ensinou

1. **Botão próprio em Contatos**, com ícone de molécula, entre o botão de círculos e o "+" (mesma ordem do Android). Não há item no menu "+".
2. Booleanos no fio sempre `true`/`false`. Na leitura, aceitar também `1`/`0`.
3. Intervalo entre procuras: 10 minutos ao abrir a tela; **1 minuto** depois de atualizar a lista ou de confirmar alguém. Quem confirma também procura de volta, para os dois lados se verem.
4. "Já perguntado" só é gravado depois do sucesso do `<ask/>`.
5. Leitura do `<inbox/>`: uma por vez por conta; avisos no meio viram uma leitura extra, no máximo 3 seguidas; se ainda sobrar, outra em 30 segundos.
6. **Época por conta:** desvincular, concluir um vínculo ou remover a conta muda a época. Carga ou procura que começou antes não grava mais nada.
7. Os amigos confirmados aparecem mesmo sem lista neste aparelho (só com o endereço).
8. O texto da segunda autorização avisa que o login pode ser pedido de novo (o GoToSocial encerra o login a cada autorização).
9. Na carga: 403, 404 e 410 em `/api/v1/apps` ou `/following` → `unsupported-instance`. Erro OAuth na volta `list` → erro genérico, menos `access_denied`.
10. A volta pode vir como `isacloud-fediverse://list?…` ou `isacloud-fediverse://list/?…`; idem `done`.
11. Campo do endereço com um placeholder só.
12. `acct` sem domínio recebe o domínio do **endereço** da pessoa, não o host da API.

### 6.2. Só no iOS

- `ISACLOUD_DISCO_GENERATION` sobe de 3 para **4** em `xmpp.h`. Sem isso, uma sessão retomada não relê o disco#info, e a feature só apareceria depois de um login completo.
- `IsaCloudSupervision.isSupervised(accountID:)` decide quem é supervisionada (marcador local ou cache dos círculos).
- O `<changed/>` é tratado em `MLMessageProcessor.m`, ao lado do `circles-changed`, antes do filtro de contatos desconhecidos.
- O protocolo (`xmpp.m`, framework `monalxmpp`) devolve um **código** de erro, nunca texto. A tabela de textos fica em Swift.

### 6.3. Arquivos

| Arquivo | Alvo | Conteúdo |
|---|---|---|
| `Monal/Classes/FediverseCore.swift` | app e testes | tipos, endereço, códigos, PKCE, volta do navegador, política de procura, cliente da instância, arquivo local, textos de erro |
| `Monal/Classes/FediverseService.swift` | app | serviço por conta: vínculo, carga, procura, confirmação automática |
| `Monal/Classes/FediverseView.swift` | app | tela |
| `Monal/MonalXMPPUnitTests/FediverseCoreTests.swift` | testes | testes do `FediverseCore` |

### 6.4. Interface do protocolo (`xmpp.h`)

```objc
//errorCode: nil no sucesso; senão o elemento do contrato (seção 8), "no-connection" ou "generic". Tudo na fila principal.
-(BOOL) supportsFediverse;
//link: address, api, discoverable (NSNumber BOOL), linked (NSDate, opcional); dicionário vazio = não vinculada
-(void) isaCloudFediverseLinkWithCompletion:(void (^)(NSDictionary* _Nullable link, NSString* _Nullable errorCode)) completion;
//session: session, url, expires (NSDate, opcional)
-(void) isaCloudFediverseStart:(NSString*) address discoverable:(BOOL) discoverable completion:(void (^)(NSDictionary* _Nullable session, NSString* _Nullable errorCode)) completion;
-(void) isaCloudFediverseFinish:(NSString*) session code:(NSString*) code completion:(void (^)(NSDictionary* _Nullable link, NSString* _Nullable errorCode)) completion;
-(void) isaCloudFediverseDirectoryWithCompletion:(void (^)(NSString* _Nullable salt, NSData* _Nullable hashes, NSString* _Nullable errorCode)) completion;
-(void) isaCloudFediverseAsk:(NSArray<NSString*>*) addresses completion:(void (^)(NSString* _Nullable errorCode)) completion;
//matches: jid, address
-(void) isaCloudFediverseInboxWithCompletion:(void (^)(NSArray<NSString*>* _Nullable questions, NSArray<NSDictionary*>* _Nullable matches, NSString* _Nullable errorCode)) completion;
-(void) isaCloudFediverseConfirm:(NSArray<NSString*>*) addresses completion:(void (^)(NSString* _Nullable errorCode)) completion;
//peersAccepted: nil deixa a opção dos parceiros como está
-(void) isaCloudFediverseSetDiscoverable:(BOOL) discoverable peersAccepted:(NSNumber* _Nullable) peersAccepted completion:(void (^)(NSDictionary* _Nullable link, NSString* _Nullable errorCode)) completion;
-(void) isaCloudFediverseUnlinkWithCompletion:(void (^)(NSString* _Nullable errorCode)) completion;
```

Notificações novas em `MLConstants.h`: `kMonalIsaCloudFediverseChanged` (chegou `<changed/>`, `object` = a conta) e `kMonalIsaCloudAccountRemoved` (`userInfo[@"accountID"]`, postada por `removeAccountForAccountID:`).

### 6.5. Interface do serviço (o que a tela usa)

```swift
struct FediverseLink: Equatable { let address: String; let api: String; let discoverable: Bool; let linked: Date?; let partners: FediversePartners? }
struct FediversePartners: Equatable { let accepted: Bool; let domains: [String] } // nil no vínculo: servidor sem parceiros, sem opção na tela
struct FediverseFriend: Identifiable, Equatable { let jid: String; let address: String; let name: String?; let partner: String?; var id: String { jid } }
struct FediverseListInfo: Equatable { let loadedAt: Date; let count: Int; let truncated: Bool }
struct FediverseAuthorization { let url: URL /* só https; o resto é interno */ }

enum FediverseError: Error, Equatable {
    case invalidAddress, unknownAddress, instanceUnreachable, unsupportedInstance, identityMismatch,
         sessionExpired, notLinked, rateLimit, supervised, accessDenied, noConnection, ignoredCallback, generic
    var text: String { get }       // NSLocalizedString; ignoredCallback não é mostrado
}

@MainActor final class FediverseService {
    static let shared: FediverseService
    static let callbackScheme = "isacloud-fediverse"
    static let updated: Notification.Name              // amigos ou lista mudaram; object = accountID (NSNumber)
    func start()                                       // uma vez, no app principal
    static func isAvailable(_ account: xmpp) -> Bool   // feature e conta não supervisionada
    static func availableAccounts() -> [xmpp]
    func waitUntilConnected(_ account: xmpp, timeout: TimeInterval) async -> Bool
    func fetchLink(_ account: xmpp) async throws -> FediverseLink?
    func startLink(_ account: xmpp, address: String, discoverable: Bool) async throws -> FediverseAuthorization
    func finishLink(_ account: xmpp, authorization: FediverseAuthorization, callback: URL) async throws -> FediverseLink
    func startList(_ account: xmpp) async throws -> FediverseAuthorization
    func finishList(_ account: xmpp, authorization: FediverseAuthorization, callback: URL) async throws -> FediverseListInfo
    func setDiscoverable(_ account: xmpp, _ discoverable: Bool) async throws -> FediverseLink
    func setPartnersAccepted(_ account: xmpp, discoverable: Bool, accepted: Bool) async throws -> FediverseLink // ao ligar, procura já e 75 s depois
    func unlink(_ account: xmpp) async throws
    func listInfo(_ account: xmpp) -> FediverseListInfo?
    func friends(_ account: xmpp) -> [FediverseFriend] // em ordem de nome
    func refresh(_ account: xmpp)                      // ao abrir a tela: lê o inbox e procura
}
```

`finishLink` e `finishList` esperam a reconexão por até 15 segundos antes de falar com o servidor.
