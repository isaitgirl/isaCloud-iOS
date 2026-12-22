# Instruções para o agente do Android: amigos do fediverso

Para quem for implementar a busca de amigos do fediverso no isaCloud Android (`isaCloudMessenger`, fork do Conversations).

- **Contrato (a regra do fio, os textos e os testes):** `docs/contrato-fediverso.md`, no repositório isaCloud-iOS. **Leia primeiro**; este guia não repete os stanzas.
- **iOS:** `docs/implementacao-fediverso-ios.md`, no mesmo repositório.

**Estado em 22/12/2026:** nada implementado. **Depende do servidor:** o `mod_isacloud_fediverse` ainda está em desenvolvimento.

## 1. Resumo

Um manager novo, um pacote de modelos, um cliente da API da instância, um arquivo local com a lista, a confirmação automática, uma tela, uma activity de retorno do navegador e dois atalhos. **Não há** tabela nova. O aviso `<changed/>` exige um ponto de entrada para mensagens `headline`: procurar no código como outros avisos chegam aos managers e usar o mesmo caminho.

Regras que não mudam: só mútuos aparecem; "me encontrem" começa desligado; a lista de seguidos fica só no aparelho e nunca vai para o nosso servidor; conta supervisionada não usa.

## 2. Mapa do código

Nomes conferidos no código em 22/12/2026. Caminhos a partir de `src/main/java/`.

| Onde | O que existe | O que muda |
|---|---|---|
| `eu/siacs/conversations/xml/Namespace.java` | `ISACLOUD_CIRCLE` | `ISACLOUD_FEDIVERSE` |
| `im/conversations/android/xmpp/model/circle/` | modelos com `@XmlElement` e `package-info.java` com `@XmlPackage` | pacote irmão `model/fediverse/` |
| `eu/siacs/conversations/xmpp/manager/CircleManager.java` | `isSupported()`, IQ com timeout, `isSupervised(account)` | molde para o `FediverseManager` |
| `eu/siacs/conversations/xmpp/Managers.java` | registro dos managers | registrar o novo |
| `eu/siacs/conversations/ui/circles/` | telas e `CircleErrorText` | pacote irmão `ui/fediverse/` |
| `eu/siacs/conversations/ui/EditAccountActivity.java` | menu da conta; `CustomTabsIntent` no login OAuth | item "Fediverso"; molde da Custom Tab |
| `eu/siacs/conversations/ui/OAuthRedirectActivity` | retorno do **login** OAuth | não alterar; só usar como molde |
| `eu/siacs/conversations/ui/StartConversationActivity.java` | contatos, entrada dos círculos | botão próprio entre a colmeia e o "+" |
| `eu/siacs/conversations/services/XmppConnectionService.java` | `createContact(contact)` | nada, só usar |

A dependência `androidx.browser` já está no `build.gradle`.

## 3. Passos

### Passo 1: modelos

```java
// Namespace.java
// isaCloud: amigos do fediverso (mod_isacloud_fediverse); o :0 é a versão do contrato
public static final String ISACLOUD_FEDIVERSE = "urn:xmpp:isacloud:fediverse:0";
```

- `package-info.java` com `@XmlPackage(namespace = Namespace.ISACLOUD_FEDIVERSE)`.
- Uma classe por elemento: `Fediverse`, `Start`, `Authorize`, `Finish`, `Directory`, `Ask`, `To`, `Inbox`, `Question`, `Match`, `Confirm`, `Changed`, `Settings`, `Unlink`.
- `FediverseError`, no molde do `CircleError`: nome do primeiro filho de `<error>` no namespace.
- Leitura tolerante: atributo ausente ou inválido vira `null`; `Match` sem JID válido é descartado.

### Passo 2: `FediverseManager`

```java
public boolean isSupported();
public ListenableFuture<Fediverse> fetchLink();
public ListenableFuture<Authorize> start(String address, @Nullable Boolean discoverable);
public ListenableFuture<Fediverse> finish(String session, String code);
public ListenableFuture<Directory> fetchDirectory();
public ListenableFuture<Void> ask(Collection<String> addresses);
public ListenableFuture<Inbox> fetchInbox();
public ListenableFuture<Void> confirm(Collection<String> addresses);
public ListenableFuture<Fediverse> setDiscoverable(boolean discoverable);
public ListenableFuture<Fediverse> unlink();
```

- `isSupported()`: `getManager(DiscoManager.class).hasServerFeature(Namespace.ISACLOUD_FEDIVERSE)`.
- **IQs simples para a própria conta, sem `to`**, como o `requestCircles()`. Não são comandos ad-hoc.
- Usar `Futures.withTimeout`, porque o `sendIqPacket` não tem limite por pedido: **30 segundos** em `start` e `finish`, 20 nos outros.
- `discoverable` nulo: não mandar o atributo.
- Log: só o nome do pedido e do erro. **Nunca** endereço, `session`, `code`, URL, perguntas ou amigos.

### Passo 3: tela (`FediverseActivity`)

- Recebe a conta. Um `ViewModel` guarda o estado, para rotação e modo escuro não perderem o estado.
- Estados e textos da seção 9 do contrato. A opção "me encontrem" começa **desligada** e mostra o JID da conta no texto de apoio.
- Campo com `inputType="textEmailAddress"` e `importantForAutofill="no"`.
- Opção ligada sem lista neste aparelho: mostrar o texto "Sem lista" do contrato.
- Ao mudar a opção por código (carga ou erro), retirar o listener antes, para não disparar outro pedido.
- Atualizar a interface na thread principal: os futures completam em outras threads.

### Passo 4: ida e volta do navegador

**Ida:** conferir que a `url` é `https` e abrir com `CustomTabsIntent`, como no `launchPendingAuthorization`. Sem navegador (`ActivityNotFoundException`), mostrar o erro genérico.

**Antes de abrir**, gravar a pendência num arquivo em `getNoBackupFilesDir()`: `session`, UUID da conta e `expires`. O Android pode encerrar o processo enquanto o navegador está aberto. Não gravar a URL. **Não usar `SharedPreferences`**: o backup do app leva todas.

**Volta:** `FediverseRedirectActivity`, sem interface:

```xml
<activity
    android:name=".ui.fediverse.FediverseRedirectActivity"
    android:exported="true"
    android:launchMode="singleTask"
    android:theme="@android:style/Theme.NoDisplay">
    <intent-filter>
        <action android:name="android.intent.action.VIEW" />
        <category android:name="android.intent.category.DEFAULT" />
        <category android:name="android.intent.category.BROWSABLE" />
        <data
            android:scheme="isacloud-fediverse"
            android:host="done" />
        <data
            android:scheme="isacloud-fediverse"
            android:host="list" />
    </intent-filter>
</activity>
```

1. Qualquer app ou página pode chamar essa activity: tratar tudo como dado não confiável.
2. Só seguir se houver sessão pendente, não vencida e com o **mesmo `session`**. Senão, `finish()` em silêncio.
3. Repassar `code` ou `error` à `FediverseActivity` da conta gravada, com `FLAG_ACTIVITY_CLEAR_TOP | FLAG_ACTIVITY_SINGLE_TOP`, para a Custom Tab sair da pilha. Com `Theme.NoDisplay`, chamar `finish()` ainda no `onCreate`.
4. A `FediverseActivity` manda o `<finish/>` assim que a conta estiver conectada (esperar até 15 segundos) e apaga a sessão pendente.
5. A pessoa voltou sem retorno do navegador: no `onResume`, sair do estado "Conectando" sem erro, mas **manter a sessão pendente** até vencer, porque o retorno ainda pode chegar.

**Segunda autorização** (a lista, contrato 5.1): mesma activity, host `list`. A pendência guarda também `state`, `client_id`, `client_secret`, o verificador do PKCE e o host `api`, porque o processo pode morrer com o navegador aberto. Validade de 10 minutos; apagar no primeiro retorno, válido ou não, com o mesmo `state`. Outro app pode registrar o mesmo esquema e capturar o código, mas ele não serve sem o `client_secret`, que só existe neste aparelho.

Não reaproveitar o `OAuthRedirectActivity`: ele pertence ao login e usa outro esquema.

Com `.dev` e produção instalados juntos, os dois respondem ao esquema e o Android pergunta qual abrir. Isso só afeta quem testa, e o app errado ignora a volta.

### Passo 5: lista local e confirmação

**Carga da lista** (contrato, seção 5.1), com o OkHttp que o app já usa, num cliente próprio:

- `followRedirects(false)` e `followSslRedirects(false)`, para o token nunca ir a outro host; sem cache nem cookies; respeitar Tor e proxy da conta, se houver;
- conferir `https` e host `api` em toda URL, inclusive a do `Link`;
- limite de 2 MB por resposta e 10 segundos por pedido;
- revogar o token num caminho único, que roda em sucesso, falha e cancelamento.

**Arquivo:** um JSON por conta em `getNoBackupFilesDir()`, gravado de forma atômica. Apagar nos casos da seção 5.1 do contrato, inclusive ao remover a conta.

**Procura:** calcular os códigos com SHA-256 e comparar com os blocos de 32 bytes. Mandar `<ask/>` em grupos de 100. Fazer ao abrir a tela e depois de carregar a lista, no máximo uma vez a cada 10 minutos por conta, e sem repetir quem foi perguntado há menos de 7 dias. O número de encontrados **não vai para a tela**.

**Confirmação automática:** ao conectar e a cada `<changed/>` da própria conta, ler o `<inbox/>` e confirmar os endereços que estão na lista. Fica no manager, para funcionar **sem a tela aberta**. Um pedido por vez por conta; vários avisos juntos viram uma leitura só. Pular contas sem a feature, supervisionadas, sem vínculo ou sem lista.

### Passo 6: amigos confirmados

- A tela mostra os `<match/>` do `<inbox/>` e se atualiza quando o manager lê de novo. Nome pela lista local; sem nome, o endereço.
- Situação da linha, pelo contato do roster da conta:
  - `showInRoster()` e `getOption(Contact.Options.TO)` → "Já é seu contato";
  - `Contact.Options.ASKING` → "Pedido enviado";
  - senão → "Adicionar".
- "Adicionar": `xmppConnectionService.createContact(contact)`. Trocar a linha na hora e impedir toque duplo.
- `name` vem de terceiros: `setText` com texto puro, `maxLines="1"` e reticências. Sem `Html.fromHtml` e sem links.
- Lista vazia: texto do contrato e atalho para o convite que o app já tem.

### Passo 7: atalhos

- **Conta:** item em `res/menu/editaccount.xml`, visível em `onCreateOptionsMenu` só com a conta conectada, `isSupported()` e `!CircleManager.isSupervised(mAccount)`. Esconder no ramo desconectado.
- **Contatos:** botão próprio no topo, entre a colmeia dos círculos e o "+" (`view_start_conversation_add.xml`), com o ícone `ic_fediverse_molecule_24dp` e a mesma regra. Decisão da operadora em 22/12/2026. Uma conta possível: abrir direto. Mais de uma: usar o `AccountPickerDialog`, só com as contas que têm a feature.
- **Lista de contatos vazia:** um convite discreto com o mesmo destino.

### Passo 8: textos e registro

- `res/values/strings_fediverse.xml` e `res/values-pt-rBR/strings_fediverse.xml`, no molde do `strings_circles.xml`. Os textos pt-BR são os do contrato, sem variações.
- `docs/decisoes-fediverso.md`, `docs/CHANGELOG.md` e `docs/CHANGELOG-users.md` (um item, um emoji, uma frase). Sugestão: "🐘 Descubra quais amigos do fediverso também estão por aqui e chame todo mundo para conversar!"
- Antes de publicar, revisar o formulário de segurança dos dados no Play Console.

## 4. Testes

**Unitários**, no molde do `CircleParsingTest` e do `CircleErrorTextTest`:

- leitura de vínculo vazio e completo, `Directory` com tamanho diferente de `count`, `Inbox` vazio e completo, e `Match` com JID inválido;
- o vetor de teste da seção 5.2 do contrato;
- `<changed/>` de outro JID ignorado;
- cada erro da seção 8 com o seu texto, e o erro desconhecido;
- validação do retorno: sessão certa, errada, vencida, sem pendência, sem `code` e com `error`.

**No aparelho**, casos da seção 10 do contrato: **1 a 5, 7 a 11, 15 a 18, 20, 22 e 24 a 26**. Além deles:

- "Não manter atividades" ligado: autorizar e voltar conclui o vínculo;
- processo encerrado com o navegador aberto: a volta conclui o vínculo e, na segunda autorização, a carga da lista;
- B com o app em segundo plano, mas conectado: confirma do mesmo jeito;
- instância que redireciona a API para outro host: a carga falha e o token não vai junto;
- rotação durante a conexão e durante a carga: nada se repete nem se perde;
- navegador padrão diferente do Chrome (Firefox, por exemplo): a volta funciona, nem que seja pelo botão da página;
- retorno forjado: `adb shell am start -a android.intent.action.VIEW -d 'isacloud-fediverse://done?session=x\&code=y'` não abre nada.

## 5. Pronto quando

- [ ] Sem a feature ou com conta supervisionada, nada aparece.
- [ ] A lista nunca sai do aparelho: conferido no log de stanzas e no tráfego.
- [ ] A confirmação acontece sem a tela aberta.
- [ ] Conectar, procurar, mudar a opção e desvincular funcionam.
- [ ] A volta do navegador só vale para a sessão pendente e sobrevive ao fim do processo.
- [ ] A lista distingue "Adicionar", "Pedido enviado" e "Já é seu contato".
- [ ] Erros e textos iguais aos do contrato e do iOS.
- [ ] Nenhum dado sensível no log nem no backup.
- [ ] Testes unitários e roteiro da seção 4 passando.
- [ ] Traduções, changelogs e `docs/decisoes-fediverso.md`.
