# Análise: caminhos para acabar com os `0xdead10cc`

**Data:** 07/12/2026
**Estado:** análise, nada implementado
**Objetivo:** decidir se seguimos corrigindo os `0xdead10cc` um a um ou se mudamos o desenho que
os provoca. Inclui a comparação com a extensão de notificação do Fluux
(`~/projects/js/fluux-messenger`).

## Resumo

- Os `0xdead10cc` são a maior família de crashes do registro: 18 das 45 entradas de
  `docs/analises-crashes.md` (a C05 sozinha junta 13 relatórios dos builds 36 a 81).
- Todos nascem de uma escolha herdada do Monal: a extensão de notificação é um cliente XMPP
  completo e divide com o app a sessão, o OMEMO e o banco, que por isso ficam no grupo compartilhado
  (App Group). O iOS mata quem é suspenso segurando trava em arquivo desse grupo.
- Correções pontuais reduzem, mas não acabam com o problema: cada uma fecha uma porta e a janela
  continua aberta.
- **Recomendação:** caminho C, a extensão passiva como a do Fluux, com o conteúdo vindo cifrado no
  push e o banco no container privado do app. É o único que elimina as três classes de uma vez. O
  custo é um projeto grande, com perdas de produto que precisam de decisão (ver "Perguntas para
  decidir"). Enquanto isso, seguir com as correções pequenas (caminho A), começando pelo C45.

## A regra que o iOS cobra

Em segundo plano, o app pode ser suspenso a qualquer instante. Se nesse momento ele segurar uma
trava (`flock`, `fcntl` ou trava do SQLite) num arquivo do container compartilhado, o
`runningboardd` o mata com `0xdead10cc`. A pilha do relatório mostra onde cada thread estava, não
quem pegou a trava; por isso muitos relatórios parecem "só do iOS".

O app tem dois avisos para soltar a trava antes da suspensão: o `expirationHandler` da tarefa de
fundo e o fim da background task do UIKit. Os registros mostram três formas de isso falhar:

| Como falha | Caso |
|---|---|
| O aviso nunca chega: a tarefa foi cancelada antes de o app rodar | C45 |
| O aviso chega tarde: CPU e disco estrangulados no papel *Background* | C43 |
| O aviso chega com a thread principal ocupada e o desligamento não roda a tempo | C28, C45 (05/12 18:25) |

O iOS não garante nenhum dos dois avisos. Por isso nenhuma correção feita só no lado do app
fecha a janela por completo.

A trava só conta no container compartilhado. Uma trava em arquivo do container privado do app não
dispara o `0xdead10cc`: o NetNewsWire resolveu o mesmo problema tirando o banco do grupo
compartilhado ([Brent Simmons, 2020](https://inessential.com/2020/02/13/how_we_fixed_the_dreaded_0xdead10cc_cras);
ver também [Michael Tsai, 2025](https://mjtsai.com/blog/2025/05/15/sqlite-databases-in-app-group-containers-dont/)).

## O que o app guarda no grupo compartilhado hoje

| Arquivo | Quem usa | Para quê |
|---|---|---|
| `sworim.sqlite` (com `-wal` e `-shm`) | app, extensão de notificação, extensão de compartilhar | tudo: contas, estado da sessão XMPP (`account.state`), OMEMO, mensagens, contatos |
| `ipc.sqlite` | app e extensão de notificação | mensagens entre processos (`Monal.disconnectAll` e outras) |
| `locks/MainApp`, `locks/NotificationServiceExtension` | `MLProcessLock` (`flock`) | um processo saber se o outro está com as contas ativas |
| `Library/logs` | os dois | `.rawlog` e log longo |
| preferências (`MonalUserDefaults` com `kAppGroup`) | todos | configurações |
| `documentCache` | app e extensões | arquivos de mídia |

A extensão de compartilhar só grava o pedido de envio (`addShareSheetPayload`) e lê contatos. Quem
amarra tudo é a extensão de notificação: ao receber um push ela pega o `locks/NotificationServiceExtension`,
chama `connectIfNecessary` (`NotificationService.m:442`), retoma a sessão do Stream Management com o
estado que o app gravou, processa os stanzas, decifra OMEMO, grava no banco e desconecta. Também é
ela que vê o pedido de chamada e avisa o CallKit (`NotificationService.m:207`).

## As três classes de `0xdead10cc`

| Classe | Casos | Arquivo travado |
|---|---|---|
| Banco do app | C03, C04, C05, C20, C25, C28, C33, C35, C41 | `sworim.sqlite`: transação aberta (salvar estado, processar stanza, desligar) quando o iOS suspende |
| Trava `MainApp` | C21 (em parte), C32 (provável), C36, C43, C45 | `locks/MainApp`: o app acordou em segundo plano, pegou a trava e foi suspenso antes de soltar |
| Extensão de notificação | C02, C29, C34, C38 (e o C10, check-in timeout, e o "New Message?") | trava do banco ou `locks/NotificationServiceExtension` quando a extensão estoura os 30 s |

Ficam fora desta análise os `abort` (C37, C39, C40, C42, C44 e outros) e os `0x8BADF00D` (C06, C11,
C17), que não vêm de trava presa.

## Os quatro caminhos

### A. Manter o desenho e seguir corrigindo (o que fazemos hoje)

Cada caso novo ganha uma correção no ponto onde a trava ficou presa: timer armado antes (C43),
salvamento na fila certa (C28), aviso fora da trava (C41) e, agora, o C45.

- **Elimina:** o caso corrigido.
- **Custo:** pequeno por caso.
- **Limite:** a janela continua. Cada correção depende de um aviso que o iOS não garante (tabela
  acima), e cada caminho novo de segundo plano reabre o risco.
- **Upstream:** mudanças pequenas, merges fáceis.

Uma auditoria ajudaria a achar os pontos vulneráveis antes do crash, sem esperar relatório:
mapear cada entrada em segundo plano (os `MLProcessLock lock` de `MonalAppDelegate.m` na abertura,
no primeiro plano, no BGProcessing, no BGRefresh e no push), as esperas que prendem a thread
principal (`unfreeze`, `disconnectAll`, `@synchronized(self)`, `waitForRemoteTermination`, gravação
da IPC) e o trabalho feito dentro de transação. O teste seria no `.dev` com
`_simulateLaunchForTaskWithIdentifier` e `_simulateExpirationForTaskWithIdentifier` pelo Xcode, mais
troca de rede no meio.

### B. Trocar a trava `MainApp` por uma conversa pela IPC

A extensão pergunta pela IPC (notificação Darwin) se o app está com as contas ativas, e o app
responde. Um app suspenso não responde, que é exatamente o comportamento certo. Sem `flock`, a
classe da `MainApp` some.

- **Elimina:** a classe `MainApp` (C36, C43, C45 e parecidos).
- **Não elimina:** a classe do banco e a da extensão, porque o banco continua compartilhado.
- **Custo:** médio. O `MLProcessLock` é pequeno, mas a coordenação é o ponto mais delicado do app: se
  a pergunta falhar e os dois processos acharem que estão sozinhos, conectam juntos a mesma conta e
  podem corromper o estado do Stream Management e do OMEMO.
- **Upstream:** mexe em `MLProcessLock`, `MonalAppDelegate` e `NotificationService`, todos do Monal.

### C. Extensão passiva, como a do Fluux

A extensão de notificação deixa de ser cliente XMPP. Ela só monta a notificação com o que vem no
push e com um "retrato" pequeno que o app grava em JSON no grupo compartilhado (nomes, conversas
silenciadas e arquivadas, círculos, contagem para o badge). É o que o Fluux faz: a extensão dele
não se conecta nem decifra nada, lê arquivos JSON gravados de uma vez (`.atomic`) e usa `flock`
só por milissegundos em volta de uma gravação pequena, com `defer` para soltar
(`plugins/push/ios/Sources/NotificationAvatars/SharedBadge.swift`, `plugins/widgets/ios/Sources/UnreadList.swift`).

Sem a extensão como cliente, nada mais precisa ser dividido ao vivo:
- o banco vai para o container privado do app;
- a `MainApp`, a `ipc.sqlite` e o `MLProcessLock` deixam de existir;
- o OMEMO fica só com o app (fim do "acoplamento duro" do ratchet que o documento do Fluux descreve
  em `docs/2026-10-08-ios-native-proxy-and-extension-design.md`).

**O texto da notificação tem que vir no push.** Hoje o caminho é Prosody → `mod_cloud_notify` com o
nosso `mod_cloud_notify_quiet` → fpush → APNs, e o fpush manda o alerta sem conteúdo
(`docs/analise-alerta-decidido-pelo-servidor.md`). Para a extensão ter o que mostrar:
- o app, ao ligar o push, entrega ao servidor uma chave própria do aparelho;
- o servidor cifra remetente e texto com essa chave e manda dentro do push; a APNs e o fpush só veem
  o bloco cifrado;
- a extensão decifra com a chave guardada no keychain compartilhado.

Existe um módulo da comunidade para isso, o `mod_cloud_notify_encrypted` (formato do Siskin, usado
pelo app iOS do Snikket). **A conferir:** se funciona no Prosody 13 com o nosso quiet e o que o
fpush precisa para repassar o bloco cifrado.

- **Elimina:** as três classes. O app ainda acorda em segundo plano (BGRefresh, push silencioso) e
  ainda abre transações, mas num arquivo do container privado o iOS não mata por isso.
- **Custo:** grande, em várias frentes (servidor, fpush, extensão, migração do banco, chamadas).
- **Upstream:** a extensão e a coordenação entre processos passam a ser nossas. Os merges do Monal
  nesses arquivos vão dar conflito sempre; o resto do app não muda.

### D. Extensão ainda conectando, mas com banco próprio

A extensão continua cliente XMPP, com um banco só dela no grupo compartilhado, e o app importa o que
ela gravou.

- **Problema:** o que prende app e extensão não é o arquivo, é o estado que os dois usam ao vivo: os
  contadores do Stream Management e o ratchet do OMEMO. Com dois bancos, seria preciso um protocolo
  para passar esse estado de um lado para o outro a cada push, com o mesmo risco de corrupção do
  caminho B e ainda mais código.
- **Elimina:** a classe do banco do app (se o banco principal for para o container privado). A
  trava da extensão e a coordenação continuam.
- **Não recomendo:** dá mais trabalho que o C e resolve menos.

## Comparação

| | A. Corrigir caso a caso | B. IPC no lugar da `MainApp` | C. Extensão passiva | D. Banco da extensão |
|---|---|---|---|---|
| Classe do banco do app | reduz | não | **elimina** | elimina |
| Classe da `MainApp` | reduz | **elimina** | **elimina** | não |
| Classe da extensão | reduz | não | **elimina** | não |
| Tamanho | pequeno por caso | médio | grande | grande |
| Risco de regressão | baixo | alto (coordenação) | médio (migração, chamadas) | alto (sincronizar estado) |
| Perdas de produto | nenhuma | nenhuma | ver abaixo | nenhuma |
| Atrito com o Monal | baixo | médio | alto na extensão | alto |

## O que o caminho C muda para quem usa

| Hoje | Com a extensão passiva |
|---|---|
| A notificação mostra a mensagem, inclusive OMEMO (a extensão decifra) | Mensagem sem OMEMO: igual, com o texto que o servidor cifrou para o aparelho. Mensagem com OMEMO: só o remetente ("🔒 Mensagem de Fulano") |
| Contas em servidores de fora: a extensão conecta e mostra o texto | Só "Nova mensagem", a não ser que o servidor de fora tenha o módulo e a configuração |
| Ao abrir o app, o que a extensão já baixou está no banco | O app busca ao abrir (catch-up do MAM ou retomada da sessão); pode levar alguns segundos a mais |
| Chamada: a extensão vê o pedido e avisa o CallKit | O servidor marca a chamada no push e a extensão avisa o CallKit com esses dados; o app conecta quando a pessoa atende |
| Badge contado pelo banco | Badge contado pelo retrato JSON que o app mantém (como no Fluux) |
| Silenciados, arquivados e círculos decididos pelo banco | Decididos pelo retrato JSON; o app regrava o retrato sempre que essas listas mudam |

O Android e a Web não mudam: o push cifrado vale só para os aparelhos iOS que entregarem a chave.

## Perguntas para decidir

1. **OMEMO:** aceitar notificação só com o remetente nas mensagens cifradas de ponta a ponta?
2. **Contas de outros servidores:** aceitar "Nova mensagem" sem texto para elas?
3. **Abertura do app:** aceitar alguns segundos de busca ao abrir, em vez de mensagens já gravadas?
4. **Chamadas:** a marca de chamada no push vem do nosso servidor; contas de fora deixariam de tocar
   com o app fechado? (A conferir no desenho: talvez o push silencioso acorde o app para isso.)
5. **Upstream:** aceitar que a extensão e a coordenação entre processos deixem de acompanhar o Monal?

## Se o caminho C for escolhido: etapas

Cada etapa se sustenta sozinha e pode ir para produção antes da seguinte.

1. **Servidor e fpush:** push com conteúdo cifrado para o aparelho (conferir o
   `mod_cloud_notify_encrypted` no Prosody 13 e o repasse no fpush; testar no Docker local, sem o
   `guest.isacloud.cc`). O app passa a entregar a chave ao ligar o push. Nada muda na extensão ainda;
   medir quantos pushes chegam com conteúdo.
2. **Retrato JSON:** o app grava no grupo compartilhado os nomes, os silenciados, os arquivados, os
   círculos e o badge, de forma atômica. A extensão atual pode já ler dali, sem mudar o resto.
3. **Extensão passiva atrás de um interruptor:** com o interruptor ligado, a extensão monta a
   notificação só com o push e o retrato, sem conectar. Testar no `.dev` por alguns dias, lado a lado
   com o modo atual.
4. **Chamadas:** o servidor marca o pedido de chamada no push, e a extensão passiva avisa o CallKit.
   Testar com o Android e a Web chamando.
5. **Sair do grupo compartilhado:** com o modo passivo validado, mover `sworim.sqlite` (com `-wal` e
   `-shm`) para o container privado na abertura do app, com o app sozinho e o banco fechado; a
   extensão de compartilhar passa a gravar o pedido em arquivo JSON atômico, como o Fluux; remover
   o `MLProcessLock`, a `ipc.sqlite` e a espera pela extensão nos caminhos de segundo plano. A
   migração precisa de volta atrás testada: é o único passo que pode perder dados.

Até a etapa 5, os `0xdead10cc` continuam possíveis. Por isso o caminho A segue valendo nesse meio
tempo.

## Próximos passos sugeridos

1. Fazer a correção pequena do C45 (caminho A), que vale para qualquer escolha.
2. Responder às perguntas acima.
3. Se o caminho C for o escolhido: começar pela conferência do servidor (etapa 1), que é só leitura e
   teste no Docker local e decide se o resto é viável.
