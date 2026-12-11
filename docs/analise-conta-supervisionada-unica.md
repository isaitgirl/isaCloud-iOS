# Análise — conta supervisionada única por aparelho

Data: **11/12/2026**
Status: **decisões fechadas; implementação iniciada** na branch `feature/restricoes-conta-supervisionada`
Relacionados: `docs/correcoes-conta-supervisionada.md`, `docs/decisoes-supervisao.md`

## Pergunta

> Quando uma conta supervisionada for adicionada, as contas normais poderiam ficar
> obrigatoriamente desativadas, de modo que as funções permitidas para contas normais fiquem
> indisponíveis de fato?

Evolução da proposta, depois de descartar o "modo do aparelho" com PIN:

> A conta supervisionada só pode ser criada em um app **sem nenhuma outra conta** (será a primeira
> e a única) e, com ela no app, a opção **"Adicionar nova conta"** desaparece.

## Resumo

A regra é uma invariante simples, derivada da própria lista de contas:

> **O app tem uma conta só; se ela for supervisionada, a supervisão vale para tudo o que o app
> permite criar.**

Ela tem dois lados, que são a mesma invariante vista de dois ângulos:

- **Regra A — entrar:** a conta supervisionada só é criada com **zero contas** no app.
- **Regra B — permanecer:** com a conta supervisionada no app, **nenhuma outra conta entra** (nem
  pela UI, nem por link, nem por backup).

Não há estado novo: nada de flag, nada de PIN, nada de recuperação. A regra é recalculada a partir
de `XmppConnectionService.getAccounts()`. Se a conta supervisionada for apagada, a invariante deixa
de existir e o app volta ao comportamento normal.

## Regra A — a supervisada só pode ser a primeira conta

Criação pela UI e por link acontece em poucos pontos:

| Caminho | Onde | O que acontece hoje |
|---|---|---|
| Cadastro pelo link do convite | `WelcomeActivity.processXmppUri` → `MagicCreateActivity:112` | Grava `OPTION_SUPERVISED` na conta criada |
| Link `xmpp:` com ação `register` | `XmppUriLauncher:52` | **Aceito mesmo com contas existentes** |
| Cadastro "normal" (sem convite) | `EditAccountActivity:464` | Cria conta comum |
| Certificado de cliente | `XmppConnectionService.createAccountFromKey:2804` | Cria conta desativada |

Mudanças:

1. **Guarda dura no funil** `XmppConnectionService.createAccount()` (`:2734`): recusa a conta nova
   quando o estado violaria a invariante. O método passa de `void` para `boolean` (ou devolve um
   erro tipado) e os três chamadores ajustam a mensagem.
   - Conta **supervisionada** com `accounts` não vazio → recusa (regra A).
   - Conta **comum** com alguma conta supervisionada presente → recusa (regra B).
2. **Guarda de UX antes**, para não fazer a pessoa digitar usuário e falhar no fim:
   `WelcomeActivity.processXmppUri`, `XmppUriLauncher:52` e `MagicCreateActivity.onCreate`.
3. **Texto acionável**, porque é o caso real (celular que já tem conta):
   *"Este aparelho já tem uma conta. A conta supervisionada precisa ser a única do aparelho — apague
   a outra conta ou use outro aparelho."*

### Detalhes que a Regra A precisa encarar

- **Contas desativadas contam.** `getAccounts()` já devolve todas; a regra não deve olhar
  `isEnabled()`.
- **Cadastro pendente conta.** Conta criada com login não concluído (`SignupUtils.getSetupState`
  → `Pending`) também bloqueia, senão vira o furo mais fácil.
- **Conta supervisionada sem o marcador local** (link sem `isacloud-supervised=1` ou link
  editado): o app não tem como saber na criação. **Decidido (11/12/2026):** a Regra B também
  considera `CircleManager.isSupervised(account)` (cache), então a proteção se autocorrige depois
  do primeiro sync. A Regra A não tem como corrigir retroativamente.
- **O marcador local manda.** Se o servidor retirar a supervisão, `OPTION_SUPERVISED` continua e o
  aparelho segue fechado. É o comportamento seguro.

## Regra B — com supervisada, sem "Adicionar conta"

É o outro lado da mesma invariante: a Regra A impede que uma conta supervisionada chegue num
aparelho que já tem conta; a Regra B impede que uma segunda conta chegue num aparelho que já tem a
supervisionada. Sem B, a Regra A valeria só para o primeiro uso.

**O que a Regra B faz:**

- Esconde a linha **"Adicionar conta"** da folha de contas (`AccountMenuSheet:163`,
  `account_menu_add_account`), sempre que **existir** conta supervisionada — inclusive desativada.
- Fecha os caminhos alternativos de adicionar conta:

| Caminho | Onde | O que fazer |
|---|---|---|
| Linha "Adicionar conta" | `AccountMenuSheet:163` | esconder |
| Modo "adicionar" da tela de conta | `EditAccountActivity:1205` (`mAccount == null`) | fecha com aviso se chegar por intent/atalho |
| Link `xmpp:` de cadastro | `XmppUriLauncher:52` | recusa com mensagem |
| Tela de boas-vindas / escolha de servidor | `WelcomeActivity`, `PickServerActivity` | recusa |
| **Restauração de backup** | `ImportBackupWorker` | recusa — ver seção própria |

**O que a Regra B não é:**

- Não é a lista de recursos escondidos (GIF, localização, conferência, preview de links, criar
  contato/grupo/canal). Isso já está em `docs/correcoes-conta-supervisionada.md` e em
  `StartConversationActionAdapter.SUPERVISED_HIDDEN_ACTIONS`.
- Não cria estado por conta nem preferência: a chave é "existe conta supervisionada na lista?".
  Uma helper só, testável em unitário, substitui o uso de `CircleManager.allSupervised` para essa
  decisão (o `allSupervised` continua onde já está).
- Não muda o comportamento de quem nunca teve conta supervisionada.

## Backup e restauração

Correção da suspeita inicial: **um backup é sempre de uma conta** — o cabeçalho
(`BackupFileHeader`) carrega um JID, e o import recusa quando esse JID já existe
(`ImportBackupWorker:189`). Não existe "backup com várias contas".

O furo real é outro: com a conta supervisionada no aparelho, restaurar o backup de **outra conta**
(JID diferente) é aceito hoje e adiciona a segunda conta.

Decisão registrada (aceita em 11/12/2026): **recusar a restauração que quebra a invariante.**

- Aparelho **vazio**: restaura normal (o backup tem uma conta só).
- Aparelho **com conta supervisionada** e backup de JID diferente: recusa.
- Aparelho **com conta** e backup cuja conta é supervisionada: recusa.
- Aparelho com contas livres e backup de outra conta livre: continua permitido (nada muda para
  quem não usa supervisão).

Implementação: a linha da conta no backup traz a coluna `options`, onde `OPTION_SUPERVISED` viaja,
e o import já lê essa linha dentro da transação (`ImportBackupWorker:286`). Então a checagem entra
ali, antes do `insert`, abortando a transação e mapeando um `Reason` novo (ex.:
`SUPERVISION_VIOLATION`) para uma mensagem própria em `ImportBackupActivity`. Opcional: um aviso
antes do diálogo de senha, quando o aparelho já tem conta supervisionada, para não pedir senha à
toa.

## O que já existe no código

| Peça | Onde | Observação |
|---|---|---|
| Criação de conta | `XmppConnectionService.createAccount:2734` | Funil único dos cadastros |
| Marcador de supervisão | `Account.OPTION_SUPERVISED` (`Account.java:73`), gravado em `MagicCreateActivity:107` | Persistido desde a criação |
| Estado de supervisão em uso | `CircleManager.isSupervised/isSelfSupervised/allSupervised` (`CircleManager.java:80-109`) | Depende de conexão + cache |
| Desativar conta | `Account.OPTION_DISABLED` (`Account.java:230`), switch em `EditAccountActivity:1999` | Não é usado nesta proposta |
| Restauração | `ImportBackupWorker`, `ImportBackupActivity` | Um backup por conta; `Reason` mapeado para mensagem |
| Import de conta individual | `EditAccountActivity`, `BackupFile` | Mesma regra vale |

## Por que o "modo do aparelho" com PIN foi descartado

- Exigia estado novo (flag + hash de PIN) e um fluxo de recuperação para "esqueci o PIN".
- Era reversível em dois toques sem se esconderem também os caminhos de reativação, e com eles
  escondidos o custo/risco subia.
- Punha a responsável numa situação ruim (conta pessoal desativada no aparelho compartilhado) e
  continuava não resolvendo o caso remoto.
- A conta única resolve o mesmo problema com uma regra derivada, sem tela nova.

## Casos de borda

- **Apagar a conta supervisionada** reabre o app para contas livres. Bloquear exigiria
  senha/PIN — o problema que acabamos de descartar. **Decidido (11/12/2026):** aceitar o furo, com
  confirmação explícita ("esta conta é supervisionada; removê-la libera o aparelho para outras
  contas"). A opção de exclusão já fica escondida para a conta supervisionada online
  (`EditAccountActivity:1105`); a confirmação cobre o caso offline.
- **Perfis do Android:** cada perfil é outra instalação; a regra vale por perfil.
- **Convidado num celular com conta (ex.: o da própria responsável):** o cadastro é recusado; o
  texto da recusa precisa dizer o que fazer.
- **Backup do próprio filho restaurado num aparelho novo:** permitido (uma conta só).
- **Conta supervisionada desativada:** a Regra B continua valendo (existe na lista).

## O que não resolve

- Outro aparelho, outro cliente, outro app: a única trava real continua sendo o servidor sobre a
  conta supervisionada.
- Remoção da conta supervisionada (ver casos de borda).

## Esforço

Pequeno e contido: helper com a invariante, guarda no `createAccount`, quatro guards de UX,
esconder uma linha, o caso do backup e os textos en/pt-BR. **Sem PIN, sem tela nova, sem
preferência nova.** Estimativa: ~1 dia com testes.

## Decisões pendentes

- [x] Regra automática com PIN vs. conta única — **conta única** (11/12/2026).
- [x] Backup: recusa do que quebra a invariante — **aceito** (11/12/2026).
- [x] Remoção da conta supervisionada: aceitar o furo com confirmação explícita (11/12/2026).
- [x] Regra B também olhar o cache (`CircleManager.isSupervised`) para cobrir link sem marcador
      (11/12/2026).

## Pronto quando

- Unitários verdes (`./gradlew -q testConversationsFreeDebugUnitTest`), incluindo a helper da
  invariante.
- No emulador:
  - app com conta livre **não** cria conta supervisionada pelo link (mensagem clara);
  - app vazio cria a supervisionada normalmente e a linha "Adicionar conta" não aparece;
  - link `xmpp:` de cadastro é recusado com a supervisada presente;
  - backup de outra conta é recusado com a supervisada presente e aceito no aparelho vazio;
  - apagar a conta supervisionada devolve o app ao comportamento normal (com a confirmação).
- Strings en/pt-BR; `docs/CHANGELOG.md` e `docs/CHANGELOG-users.md` quando a implementação
  acontecer.
