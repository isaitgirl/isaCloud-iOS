# Instruções para o agente do Android: conta supervisionada

Documento para o agente (ou a pessoa) que for implementar a **conta supervisionada** no isaCloud Android (`isaCloudMessenger`, fork do Conversations). É a continuação dos círculos: **implemente antes os círculos** (`docs/guia-circulos-android.md`), porque tudo aqui se apoia neles.

- **Contrato:** `docs/contrato-circulos.md`, **seção 13**, no repositório do iOS. Na dúvida, o contrato manda.
- **Porquês das decisões:** `docs/analise-menores-circulos.md`, no repositório do iOS.
- **Servidor:** `mod_isacloud_supervision` em `isacloud-custom-plugins` (pasta `supervision/`, README com o que ele faz).

**Estado em 05/12/2026:** o servidor está em produção na srv-01 (os 7 domínios com círculos, entre eles `isacloud.im`), com métricas. **O iOS está pronto** (PR 115, mesclado na `isaCloud`): use-o como referência de comportamento e para testes cruzados. As observações deste guia marcadas "(visto no iOS)" vêm dessa implementação. O iOS ainda não começou a parte do app (fase 2); este guia vale como especificação para os dois. **Android e iOS saem no mesmo dia**, como nos círculos.

## 1. O que é, em uma frase

A dona de um círculo cria, pelo convite por link, a conta de uma criança; essa conta só conversa com as pessoas e as salas dos seus círculos, e a dona vira a responsável por ela. O servidor faz a trava; o app mostra o estado, esconde o que não vale e trata os erros com textos claros.

## 2. Regras de produto (decididas em 04/12/2026, não mudar)

1. A conta só vira supervisionada **na criação**, pelo convite por link do círculo. Conta que já existe nunca vira.
2. Só a **dona do círculo** cria convite supervisionado, e ela vira a **responsável**.
3. **Sem data de término:** dura até a responsável tirar (ou a administração, em caso de abuso).
4. Só a responsável põe a conta supervisionada em **outro círculo**.
5. A conta supervisionada **não pode** sair do círculo de origem nem apagar a própria conta. Pode trocar a senha e sair dos outros círculos.
6. O **selo "Supervisionada"** é visto por todos do círculo.
7. Fora dos círculos, só fala com a lista fixa do servidor (hoje `reports@isacloud.im`).
8. Não prometer o que não existe: links abertos fora do app (conferência Galene, sites) não são controlados. A responsável **pode** ter acesso à conta (decidido em 06/12/2026): ela gera o link de troca de senha e, com a senha nova, pode entrar na conta; as mensagens antigas cifradas com OMEMO continuam fechadas para um aparelho novo.
9. Toda mudança no `CHANGELOG.md` vem com a linha no `docs/CHANGELOG-users.md` (tom simpático, um emoji no começo, sem jargão).

## 3. Protocolo (resumo da seção 13 do contrato)

### 3.1 Descoberta

Feature `urn:xmpp:isacloud:circle:0#supervision` no disco#info do domínio da conta (o mesmo pedido que já traz `urn:xmpp:isacloud:circle:0`). **Sem ela, nada de supervisão aparece.** Guarde o resultado junto da feature dos círculos (`DiscoManager`).

**Cuidado com a retomada de sessão (visto no iOS):** uma sessão retomada (Stream Management) não pergunta de novo o disco#info do servidor; o app usa a lista salva. Quem tinha sessão salva antes de o servidor anunciar `#supervision` nunca vê a opção até abrir uma sessão nova. No iOS isso foi resolvido com um número de "geração" salvo junto do estado: estado de geração menor abre uma sessão nova uma vez. No Conversations, confira se o disco#info do servidor (e o cache por caps) é refeito depois de uma retomada; se não for, garanta uma consulta nova quando o app passar a ler essa feature. **Teste com uma conta que já tinha sessão antes de instalar a versão nova**, não só com instalação limpa.

### 3.2 Criação

No formulário do `#invite`, o campo booleano `supervised` (`true`). O resto do convite é igual (mesmos campos de resposta, mesma tela de QR/link).

**Link do convite supervisionado (desde 07/12/2026):** o servidor acrescenta `;isacloud-supervised=1` ao `uri` (ex.: `xmpp:isacloud.im?register;preauth=TOKEN;isacloud-supervised=1`), no `#invite`, no QR e na página do convite. **Use esse parâmetro para saber, antes do cadastro, que a conta é supervisionada** (seção 4.4). Se o Android hoje detecta isso de outro jeito, troque por este sinal, para os dois apps usarem o mesmo. Contrato: seções 13.2 e 13.8.

### 3.3 Leitura

No `<member>` da leitura dos círculos:
- `supervised='true'`: a pessoa é supervisionada (mostrar o selo);
- `guardian='jid'`: só aparece no **próprio** membro, quando quem lê é a conta supervisionada.

**A própria conta é supervisionada** quando o seu `<member>` tem `supervised='true'` em qualquer círculo. Derive isso no `CircleManager` a partir da leitura e guarde no mesmo cache dos círculos (vale offline e depois de retomada de sessão).

### 3.4 Comandos

| Comando | Quem | Campos |
|---|---|---|
| `urn:xmpp:isacloud:circle:0#unsupervise` | a responsável atual | `jid` |
| `urn:xmpp:isacloud:circle:0#transfer-supervision` | a responsável atual | `jid`, `guardian` |
| `urn:xmpp:isacloud:circle:0#reset-password` | a responsável atual | `jid` (devolve `reset-url` e `expire`) |

Mesmo caminho dos comandos dos círculos (`AdHocCommandsManager.commandComplete`).

**Como a responsável sabe que é ela?** A leitura não diz `guardian` para os outros membros. Regra no app: mostrar as ações para a **dona** do círculo em cada membro supervisionado; se não for a responsável, o servidor devolve `<not-guardian/>` e o app mostra o texto. (A responsável é sempre a dona que convidou, até alguém passar a supervisão.)

### 3.5 Erros

Os textos estão na tabela da seção 13.6 do contrato. Elementos específicos (namespace dos círculos) que o servidor manda: `supervised`, `not-guardian`, `not-supervised`, `guardian-not-in-circle`, `guardian-supervised` e `same-guardian`. **Para todos eles, mostre o `<text>` do servidor** (já vem em pt-BR). Atenção ao mapeamento genérico de `forbidden` dos círculos ("Só quem administra o círculo…"): ele tem de vir **depois** desses casos, senão engole o texto do servidor (visto no iOS). Dois pontos de atenção:
- `forbidden` + `<supervised/>` cobre vários casos (não pode convidar, não pode sair do círculo de origem, não pode virar admin…). **Mostre o `<text>` do servidor**, que já vem em pt-BR e explica o caso; só sem `<text>` use "Esta conta é supervisionada e não pode fazer isso."
- **Mensagem recusada:** quando a conta supervisionada manda mensagem para fora dos círculos, chega um `<message type='error'>` com `policy-violation` + `<supervised/>`. Marque a mensagem como falha (o `MessageParser` já trata erro de mensagem) e mostre "Esta conta só conversa com as pessoas dos seus círculos." no lugar do texto genérico de erro. Presença e entrada em sala recusadas chegam com o mesmo erro: na entrada em sala, mostre o mesmo texto.

## 4. Comportamento esperado

### 4.1 Para a dona (quem convida)

- No convite por link do círculo, **só para a dona** e só com a feature: uma opção "Conta supervisionada (para crianças)", desligada por padrão, com a explicação "Esta pessoa só vai conversar com quem está nos seus círculos. Você será a responsável pela conta." Ligada, o `#invite` vai com `supervised = true`. **A escolha vem antes de criar o convite** (visto no iOS): se a tela gera o link ao abrir, para a dona mostre primeiro a opção e um botão "Criar convite", e só então chame o `#invite`; para admin e membro, o fluxo continua igual (gera ao abrir).
- Admin e membro não veem a opção.

### 4.2 Para todos do círculo

- Na lista de membros do círculo, o selo **"Supervisionada"** ao lado do nome (pílula discreta, mesmo estilo das etiquetas).
- Para membro supervisionado, **esconder** "Tornar administrador", "Remover administrador" e "Transferir o círculo" (o servidor recusa).
- Para a dona, num membro supervisionado: "Tirar supervisão" (com confirmação: "A conta de {nome} vai poder conversar com qualquer pessoa. Continuar?") e "Passar supervisão" (escolher outra pessoa do círculo; sem confirmação extra). Ofereça só quem **não é supervisionado** e **não é a própria dona**; sem ninguém para oferecer, esconda a ação.
- Para a dona, num membro supervisionado, também "Gerar link para trocar a senha": chama `#reset-password` e mostra o link como a tela de convite ("Compartilhar" e "Copiar"), com a validade e o aviso "Ao trocar a senha, a conta sai de todos os aparelhos." Serve para quando ninguém sabe a senha (por exemplo, gerada sozinha no cadastro) ou para entrar em outro aparelho.

### 4.3 Para a própria conta supervisionada

- Em Configurações (ou no topo da tela da conta), uma linha fixa: **"Conta supervisionada, responsável: {nome ou jid da responsável}"** (mesmo texto do iOS, que mostra essa linha no topo da lista de círculos; sem `guardian` no cache, só "Conta supervisionada").
- **Esconder:** "Adicionar contato", "Criar grupo", "Entrar em canal" e a busca de canais, "Convidar para o isaCloud" (`EasyOnboardingInviteActivity`), "Criar círculo" (também no estado de lista vazia), "Convidar" (círculo e sala; na tela do círculo, a seção de convites inteira: link e contato existente) e "Apagar conta". O iOS, por enquanto, só esconde o que está nas telas de círculos; o resto vem depois.
- **Manter:** conversar, mandar arquivos, ligações com quem é do círculo, trocar a senha, sair de círculos que não são o de origem (o app não sabe qual é a origem; se for, o servidor recusa e o app mostra o texto).
- Endereço colado ou link `xmpp:` de fora: deixar tentar, o servidor recusa e o app mostra o texto da seção 3.5.

### 4.4 No cadastro pelo link supervisionado (senha automática)

Com `isacloud-supervised=1` no link (vale para o link aberto pelo navegador, pela página do convite e para o QR lido pelo app; confira todos os caminhos que chegam à tela de cadastro, como o `UriHandlerActivity` e o leitor de QR):

- gere uma senha forte (o iOS usa 24 caracteres de um alfabeto sem `I`, `l`, `O`, `0`, `1`, com `SecureRandom`) e use-a no registro;
- **não mostre campo de senha**, nem desativado: o Android/Autofill pode oferecer salvar a senha num gerenciador. No lugar, uma linha com cadeado "Senha: ••••••••••" e, embaixo, "Criada automaticamente. Quem cuida da conta pode gerar um link para trocá-la.";
- antes de registrar, se a senha contiver o nome de usuário escolhido (sem diferenciar maiúsculas), sorteie outra: a política de senha do servidor recusa;
- confira que nenhuma tela da conta (editar conta, trocar senha) mostra a senha atual dessa conta;
- sem o parâmetro, o cadastro é o de sempre.

Ninguém sabe a senha; para trocar, a responsável gera o link (`docs/guia-link-senha-supervisao-android.md`).

## 5. Implementação sugerida (por partes, cada uma testável)

1. **Descoberta:** a feature `#supervision` no `DiscoManager`/`CircleManager`.
2. **Modelo e cache:** atributos `supervised` e `guardian` no modelo do membro; `isSelfSupervised()` e `getGuardian()` no `CircleManager`, a partir do cache.
3. **Convite:** a opção na tela de convite do círculo (só dona) e o campo no formulário.
4. **Membros:** selo, ações escondidas e as duas ações da dona.
5. **Conta supervisionada:** a linha em Configurações e as entradas escondidas (seção 4.3). Procure os pontos pelo nome: `StartConversationActivity` (menu e FAB), `EasyOnboardingInviteActivity`, a tela de conta (`EditAccountActivity`) e as telas de círculo.
6. **Erros:** os textos da seção 3.5, inclusive a mensagem marcada como falha.
7. **Textos e changelogs.**

## 6. Textos (pt-BR)

| Onde | Texto |
|---|---|
| Opção no convite | Conta supervisionada (para crianças) |
| Linha no cadastro supervisionado | Senha: •••••••••• |
| Explicação no cadastro supervisionado | Criada automaticamente. Quem cuida da conta pode gerar um link para trocá-la. |
| Explicação da opção | Esta pessoa só vai conversar com quem está nos seus círculos. Você será a responsável pela conta. |
| Selo | Supervisionada |
| Linha da conta | Conta supervisionada, responsável: {nome} (sem responsável: "Conta supervisionada") |
| Botão no convite (só dona) | Criar convite |
| Ação | Tirar supervisão |
| Confirmação | A conta de {nome} vai poder conversar com qualquer pessoa. Continuar? |
| Ação | Passar supervisão |
| Ação | Gerar link para trocar a senha |
| Aviso no link | Ao trocar a senha, a conta sai de todos os aparelhos. |
| Erro de conversa | Esta conta só conversa com as pessoas dos seus círculos. |
| Changelog para usuários (sugestão) | 🧒 Contas supervisionadas: crie a conta das crianças e deixe que conversem só com a família. |

## 7. Testes

O servidor já está em produção desde 04/12/2026. Use as contas de teste de `isacloud.im` (poli, poli2, pipoca, luneta, pompom; senhas fora do repositório) e crie uma conta supervisionada nova pelo link; ao terminar, tire a supervisão e apague a conta de teste. Para testar sem mexer na produção, há o Prosody em Docker do `isacloud-custom-plugins/supervision/teste/` (`./run.sh` com `KEEP=1` deixa o container de pé na porta 15295; as contas e o roteiro estão no `cenario.cjs`). **Não use o `guest.isacloud.cc`.**

Roteiro: os casos 17 a 24 da seção 13.7 do contrato, iguais no iOS. Testar também: app reaberto offline (a linha "Conta supervisionada" vem do cache), retomada de sessão, e uma conta supervisionada que sai de um círculo que não é o de origem (as conversas com quem era só daquele círculo passam a falhar com o texto da seção 3.5).

## 8. Fora do escopo (agora)

- Transformar uma conta existente em supervisionada (decidido que não).
- Qualquer mudança no servidor. Se o app precisar de algo que o contrato não tem (por exemplo, saber qual é o círculo de origem), pare e registre a dúvida; o contrato muda nos três lados juntos.

## 9. Pronto quando

- [ ] Sem a feature `#supervision`, nada de supervisão aparece.
- [ ] A dona cria convite supervisionado; admin e membro não veem a opção.
- [ ] Selo para todos do círculo; ações de tirar e passar supervisão para a dona.
- [ ] Conta supervisionada com a linha da responsável e as entradas escondidas da seção 4.3.
- [ ] Mensagem para fora marcada como falha com o texto certo; erros com o `<text>` do servidor.
- [ ] Strings pt-BR, `CHANGELOG.md` e `docs/CHANGELOG-users.md`.
- [ ] Os casos 17 a 24 do contrato passando, combinados com o iOS para sair no mesmo dia.
