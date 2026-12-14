# Instruções para o agente do Android: convites pendentes do círculo

Documento para o agente (ou a pessoa) que for implementar no isaCloud Android (`isaCloudMessenger`, fork do Conversations) as melhorias da lista **"Esperando resposta"** da tela do círculo, que o iOS fez em 14/12/2026. Ele é autossuficiente: dá para implementar só com ele e com o contrato.

- **Contrato (a regra do fio, vale para os três lados):** `docs/contrato-circulos.md`, no repositório do iOS: seções 4 (leitura), 6.1 (tabela de comandos), 6.3 (`invite` com `label`) e 6.5.1 (`invite-link`). Na dúvida, o contrato manda.
- **Base:** o guia dos círculos, `docs/guia-circulos-android.md`. Este guia só acrescenta coisas ao que o Android já tem (o `CircleManager`, a leitura dos círculos, a tela do círculo e a tela de convite com QR).
- **Servidor:** `mod_isacloud_circles` em `isacloud-custom-plugins` (`share/lua/5.4/mod_isacloud_circles.lua`).

**Estado em 14/12/2026:** o servidor já está em produção na srv-01, nos 7 domínios que têm círculos (isacloud.im, xmpp.social.br, voz.social.br, im.isacloud.cc, capivaral.cc, transverso.org e camporedondo.social.br). O iOS está pronto e testado no `.dev` (branch `feature/copiar-link-convite-pendente`), mas ainda não saiu em build.

## 1. O que é, em uma frase

Na tela do círculo, cada convite esperando resposta passa a mostrar uma descrição opcional (o nome da pessoa, por exemplo), se é de conta supervisionada, quando foi criado e até quando vale. Os convites por link ganham um botão para **copiar o link de novo**: antes, a pessoa só conseguia copiar na hora em que criava o convite.

## 2. Regras de produto (decididas, não mudar)

1. **Copiar link:** só em convite de **pessoa nova** (`kind='new'`) que ainda vale. Convite de conta existente não tem link.
2. **Quem pode copiar:** a mesma regra de cancelar. Dona e admin copiam o link de qualquer convite; membro comum só o dos convites que ele mesmo mandou. O servidor confere e recusa com `forbidden`, mas o app nem mostra o botão a quem não pode.
3. **O link é o mesmo da criação**, inclusive o `;isacloud-supervised=1` do convite supervisionado. O app não monta link nenhum: pede ao servidor.
4. **Descrição:** opcional, até 60 caracteres, só em convite de pessoa nova. **Todo mundo do círculo vê** a descrição na lista, e a tela de criação avisa isso.
5. Tudo depende das **features no `disco#info` do domínio da conta**. Sem a feature, o app se comporta como antes, sem erro.
6. Toda mudança no `CHANGELOG.md` vem com a linha no `docs/CHANGELOG-users.md` (tom simpático, um emoji no começo, sem jargão). Sugestões na seção 7.

## 3. Protocolo (resumo do contrato)

### 3.1 Descoberta

Duas features novas no `disco#info` do **domínio da conta** (o mesmo lugar onde já vem `urn:xmpp:isacloud:circle:0` e `#supervision`):

| Feature | Libera |
|---|---|
| `urn:xmpp:isacloud:circle:0#invite-link` | o comando `#invite-link` (copiar o link de um pendente) |
| `urn:xmpp:isacloud:circle:0#invite-label` | o campo `label` no `#invite` (descrição na criação) |

Os atributos novos do `<pending>` (seção 3.2) **não dependem de feature**: leia quando vierem.

**Armadilha do iOS:** uma sessão retomada (Stream Management) com o estado salvo antes da atualização não refaz o `disco#info`, então não enxerga as features novas até reconectar do zero. No iOS isso se resolve com um contador de "geração do disco": quando ele sobe, a retomada é descartada uma vez. Veja se o Android guarda as features do servidor entre sessões e, se guardar, garanta que elas sejam lidas de novo.

### 3.2 Leitura: atributos novos do `<pending>`

```xml
<pending id='inv-7Qa' kind='existing' jid='vo.lurdes@isacloud.im'
         invited-by='isadora@isacloud.im' created='2026-11-30T14:00:00Z' expires='2026-12-07T14:00:00Z'/>
<pending id='inv-2Zk' kind='new' label='Vó Lurdes' supervised='true'
         invited-by='mae@isacloud.im' created='2026-11-29T09:30:00Z' expires='2026-12-06T09:30:00Z'/>
```

- `created`: a hora em que o convite foi criado, em ISO 8601 UTC (o mesmo formato de `expires`). Convite muito antigo pode não ter; nesse caso, não mostre a linha.
- `supervised='true'`: só em `kind='new'` de conta supervisionada. Quando não é, o atributo não vem. O servidor também acerta os convites supervisionados criados antes dessa mudança.
- `label`: a descrição, só em `kind='new'`, até 60 caracteres. Quando não tem descrição, o atributo não vem. Apare os espaços das pontas e trate o vazio como ausente.

Guarde os três no cache dos círculos, junto com o resto do pendente.

### 3.3 `#invite` com descrição

O comando `urn:xmpp:isacloud:circle:0#invite` aceita o campo opcional `label` (text-single), além de `circle` e, quando for o caso, `supervised`. Mande o campo **só quando houver texto depois de aparar os espaços**, e só quando o servidor anunciar `#invite-label`. O servidor apara, corta em 60 caracteres sem partir acento e devolve `label` no resultado, quando existe.

### 3.4 `#invite-link` (comando novo)

```
nó:      urn:xmpp:isacloud:circle:0#invite-link
entrada: circle (id do círculo), invite (o id do <pending>)
devolve: uri, landing-url, expire, invite, label (só se houver)
```

Mesmo formato do resultado do `#invite`. Reaproveite o parser dele. **Copie o `landing-url`**, a página do convite, que é o que o iOS copia; se vier vazio, copie o `uri`.

Erros (texto em pt-BR, no `<text>` do erro, pronto para mostrar):

| Condição | Quando | Texto do servidor |
|---|---|---|
| `item-not-found` | convite não existe, venceu, foi cancelado ou foi aceito | "Esse convite não existe mais." |
| `bad-request` | convite de conta existente | "Esse convite não tem link." |
| `forbidden` | membro comum pedindo o link de convite de outra pessoa | "Você só pode ver o link dos convites que mandou." |

## 4. Tela do círculo: a lista "Esperando resposta"

Cada linha, de cima para baixo (o que falta não aparece):

1. **Título:** o `label`, quando há. Senão, como é hoje: "Link de convite" para `kind='new'`, e o nome ou o endereço para `kind='existing'`.
2. **Selo de supervisionada** (só com `supervised='true'`): ícone de escudo + "Conta supervisionada", em fonte pequena, na cor rosa do isaCloud. O ícone fica **alinhado à esquerda com o título** e **colado no texto** (no iOS, o espaço entre os dois é de 4 pt). Foi um ajuste pedido pela Isadora: um componente de "ícone + rótulo" com recuo ou espaço grande não serve.
3. **"Convidado por: Fulana"**, só quando quem convidou **não** é a própria conta. Nos convites que a pessoa mesma fez, essa linha não aparece.
4. **"Criação: 14/12/2026 12:49:05"** (só com `created`).
5. **"Validade: 21/12/2026 12:49:05"** (sempre).

As linhas 3 a 5 ficam em fonte de rodapé, cor secundária, uma por linha.

**Datas:** dia, mês e ano com 4 dígitos, horas, minutos e segundos, na **ordem do idioma do telefone**, no **fuso do telefone** e **sempre em 24 horas**, mesmo que o telefone esteja em 12 horas. No iOS isso é feito com um "template" de formato (`ddMMyyyyHHmmss`) resolvido pelo locale. No Android, `DateFormat.getBestDateTimePattern(Locale.getDefault(), "ddMMyyyyHHmmss")` com `SimpleDateFormat` faz o mesmo. Em pt-BR, o resultado é `14/12/2026 12:49:05`.

**Botão de copiar**, à direita da linha, só quando dá para copiar: `kind='new'`, a pessoa pode cancelar esse convite (regra 2.2) e o servidor anuncia `#invite-link`.

- Ícone de "copiar" (duas folhas) na cor rosa, sem moldura.
- Ao tocar: indicador de progresso no lugar do ícone enquanto o comando roda, e os outros botões de copiar ficam desativados.
- Sucesso: o link vai para a área de transferência e o ícone vira um ✓ por 2 segundos. No Android 13 ou mais novo, o sistema já mostra o aviso de "copiado"; nas versões anteriores, um Toast curto "Link copiado" ajuda.
- Falha: um diálogo "Não deu para copiar o link" com o texto do erro do servidor (seção 3.4). Sem texto, use "Algo deu errado. Tente de novo daqui a pouco."
- Toque longo na linha: o menu que já tem "Cancelar convite" ganha "Copiar link", em primeiro, com a mesma regra.

## 5. Tela de criação de convite para pessoa nova

Hoje, quando não há a opção de conta supervisionada, o convite é criado assim que a tela abre. Com `#invite-label`, ou quando a dona pode criar conta supervisionada, a tela passa a ter **sempre uma etapa antes**:

1. Campo **"Descrição (opcional)"**, de uma linha, limitado a 60 caracteres enquanto a pessoa digita.
2. Logo abaixo, em fonte pequena e cor secundária: "Por exemplo, o nome da pessoa. Todo mundo do círculo vê na lista de convites."
3. A opção de **conta supervisionada**, como já é hoje, só para quem já a vê.
4. O botão **"Criar convite"**.

Sem nenhuma das duas coisas (servidor antigo, sem `#invite-label` nem supervisão), a tela continua criando o convite sozinha, como hoje.

Depois de criado, se houver descrição, ela aparece como título, acima do QR. O resto da tela (QR, validade, compartilhar, copiar) não muda. Garanta que um toque duplo ou a volta para a tela não criem dois convites.

## 6. Textos (pt-BR)

| Onde | Texto |
|---|---|
| selo | Conta supervisionada |
| linha de quem convidou | Convidado por: %s |
| linha da criação | Criação: %s |
| linha da validade | Validade: %s |
| botão e menu | Copiar link |
| erro ao copiar (título) | Não deu para copiar o link |
| campo na criação | Descrição (opcional) |
| ajuda do campo | Por exemplo, o nome da pessoa. Todo mundo do círculo vê na lista de convites. |

Os textos que já existirem nos recursos do app (por exemplo "Copiar link" e "Conta supervisionada") devem ser reaproveitados, sem duplicar.

## 7. Changelogs

- `CHANGELOG.md` (técnico): atributos `created`, `supervised` e `label` do `<pending>`; campo `label` do `#invite` (feature `#invite-label`); comando `#invite-link` (feature `#invite-link`), com a mesma permissão do cancelar.
- `docs/CHANGELOG-users.md` (os mesmos textos do iOS):
  - 🔗 Esqueceu de copiar o link do convite? Agora dá para copiar de novo na lista de convites esperando resposta do círculo.
  - 🏷️ Dê um nome ao convite, como o da pessoa convidada, e veja na lista quando ele foi criado e se é de conta supervisionada.

## 8. Testes

Use contas de teste num círculo de teste (veja a seção 8 do guia dos círculos). Casos:

1. A dona cria um convite **sem descrição**: na lista aparecem "Link de convite", a criação e a validade.
2. A dona cria um convite **com descrição**, por exemplo "  Vó Lurdes  ": o título na lista é "Vó Lurdes", sem os espaços.
3. Descrição com mais de 60 caracteres e acentos: o campo não deixa passar de 60, e o título aparece inteiro, sem caractere quebrado.
4. A dona cria um convite **supervisionado**: o selo aparece. Um convite supervisionado criado **antes** dessa versão também mostra o selo.
5. **Copiar link** de um convite: o link colado é igual ao da criação. No supervisionado, ele termina com `;isacloud-supervised=1` no `uri`, e a página do convite abre.
6. Membro comum: vê o botão só nos convites que ele mandou. Nos dos outros não há botão, e a linha mostra "Convidado por: Fulana".
7. Convite de conta existente: sem botão de copiar, sem selo e sem descrição.
8. Copiar um convite que acabou de ser cancelado em outro aparelho: aparece o diálogo com "Esse convite não existe mais.".
9. Datas: com o telefone em 12 horas, a lista continua em 24 horas. Com o idioma em inglês (EUA), a ordem muda para mês/dia/ano.
10. Conta num servidor sem as features (ou com a feature fora do `disco#info`): sem botão de copiar, e a tela de convite funciona como antes.

## 9. Pronto quando

- Os 10 casos da seção 8 passam num aparelho real.
- O texto e o layout batem com o iOS (seções 4 a 6).
- Os dois changelogs estão atualizados.
