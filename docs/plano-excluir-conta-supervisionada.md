# Plano — a responsável exclui a conta supervisionada

Data: **11/12/2026**. Contrato: `docs/contrato-circulos.md`, seção 13.9 (comando `#delete-supervised`)
e caso de teste 27.

## Por que

- A conta supervisionada não pode se apagar (o servidor recusa o `<remove/>`), e a responsável não
  tinha como apagá-la. O único caminho era tirar a supervisão e esperar a conta, já livre, se apagar
  no próprio aparelho: nesse intervalo ela conversa com qualquer pessoa, e o passo depende do
  aparelho do adolescente.
- Aparelho perdido, trocado ou conta abandonada: só quem administra o servidor conseguia encerrar.
- A Play exige um caminho de exclusão para contas criadas no app; para a supervisionada, esse
  caminho passa a ser a responsável.

## Decisões

- **Quem:** só a responsável atual, como `#unsupervise`. A ação aparece para a **dona do círculo**,
  no menu do membro supervisionado; se ela não for a responsável (supervisão passada para outra
  pessoa), o servidor devolve `not-guardian` e o app mostra o texto.
- **Imediata, sem prazo de carência.** Proteção contra engano: confirmação forte no app,
  digitando o nome de usuário da conta (a parte antes do `@`).
- **Dados:** a conta e tudo o que o servidor guarda dela são apagados. Não há volta nem cópia.
- **Aparelho da conta excluída:** nada novo no app da supervisionada; ela cai, não entra mais e a
  tela da conta oferece "Remover do aparelho" (no iOS já é assim com a conta fora do ar).

## Textos (pt-BR / inglês)

| Uso | pt-BR | Inglês |
|---|---|---|
| Ação no menu do membro | Excluir conta | Delete account |
| Título da confirmação | Excluir a conta de {nome}? | Delete {name}'s account? |
| Corpo da confirmação | A conta, as mensagens e os arquivos dela serão apagados para sempre, e ela sai de todos os círculos. Não tem como desfazer. Para confirmar, digite {usuário}. | The account, its messages and files will be deleted for good, and it leaves every circle. This cannot be undone. To confirm, type {username}. |
| Botão (só ativo com o nome certo) | Excluir | Delete |
| Sucesso (aviso curto) | Conta excluída. | Account deleted. |
| Servidor sem o comando | A exclusão pela responsável não está disponível neste servidor. | Deleting by the guardian is not available on this server. |
| Texto da desconexão (servidor) | Esta conta foi excluída pela responsável. | — |

`not-guardian`, `not-supervised` e `<supervised/>` já têm texto nos dois apps (seção 13.6); sempre
preferir o `<text>` do servidor.

## 1. Servidor (`isacloud-custom-plugins`, `share/lua/5.4/mod_isacloud_supervision.lua`)

1. `run["delete-supervised"]`, no molde de `run.unsupervise`: `supervised_target(v.jid)` e
   `rec.guardian ~= username` → `not-guardian`.
2. Fechar as sessões da conta antes de apagar, com o texto nosso
   (`prosody.hosts[module.host].sessions[node]`, cada sessão `:close({ condition = "not-authorized",
   text = "Esta conta foi excluída pela responsável." })`).
3. `usermanager.delete_user(node, module.host)`. O `user-deleted` já tira a supervisão (hoje com
   `by = "account-deleted"`) e o `mod_isacloud_circles` já tira a conta dos círculos (gancho
   `user-deleted`). Acrescentar `"guardian-deleted"` em `BY_REMOVED` e marcar o motivo antes de
   apagar, para a métrica distinguir.
4. **Conferir no Prosody 13** que o `delete_user` apaga todos os stores da conta (roster, vCard,
   PEP/OMEMO, MAM, offline) e o que acontece com os arquivos do `mod_http_file_share` da conta. O
   que não for apagado sozinho, apagar aqui.
5. `module:provides("adhoc", make_command("delete-supervised", "Excluir a conta supervisionada"))`
   (o formulário é o mesmo do `#unsupervise`: só `jid`).
6. Evento e métrica: `isacloud-supervision-account-deleted` e um contador
   `supervised_accounts_deleted`. **Log sem JID** (como o `reset-password`).
7. Testes no Docker (`circles/teste/run.sh`): responsável apaga; outra pessoa → `not-guardian`;
   conta não supervisionada → `not-supervised`; supervisionada tentando → `<supervised/>`; depois da
   exclusão a conta não loga, sumiu dos círculos e o usuário pode ser registrado de novo; sessões
   abertas caem com o texto.
8. `README.md`/`PLANO.md` da pasta `supervision/` e o shell (`mod_shell_isacloud_supervision`), se
   ele listar comandos.

Implantar nos domínios principais (não no `guest.isacloud.cc`) antes de liberar os apps; o app que
chegar antes recebe "não disponível neste servidor".

## 2. iOS

- `xmpp.h`/`xmpp.m`: `isaCloudDeleteSupervised:(NSString*) jid completion:` no molde do
  `isaCloudUnsupervise:` (mesmo `command/form`, atualizar os círculos no sucesso).
- Erros: `isaCloudCircleErrorText` já cobre `not-guardian`/`not-supervised`/`supervised`; nó
  desconhecido (`item-not-found` ou `feature-not-implemented` sem elemento específico) → texto
  "não disponível neste servidor" **só nesta ação**.
- `CirclesView.swift`, menu do membro (onde estão "Remove supervision", "Transfer supervision" e o
  link de senha): "Delete account" em vermelho (`role: .destructive`), só para a dona e só com
  `supportsSupervision()`.
- Confirmação: `.alert` com `TextField` (iOS 16+), botão "Delete" desativado até o texto bater
  com o nome de usuário (sem diferenciar maiúsculas, sem espaços nas pontas). **Um `.alert` por
  vez** na view (já existem outros no membro: usar o mesmo padrão de estado opcional).
- Sucesso: aviso "Account deleted." e recarregar os círculos (o membro some).
- Textos em `isaCloud/localization/pt-BR.lproj/Localizable.strings`; `CHANGELOG.md` e
  `CHANGELOG-USERS.md` (ex.: "🗑️ Quem cuida de uma conta supervisionada agora pode excluí-la direto
  pelo app, com uma confirmação para não ter engano.").
- Testes: unitário da comparação do nome; no `.dev`, caso 27 com uma conta supervisionada de
  teste criada pelo link (e excluída por este fluxo no fim).

## 3. Android (`policorp/isaCloud`)

- `CircleManager.deleteSupervised(jid)` pelo mesmo `command()/form()` do `unsupervise` (refresh
  no sucesso).
- `CircleDetailsActivity`: "Excluir conta" no menu do membro supervisionado, para a dona, ao lado de
  "Tirar supervisão"/"Passar supervisão"/"Troca de senha", com `isSupervisionSupported()`.
- Diálogo com `EditText` e botão "Excluir" ativo só com o nome de usuário certo; sobrevive à
  rotação.
- `CircleErrorText`: mesmo texto de "não disponível neste servidor" só para esta ação.
- Strings en/pt-BR em `strings_circles.xml`; changelogs; caso 27.
- Junto: levar a correção do marcador (seguir o servidor a cada leitura dos círculos), senão a conta
  com supervisão tirada continua presa no Android.

## Estado do servidor (11/12/2026)

- Comando implementado em `mod_isacloud_supervision.lua` (sem commit, sem implantação); teste no
  Docker com 185 de 185 etapas (etapa D) e os círculos com 277 de 277.
- O `delete_user` do Prosody 13 apaga todos os stores da conta (storage `internal`: roster, vCard,
  PEP/OMEMO, MAM, offline, private).
- **Pendência:** os arquivos enviados pela conta (`mod_http_file_share`) **não** são apagados: ficam
  acessíveis pelo link até expirarem (15 dias nos domínios principais). Apagar exige mexer no
  `mod_http_file_share` (exclusão dos envios de uma conta) ou uma API dele.

## Ordem

1. Servidor (com os testes do Docker) e implantação nos domínios principais.
2. iOS e Android em paralelo, mesma versão de textos.
3. Caso 27 cruzado: dona no iOS excluindo conta logada no Android, e o contrário.

## Fora do escopo

- Prazo de carência / desfazer (pode vir depois, se a confirmação não bastar).
- Pedido de exclusão vindo da própria conta supervisionada.
- Página web de exclusão para a responsável (avaliar se a Play pedir um caminho fora do app).
