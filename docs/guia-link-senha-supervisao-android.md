# Instruções para o agente do Android: link de troca de senha da conta supervisionada

Complemento do `docs/guia-supervisao-android.md` (leia antes; este guia supõe a supervisão já implementada no Android). Escrito em 06/12/2026, depois da implementação no iOS (branch `feat/link-senha-supervisao`, em teste no .dev).

- **Contrato:** `docs/contrato-circulos.md`, seção 13.4 (linha `#reset-password`) e caso de teste 25. Na dúvida, o contrato manda.
- **Servidor:** em produção desde 06/12/2026 nos 7 domínios com círculos (`mod_isacloud_supervision` com o `mod_password_reset`). Nada a mudar no servidor.
- **Cadastro:** **não muda**. Se o Android já gera a senha da conta supervisionada sozinho, mantenha; o iOS continua deixando a pessoa escolher. O link serve nos dois casos.

## 1. O que é

A responsável gera um link; quem abre o link escolhe uma senha nova para a conta supervisionada, sem saber a atual. Serve para quando ninguém sabe a senha, para entrar em outro aparelho ou para retomar o controle da conta. Trocar a senha **desconecta todos os aparelhos** da conta supervisionada (o Prosody faz isso sozinho).

## 2. Protocolo

Comando ad-hoc (XEP-0050), mesmo caminho dos outros comandos dos círculos (`AdHocCommandsManager.commandComplete`), uma ida e volta com o formulário preenchido:

| Node | Quem | Campos | Resposta (`completed`) |
|---|---|---|---|
| `urn:xmpp:isacloud:circle:0#reset-password` | a responsável atual | `jid` (bare, minúsculas) | `reset-url` (página web) e `expire` (ISO 8601, hoje 24 h) |

Erros (mostrar sempre o `<text>` do servidor, que vem em pt-BR; os elementos específicos estão no namespace dos círculos):

| Condição | Específico | Quando |
|---|---|---|
| `forbidden` | `not-guardian` | quem pede não é a responsável atual (por exemplo, a dona passou a supervisão a outra pessoa) |
| `item-not-found` | `not-supervised` | a conta não é (mais) supervisionada |
| `forbidden` | `supervised` | a própria conta supervisionada tentou |
| `service-unavailable` | — | o domínio não tem a troca por link ("A troca de senha por link não está disponível neste servidor.") |

Atenção (visto no iOS): o mapeamento genérico de `forbidden` dos círculos tem de vir **depois** desses casos, e o `service-unavailable` tem de mostrar o `<text>`, senão o texto do servidor some.

## 3. Comportamento

- **Onde:** no menu de ações de um membro supervisionado, ao lado de "Tirar supervisão" e "Passar supervisão", com a mesma condição: só para a **dona** do círculo, só em membro supervisionado, nunca nela mesma, e só com a feature `urn:xmpp:isacloud:circle:0#supervision`. O app não sabe quem é a responsável (a leitura não diz `guardian` para os outros): se a dona não for, o servidor recusa com `not-guardian` e o app mostra o texto.
- **Tela do link:** mesmo visual da tela de convite por link do círculo. Ao abrir, chama o comando (com indicador de carregando) e mostra:
  - título "Troca de senha de {nome}";
  - QR code do `reset-url` (para abrir direto no aparelho da criança);
  - "Compartilhar link" e "Copiar link";
  - "Vale até {data e hora}" (do `expire`; mostre a **hora**, porque o link dura horas, não dias — visto no iOS);
  - "Abra este link em qualquer aparelho para escolher a senha nova." e "Ao trocar a senha, a conta sai de todos os aparelhos.";
  - em erro: o texto do servidor e "Tentar de novo";
  - se a tela abrir como diálogo/folha por cima (no iOS ela abre como folha, porque a ação fica dentro do menu do membro), o botão de sair é "Fechar", não "Cancelar": o link já foi gerado.
- Cada vez que a tela abre gera um link novo; links anteriores continuam valendo até serem usados ou vencerem (comportamento do servidor). Não precisa cancelar nada.
- **Do lado da conta supervisionada:** depois da troca, o app dela perde a conexão e passa a dar erro de autenticação; a senha nova é digitada na tela da conta, como em qualquer troca de senha. Não há nada novo a implementar desse lado, mas confira que a mensagem de erro de autenticação é clara.

## 4. Textos (pt-BR)

| Onde | Texto |
|---|---|
| Ação no membro | Gerar link para trocar a senha |
| Título da tela | Troca de senha de {nome} |
| Validade | Vale até {data e hora} |
| Explicação | Abra este link em qualquer aparelho para escolher a senha nova. |
| Aviso | Ao trocar a senha, a conta sai de todos os aparelhos. |
| Erro | (texto do servidor) + botão "Tentar de novo" |
| Changelog para usuários (sugestão) | 🔑 Esqueceu a senha da conta das crianças? Agora quem cuida da conta gera um link e escolhe uma senha nova. |

Os botões "Compartilhar link" e "Copiar link" são os mesmos da tela de convite.

## 5. Testes

Contra `isacloud.im`, com uma conta supervisionada de teste (criada pelo link supervisionado de um círculo seu; senhas de teste fora do repositório; **não use o `guest.isacloud.cc`**):

1. A dona gera o link: a tela mostra QR, validade e os botões.
2. Abrir o link no navegador, escolher uma senha nova (a política de senha do servidor vale: por exemplo, a senha não pode conter o nome da conta).
3. O app da conta supervisionada é desconectado; entrar com a senha nova funciona, a antiga não.
4. Um admin ou membro do círculo não vê a ação.
5. Depois de "Passar supervisão" para outra pessoa, a dona tenta gerar: aparece "Só a responsável atual pode fazer isso.".
6. Caso 25 do contrato, igual ao iOS.

No fim, tire a supervisão e apague a conta de teste.

## 6. Pronto quando

- [ ] Ação só para a dona, em membro supervisionado, com a feature.
- [ ] Tela com QR, compartilhar, copiar, validade, aviso e erro com o texto do servidor.
- [ ] Troca pelo link testada de ponta a ponta (desconexão e senha nova).
- [ ] Strings pt-BR, `CHANGELOG.md` e `docs/CHANGELOG-users.md`.
