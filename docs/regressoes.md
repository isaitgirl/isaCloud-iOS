# Regressões do isaCloud para iOS

Erros que já funcionavam e voltaram a falhar, por mudança nossa ou vinda do Monal. Cada entrada diz o sintoma, a causa, a correção, como perceber se voltou e como evitar. Crashes ficam em [analises-crashes.md](analises-crashes.md); as decisões, em [decisoes.md](decisoes.md). O Android e a Web têm o próprio `docs/regressoes.md`, no repositório do isaCloudMessenger.

## Resumo

| Regressão | Entrou | Saiu | Origem |
|---|---|---|---|
| [Identidade OMEMO nova a cada início do app, em instalação nova](#identidade-omemo-nova-a-cada-início-do-app-em-instalação-nova) | build 100 (09/11/2026) | build 159 (24/12/2026), a validar | Monal (`23225aa3c`) |
| [Aviso falso de mensagem que não abriu em Notas para si mesmo](#aviso-falso-de-mensagem-que-não-abriu-em-notas-para-si-mesmo) | build 142 (02/12/2026) | build 159 (24/12/2026), a validar | isaCloud (`59be2b7ad`) |
| [Toda mensagem OMEMO recusada no envio](#toda-mensagem-omemo-recusada-no-envio) | build 155 (18/12/2026) | build 156 (18/12/2026) | isaCloud |

## Identidade OMEMO nova a cada início do app, em instalação nova

- **Sintoma:** a lista de aparelhos OMEMO da conta cresce sem parar (num caso real, de 10 para mais de 46 em cinco dias). Os contatos veem "aparelhos" novos na mesma conversa, algumas mensagens não abrem e cada abertura do app faz login completo em vez de retomar a sessão.
- **Quem é afetado:** quem instalou do zero, ou apagou e reinstalou, do build 100 em diante. Quem veio de um build até o 99 e só atualizou não é afetado.
- **Causa:** duas peças que só falham juntas.
  1. O app guarda o id do aparelho em `flags.device_id`. Se ele difere do atual, `DataLayerMigrations.m` entende que o banco foi restaurado em outro aparelho, apaga as chaves OMEMO (`signalIdentity`, `signalContactSession`, `signalPreKey`, `signalSignedPreKey`) e invalida o estado das contas. O id era gravado com `UPDATE`, que não faz nada se a linha não existe.
  2. A linha era criada pelo degrau 5.305 da escada do Monal. O commit `23225aa3c` do Monal ("Add snikket migration template", 07/11/2026) trocou o banco modelo `Monal/sworim.sqlite`: antes ele nascia na versão 5.301 e passava por esse degrau; agora nasce na 7.013, pula o degrau e não traz a linha.

  Resultado: o id nunca era gravado, e **cada início de processo** (app, extensão de notificação e extensão de compartilhar) apagava as chaves de novo.
- **Por que passou despercebida:**
  - No merge de 09/11/2026 vimos o banco modelo novo e o consideramos inofensivo, por só ser copiado em instalação nova. Era justamente ali que estava o problema.
  - O `.dev` não mostra o defeito: a checagem é desligada com APNS sandbox (`isSandboxAPNS`).
  - Os aparelhos de quem testa têm bancos antigos, que já tinham a linha.
  - No build 155 tratamos o sintoma: a identidade nova passou a ser gravada na hora, mas era apagada no início seguinte.
- **Correção:** o id passa a ser gravado mesmo quando a linha não existe. Quem já foi afetado ganha um último aparelho novo e depois para. A migração 15 do isaCloud cria também a linha `autodecrement~message_history`, que falta no mesmo modelo. O teste `IsaCloudFreshInstallDatabaseTests` usa o banco modelo real.
- **Como perceber se voltou:** no log, `Device id has changed ((null) --> …)`. O `(null)` indica que a linha não existe. Ela pode aparecer uma vez, no primeiro início depois de instalar; em mais de um início, a regressão voltou. O normal é `Device id not changed`. `Created new omemo identity` em inícios seguidos é o mesmo sinal.
- **Como evitar:** seguir "Banco modelo do Monal" na lista de conferência de [build-e-branches.md](build-e-branches.md), em todo merge que mude `Monal/sworim.sqlite` ou a escada de migrações.
- **Em uso real (24/12/2026):** no iPhone que mostrou o defeito, a lista cresceu até 80 aparelhos no build 158. Com o 159 e a lista limpa, ficou em 1: as mensagens voltaram a abrir e nenhum aparelho novo nasceu depois de a pessoa fechar e abrir o app duas vezes. **Pendência de teste nosso:** notificação recebida com o app dele fechado (a Isadora acompanha com a pessoa) e instalação do zero pelo TestFlight.
- **Sintoma com o app aberto:** cada notificação inicia a extensão, que apagava as chaves; o app continuava cifrando com a identidade que tinha na memória, e quem recebia via `Bad Mac` e não abria nada.
- **Para quem foi afetado:** instalar o build corrigido, conferir que a lista parou de crescer e só então usar Ajustes → Sobre → Logs e diagnóstico → "Aparelhos da sua conta" → "Remover aparelhos antigos…" (a partir do próximo build; antes, o caminho era Depuração → "Limpar outros aparelhos OMEMO…").

## Aviso falso de mensagem que não abriu em Notas para si mesmo

- **Sintoma:** a mensagem enviada do Android para a própria conta aparece no iPhone, seguida de "Uma mensagem não pôde ser aberta neste aparelho".
- **Causa:** a mesma mensagem chega em duas cópias, a de sincronização (carbon) e a entrega direta. A segunda não decifra de novo (`Duplicate Message` no libsignal), o que é normal. O commit `59be2b7ad` ("OMEMO sem avisos") passou a mostrar o aviso para toda mensagem 1:1 com conteúdo que não decifra e deixou de tratar a cópia repetida à parte.
- **Correção:** a cópia repetida é ignorada quando a mensagem, ou a original no caso de uma edição, já está na conversa. Se não estiver, o aviso continua, porque pode ser perda real. A migração 14 apaga os avisos já gravados na conversa da conta consigo mesma.
- **Como perceber se voltou:** no log, `Duplicate Message` seguido de `discreet line added`. O esperado é `repeated copy of OMEMO message … already in the chat`.
- **Como evitar:** ao mudar o que acontece quando a decifragem devolve `nil`, separar os casos: cópia repetida, transporte de chave, mensagem deste aparelho e falha real.

## Toda mensagem OMEMO recusada no envio

- **Sintoma:** no build 155, toda mensagem cifrada ficava com erro e "Enviar novamente".
- **Causa:** a proteção contra mensagem sem chaves contava os `<key>` com `find:@"header/key"`, que não acha nada num envelope montado localmente (os `<key>` não herdam o namespace).
- **Correção:** build 156, no mesmo dia: a contagem percorre os filhos do envelope. Teste em `IsaCloudOmemoEnvelopeTest`.
- **Como perceber se voltou:** no log, `refusing to send` com `keys for own devices: 0`.
- **Como evitar:** antes de enviar um build que mexe em OMEMO, mandar uma mensagem cifrada de um aparelho real.
