# isaCloud e a sua instância do fediverso: guia para admins

O isaCloud é um serviço de mensagens XMPP (`isacloud.im`, `voz.social.br` e `xmpp.social.br`). Quem usa pode conectar a própria conta do fediverso para descobrir quais mútuos também estão no isaCloud. Este guia mostra o que chega à sua instância, para você não bloquear por engano.

**Situação em 22/12/2026: em desenvolvimento, ainda não publicado.** Os valores abaixo são os planejados e serão confirmados antes do lançamento.

## Em resumo

- **Só acontece quando a dona da conta pede** e autoriza na tela da própria instância. Não há varredura nem visita periódica.
- **Só leitura.** Não publicamos, não seguimos ninguém e não lemos posts, mensagens ou notificações.
- **Não é federação:** não usamos ActivityPub, inbox nem relay. É a API de aplicativos, como a de um app de celular.
- São duas origens: o **servidor** do isaCloud, que confirma de quem é a conta, e o **app** da pessoa, que lê quem ela segue. A lista fica no aparelho e não passa pelo nosso servidor.

## Como reconhecer

| Origem | IP | User-Agent |
|---|---|---|
| Servidor | `201.54.21.34` (principal) e `57.129.125.19` (reserva) | `isaCloud-fediverso/1.0 (+https://isacloud.com.br)` |
| App iOS | o da pessoa (casa, celular, VPN) | `isaCloud-iOS/<versão> (+https://isacloud.com.br)` |
| App Android | o da pessoa | `isaCloud-Android/<versão> (+https://isacloud.com.br)` |
| Navegador, na autorização | o da pessoa | o do navegador dela |

Libere **os dois** IPs: o de reserva assume se o principal cair. Os dois saem só por IPv4.

O nome do aplicativo na tela de autorização é **isaCloud**. O User-Agent pode ser copiado por qualquer um: use-o para reconhecer, não como prova.

## Chamadas do servidor

Exemplo com `@fulana@social.exemplo`, de uma conta em `isacloud.im`. Tudo em HTTPS, porta 443.

**1. WebFinger**, no domínio do endereço:

```http
GET /.well-known/webfinger?resource=acct%3Afulana%40social.exemplo HTTP/1.1
Host: social.exemplo
User-Agent: isaCloud-fediverso/1.0 (+https://isacloud.com.br)
Accept: application/jrd+json, application/json
```

**2. Registro do aplicativo**, no host da API (um a cada conexão de conta):

```http
POST /api/v1/apps HTTP/1.1
Content-Type: application/x-www-form-urlencoded

client_name=isaCloud&redirect_uris=https%3A%2F%2Fisacloud.im%2Fisacloud_fediverse%2Fcallback&scopes=profile
```

**3. Suporte a PKCE** (404 é uma resposta normal):

```http
GET /.well-known/oauth-authorization-server HTTP/1.1
```

**4. Autorização**, aberta no navegador da pessoa:

```http
GET /oauth/authorize?client_id=…&redirect_uri=https%3A%2F%2Fisacloud.im%2Fisacloud_fediverse%2Fcallback&response_type=code&scope=profile&state=…&code_challenge=…&code_challenge_method=S256 HTTP/1.1
```

**5. Token, identidade e revogação**, em seguida. O token dura só o tempo da conferência:

```http
POST /oauth/token HTTP/1.1
Content-Type: application/x-www-form-urlencoded

grant_type=authorization_code&code=…&client_id=…&client_secret=…&redirect_uri=…&scope=profile&code_verifier=…
```

```http
GET /api/v1/accounts/verify_credentials HTTP/1.1
Authorization: Bearer …
```

```http
POST /oauth/revoke HTTP/1.1
Content-Type: application/x-www-form-urlencoded

client_id=…&client_secret=…&token=…
```

## Chamadas do app

O app repete os passos 2 a 5, com `redirect_uris=isacloud-fediverse://list` e `scopes=read:accounts`. Antes de revogar o token, lê quem a pessoa segue:

```http
GET /api/v1/accounts/<id da própria conta>/following?limit=80 HTTP/1.1
Authorization: Bearer …
```

As páginas seguintes vêm do cabeçalho `Link`. São até 126 páginas, em sequência, e só quando a pessoa carrega ou atualiza a lista. Quem segue 800 contas gera umas 10 páginas.

## O que liberar

| Caminho | Método | Quem chama |
|---|---|---|
| `/.well-known/webfinger` | GET | servidor |
| `/.well-known/oauth-authorization-server` | GET | servidor e app |
| `/api/v1/apps` | POST | servidor e app |
| `/oauth/authorize` | GET | navegador |
| `/oauth/token` e `/oauth/revoke` | POST | servidor e app |
| `/api/v1/accounts/verify_credentials` | GET | servidor e app |
| `/api/v1/accounts/*/following` | GET | app |

- **Desafios de navegador** (Anubis, Cloudflare "Under Attack", CAPTCHA): deixe de fora esses caminhos, menos `/oauth/authorize`. Servidor e app não executam JavaScript. Quase todo app de Mastodon precisa da mesma exceção.
- **Redirecionamento:** só seguimos no WebFinger (até 3). Na API e no OAuth, um 301 ou 302 encerra a conexão.
- **Certificado:** válido e com a cadeia completa.
- **Limite de requisições:** pode manter. Com 429, desistimos e avisamos a pessoa para tentar mais tarde.
- **Bloqueio de bots por User-Agent:** libere os que começam com `isaCloud-`.
- **Lista de instâncias bloqueadas:** bloquear `isacloud.im` na federação não muda nada aqui, porque não federamos.

## Situação por software

Conferido na documentação e no código em 22/12/2026. **Mastodon (mastodon.social) e GoToSocial (transverso.org) testados com contas reais no Android; os outros, não.**

| Software | Deve funcionar? | Observação |
|---|---|---|
| **Mastodon 4.3 ou mais novo** | Sim | Tem o escopo `profile` e PKCE |
| **Mastodon anterior à 4.3** | Não | Não tem o escopo `profile` |
| **GoToSocial 0.22.3** | Sim | Tem o escopo `profile`. Recusa pedidos sem User-Agent, e nós sempre mandamos |
| **snac** | Sim, com ressalva | Não aplica escopos: **qualquer** app autorizado recebe acesso completo à conta. Nosso servidor só confere a identidade e revoga. Instalação em subcaminho (`exemplo.com/social`) não funciona |
| **Sharkey** | Ainda não | A camada de API do Mastodon ignora o escopo `profile`, e a conferência da identidade é negada. Liberar no firewall não resolve |

## Se você preferir bloquear

Bloqueie os dois IPs do servidor ou o User-Agent `isaCloud-fediverso`. A pessoa verá "Não conseguimos falar com essa instância" e nada mais muda para ela.
