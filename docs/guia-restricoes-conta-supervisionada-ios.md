# Conta supervisionada no isaCloud iOS — guia das restrições

Data: **11/12/2026**. Público: quem vai implementar as mesmas restrições no `isaCloud-iOS`.
Relacionados no Android: `docs/correcoes-conta-supervisionada.md` e
`docs/analise-conta-supervisionada-unica.md`.

Este documento descreve **só as regras de produto** que o app precisa respeitar para a conta
supervisionada. Não descreve código do Android; é o contrato de comportamento para o iOS manter a
mesma experiência.

## Por que

- Na Play Console o público-alvo passa a incluir adolescentes (13–15, 16–17 e 18+). A conta
  supervisionada é para **menores de 16 a partir de 13**, vinculada a um responsável, como pede o
  ECA Digital (Lei 15.211/2025, art. 24, em vigor desde 17/03/2026).
- A política de Famílias do Google pede, para apps sociais usados por menores: lembrete de
  segurança online antes de trocar mensagens e mídia, controle por um adulto dos recursos sociais
  e nenhum SDK/API de terceiro recebendo dados de menores sem necessidade.
- O iOS precisa exibir os mesmos limites e os mesmos textos, senão o app fica incoerente entre
  plataformas e a ficha da loja passa a não corresponder ao produto.

## Princípio: por conta, não por aparelho

- A decisão segue a **conta da conversa**. Numa conta livre no mesmo aparelho, nada muda.
- Telas que **não escolhem conta** (Configurações) só escondem quando **todas** as contas
  habilitadas são supervisionadas.
- Enquanto o estado de supervisão ainda não chegou (cache/sincronização inicial), trate como
  "não supervisionada" — exceto a pré-visualização de links, que precisa ser recalculada quando o
  estado chegar.
- Não há trava no servidor para estes itens: são todos recursos do cliente. Algumas restrições
  (adicionar contato, canais, criar grupo) já são recusadas pelo servidor.

## Restrição 1 — conta supervisionada única no app (regra A e B)

Duas regras formam uma invariante só:

> **O app tem uma conta só; se ela for supervisionada, a supervisão vale para tudo o que o app
> permite criar.**

- **Regra A (entrar):** a conta supervisionada só pode ser criada quando o app **não tem nenhuma
  conta**. Isso vale para desativadas e para cadastros pendentes (criados e não concluídos).
- **Regra B (permanecer):** quando existe uma conta supervisionada, o app **não permite adicionar
  outra conta** — nem pela interface, nem por link/QR de cadastro.
- App vazio + convite supervisionado → permitido.
- App com conta livre + convite supervisionado → **recusado**, com mensagem que diga o que fazer.
- App com conta supervisionada + tentativa de adicionar conta → **recusado**.
- Backup: um backup é sempre de **uma** conta. Restaurar o backup de **outra** conta é recusado
  quando o app tem conta supervisionada, e restaurar um backup supervisionado é recusado quando o
  app já tem conta.
- Apagar a conta supervisionada **libera** o app para outras contas (furo aceito), mas a exclusão
  precisa de confirmação explícita avisando disso.

## Restrição 2 — lembrete de segurança online

- Na **primeira** abertura da conta supervisionada, mostrar um diálogo que só fecha em "Entendi".
- Guardar "já visto" por conta; se a conta for adicionada de novo, aparece outra vez.
- O mesmo texto fica acessível depois em **"Dicas de segurança"**, no banner da conta
  supervisionada.
- Textos exatos na seção "Textos".

## Restrição 3 — GIF

- Esconder a opção **GIF** do menu de anexos da conversa supervisionada.
- Esconder o atalho **GIF** da galeria de figurinhas.
- Defesa extra: o seletor de GIF não abre para conta supervisionada, venha de onde vier.
- Figurinhas locais continuam.
- Nas configurações de anexos, esconder provedor e chave de GIF quando todas as contas são
  supervisionadas.
- Motivo: a busca vai direto para um terceiro (termo buscado, IP) e o Klipy exige não enviar dados
  de menores.

## Restrição 4 — envio de localização

- Esconder **Localização** do menu de anexos da conversa supervisionada.
- Defesa extra: nenhum outro caminho (atalho, intent) abre o envio de localização.
- **Receber** localização de alguém do círculo continua; o mapa abre só com toque.

## Restrição 5 — pré-visualização de links sempre desligada

- Para conversa supervisionada, **não mostrar cartão de pré-visualização**, independentemente da
  configuração.
- **Nenhuma requisição** pode sair para o site do link nem para o oEmbed de YouTube/Vimeo.
- O link continua clicável e abre no navegador por ação da pessoa.
- Recalcular quando o estado de supervisão chegar.

## Restrição 6 — criar conferência

- Esconder **"Criar conferência"** do menu de anexos da conversa supervisionada.
- Motivo: a sala é pública e quem entra não precisa ser do círculo, o que fura a supervisão.
- Ligações de voz e vídeo com quem é do círculo **continuam**.

## O que continua permitido (não restringir)

- Conversar com quem está nos círculos, inclusive em grupo do círculo.
- Ligações de voz e vídeo com quem é do círculo.
- Enviar foto, vídeo, arquivo, contato do aparelho e figurinha local.
- Receber localização e abrir o mapa por toque.
- Receber link e abrir no navegador.
- Relatório de travamento e "Enviar diagnóstico" (vão para a equipe isaCloud, não para terceiro).

## Textos exatos

**Lembrete (pt-BR)**

- Título: "Antes de conversar"
- Corpo: "Converse só com quem você conhece. Não mande seu endereço, sua escola, senhas ou fotos
  que você não mostraria para a sua família. Se alguém te deixar desconfortável, conte para quem é
  responsável pela sua conta."
- Botão: "Entendi"
- Linha no banner: "Dicas de segurança"

**Lembrete (inglês)**

- Título: "Before you chat"
- Corpo: "Only talk to people you know. Don't send your address, your school, passwords or photos
  you wouldn't show your family. If someone makes you uncomfortable, tell the person responsible
  for your account."
- Botão: "Understood"
- Linha no banner: "Safety tips"

**Convite**

- pt-BR: "Conta supervisionada (menores de 16 anos)"
- Inglês: "Supervised account (under 16)"
- Evitar "criança"/"children" em qualquer texto do app e na ficha da loja; usar
  "adolescente"/"menores de 16".

**Recusas**

- Criar supervisionada em app com conta: "Este aparelho já tem uma conta. A conta supervisionada
  precisa ser a única do aparelho — apague a outra conta ou use outro aparelho."
- Adicionar conta em app com supervisionada: "Este aparelho tem uma conta supervisionada e não
  aceita outras contas."
- Backup recusado: "Este aparelho tem uma conta supervisionada, então só é possível restaurar o
  backup dessa mesma conta."
- Exclusão: "Remover esta conta libera o aparelho para outras contas. As mensagens e as chaves
  desta conta são apagadas."

## Checklist de aceite

Com uma conta supervisionada e, no mesmo aparelho, uma conta livre:

- [ ] A conta supervisionada só é criada em app sem contas (A) e, com ela, não há como adicionar
      conta (B) — nem por link, nem por backup.
- [ ] O lembrete aparece uma vez na conta supervisionada e não aparece na livre.
- [ ] "Dicas de segurança" reabre o lembrete.
- [ ] O menu de anexos da supervisionada não tem GIF, Localização nem Criar conferência; o da
      livre tem.
- [ ] O atalho GIF da galeria de figurinhas não abre na supervisionada.
- [ ] Um link do YouTube recebido na supervisionada não gera cartão e não gera requisição, mesmo
      com a pré-visualização ligada.
- [ ] Enviar conferência está bloqueado; chamada de voz/vídeo com o círculo funciona.
- [ ] O convite mostra "menores de 16 anos".
- [ ] Nenhum texto com "criança"/"children" ficou para trás.
