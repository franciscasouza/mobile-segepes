> **Cópia de referência do contrato da API.** A fonte de verdade é `docs/central/guias/API_APP_V1.md` no repositório do backend (SEGEPES). Se a API mudar lá, atualize esta cópia; em divergência, vale o backend.

# API do app mobile — `/api/app/v1`

Guia da API do aplicativo SEGEPES (fase 1 — fundação do backend; fase 2A — API do aluno, seções 8 e 9). Público: quem desenvolve o app Flutter e quem opera o deploy.

> Escrito a partir do código: `SEGEPES.Web/Controllers/AppApi/`, `SEGEPES.Web/Infrastructure/AppApi/`, `SEGEPES.Web/Extensions/AppApiAuthExtensions.cs`, `PushExtensions.cs` e `Middleware/ManutencaoMiddleware.cs`; a fase 2A, em `Controllers/AppApi/AppAlunoController.cs` e `Infrastructure/AppApi/AppAlunoModels.cs`. Em caso de divergência, o código vence.

Atalhos: [Visão geral](#1-visão-geral) · [Fluxo](#2-fluxo) · [Endpoints](#3-endpoints) · [Erros](#4-códigos-de-erro-e-como-o-app-deve-reagir) · [Push](#5-push) · [**Operação e deploy**](#6-operação-e-pré-requisitos-de-deploy) · [Limitações](#7-limitações-conhecidas-da-fase-1) · [**API do aluno**](#8-api-do-aluno-fase-2a) · [Testar com curl](#9-testar-com-curl)

---

## 1. Visão geral

- **Base URL:** `https://segepes.com.br/api/app/v1` (os caminhos abaixo são relativos a ela).
- **Um único app** para **Aluno** e **Professor**. Os demais perfis (Secretaria, Coordenação etc.) não têm acesso pelo app (`403 PERFIL_NAO_DISPONIVEL_NO_APP`).
- **Autenticação:** JWT Bearer (`Authorization: Bearer <accessToken>`), HS256. Só o bearer autentica estas rotas; o cookie do website nunca vale aqui.
- **Access token:** 15 minutos (`AppApi:AccessTokenMinutes`, padrão 15). **Refresh token:** 30 dias deslizantes (ver seção 2).
- **JSON em camelCase.** Enums trafegam **como texto** (ex.: `"Professor"`, `"Aluno"`, `"Android"`, `"Ios"`); na entrada também se aceita o número. Datas de sessão (`accessTokenExpiraEm`, `refreshTokenExpiraEm`) vêm em **UTC**.
- **Contexto = instituição + perfil.** Um usuário pode ter vários contextos (ex.: Professor na escola A e Aluno na escola B). O access token vale para **um** contexto; para mudar, use `POST auth/contexto`. Todos os dados (notificações etc.) são filtrados pelo contexto do token.
- **`instalacaoId`:** identificador estável da instalação do app (ex.: UUID gerado na primeira execução e guardado no armazenamento seguro; até 64 caracteres). Identifica o dispositivo no login e no refresh.

### Envelopes

Sucesso (`ApiResponse<T>`):

```json
{ "success": true, "message": null, "data": { }, "errors": null, "timestamp": "2026-12-12T03:00:00Z" }
```

Erro (todas as rotas do app; sempre JSON, nunca HTML nem redirecionamento):

```json
{ "success": false, "code": "SESSAO_INVALIDA", "message": "Texto em português para exibir ou registrar." }
```

Reaja ao **`code`**, não ao texto de `message`. Respostas `204 No Content` não têm corpo.

**Todo `200` vem dentro de `data`** (`ApiResponse<T>`), inclusive em dispositivos, preferências de push e notificações: nas tabelas da seção 3, a coluna "Sucesso" descreve o conteúdo de `data` (ex.: `GET notificacoes` → `data.itens`, `data.proximoAntesDeId`; `GET notificacoes/nao-lidas/contagem` → `data.quantidade`; `GET devices` e `GET preferencias-push` → `data` é a lista).

---

## 2. Fluxo

```mermaid
sequenceDiagram
    participant App
    participant API as /api/app/v1
    App->>API: POST auth/login {cpf, senha, instalacaoId, plataforma, versaoApp, modelo}
    API-->>App: 200 SessaoApp (access 15 min + refresh 30 d + contextos + deveTrocarSenha)
    opt deveTrocarSenha = true
        App->>API: POST auth/trocar-senha (único uso liberado, além de me/logout)
        API-->>App: 200 SessaoApp novo (deveTrocarSenha = false)
    end
    App->>API: PUT devices/push-token {pushToken}
    loop uso normal
        App->>API: GET notificacoes ... (Bearer access)
        API-->>App: 200
    end
    App->>API: qualquer rota com access expirado
    API-->>App: 401 NAO_AUTENTICADO
    App->>API: POST auth/refresh {refreshToken, instalacaoId}
    API-->>App: 200 SessaoApp novo (access + refresh novos)
    opt trocar de instituição/perfil
        App->>API: POST auth/contexto {instituicaoId, perfil}
        API-->>App: 200 SessaoApp do novo contexto
    end
    App->>API: POST auth/logout
    API-->>App: 204
```

### Login

`POST auth/login` com CPF + senha + dados da instalação. A resposta é uma `SessaoApp`:

```json
{
  "accessToken": "...", "accessTokenExpiraEm": "2026-12-12T03:15:00Z",
  "refreshToken": "...", "refreshTokenExpiraEm": "2027-01-11T03:00:00Z",
  "deveTrocarSenha": false,
  "contextoAtual": { "instituicaoId": 7, "nomeInstituicao": "Escola X", "perfil": "Professor" },
  "contextosDisponiveis": [
    { "instituicaoId": 7, "nomeInstituicao": "Escola X", "perfil": "Professor" },
    { "instituicaoId": 7, "nomeInstituicao": "Escola X", "perfil": "Aluno" }
  ]
}
```

- O contexto inicial é o primeiro da lista: instituições em ordem de id e, dentro da instituição, **Professor antes de Aluno**.
- `contextosDisponiveis` só traz vínculos **ativos** com perfil efetivo de Aluno/Professor, calculados no momento da resposta.
- O login cria ou atualiza o dispositivo (`instalacaoId`) e **reabilita** uma instalação que tinha sido revogada.

### Refresh token (rotativo)

- O servidor guarda **somente o hash** (SHA-256) do refresh token; o valor em claro só existe no app. Guarde-o no armazenamento seguro (Keychain/Keystore).
- Cada `POST auth/refresh` **consome** o token e devolve uma sessão **nova** (novo access **e novo refresh**, com mais 30 dias — por isso "deslizante"). Sempre substitua os dois tokens guardados.
- Só há um refresh ativo por dispositivo.
- **Janela de reuso de 60 s:** se a resposta de um refresh se perder (rede caiu), reenviar o **mesmo** refresh token dentro de 60 s é aceito e devolve nova sessão. Reuso **fora** dessa janela é tratado como token vazado: **todos os tokens do dispositivo são revogados** e a resposta é `401 SESSAO_INVALIDA` (o usuário precisa fazer login de novo).
- O refresh também verifica o estado atual: dispositivo revogado, `instalacaoId` diferente, token expirado ou revogado, usuário/vínculo/perfil que deixou de existir → `401 SESSAO_INVALIDA`.
- Faça o refresh de forma **serializada** no app (uma chamada por vez, com as demais requisições aguardando). Duas chamadas simultâneas com o mesmo token são toleradas só dentro da janela de 60 s.

### Troca de contexto

`POST auth/contexto` com `{ instituicaoId, perfil }` devolve uma `SessaoApp` completa para o novo contexto (substitua access e refresh). Um contexto que o usuário não possui → `403 PERFIL_NAO_DISPONIVEL_NO_APP`. Ao trocar de contexto, descarte caches da tela (notificações etc.): o conteúdo muda.

### Troca de senha obrigatória

Quando `deveTrocarSenha = true` (senha padrão/redefinida), o token só permite:

| Rota | Liberada com troca pendente |
|---|---|
| `POST auth/login`, `POST auth/refresh` | sim (anônimas) |
| `POST auth/trocar-senha` | **sim** |
| `GET me` | sim |
| `POST auth/logout` | sim |
| **Todas as demais** (`auth/contexto`, `devices*`, `preferencias-push*`, `notificacoes*`) | **não** → `403 SENHA_TROCA_OBRIGATORIA` |

O app deve levar o usuário direto para a tela de troca de senha. `POST auth/trocar-senha` devolve uma `SessaoApp` nova com `deveTrocarSenha = false` e **revoga as sessões dos outros dispositivos** do usuário (a do aparelho atual continua, com os tokens novos). Trocas de senha feitas **no site** (troca da própria senha, redefinição pela secretaria/administração ou recuperação por e-mail) revogam as sessões do app em **todos** os aparelhos do usuário: o próximo `auth/refresh` responde `401 SESSAO_INVALIDA` e o app volta ao login.

### Logout

`POST auth/logout` → `204`. Revoga os refresh tokens do dispositivo e limpa o push token dele (o aparelho deixa de receber push). O access token já emitido continua válido até expirar (seção 7). Apague os tokens locais mesmo que a chamada falhe por falta de rede.

---

## 3. Endpoints

Todas sob `/api/app/v1`. **Auth** = precisa de `Authorization: Bearer`. A coluna "Troca pendente" indica se a rota funciona com `deveTrocarSenha = true`. Erros comuns a toda rota autenticada (`401 NAO_AUTENTICADO`, `403 SENHA_TROCA_OBRIGATORIA`, `500 ERRO_INTERNO`, `503 MANUTENCAO`) estão na seção 4 e não se repetem na coluna de erros.

### Autenticação (`AppAuthController`, `AppMeController`)

| Método e rota | Auth | Corpo | Sucesso | Erros específicos |
|---|---|---|---|---|
| `POST auth/login` | não (rate limit 10/min/IP) | `{ cpf, senha, instalacaoId, plataforma: "Android"\|"Ios", versaoApp?, modelo? }` | `200` `ApiResponse<SessaoApp>` | `401 CREDENCIAIS_INVALIDAS` ("CPF ou Senha incorretos", genérico: não revela se o CPF existe); `403 PERFIL_NAO_DISPONIVEL_NO_APP` (sem perfil Aluno/Professor); `400 REQUISICAO_INVALIDA` (`instalacaoId` vazio/maior que 64, plataforma inválida); `429` |
| `POST auth/refresh` | não (rate limit 120/min/IP) | `{ refreshToken, instalacaoId }` | `200` `ApiResponse<SessaoApp>` | `401 SESSAO_INVALIDA`; `429` |
| `POST auth/logout` | sim; **liberada** com troca pendente | — | `204` | — |
| `POST auth/contexto` | sim | `{ instituicaoId, perfil: "Professor"\|"Aluno" }` | `200` `ApiResponse<SessaoApp>` | `403 PERFIL_NAO_DISPONIVEL_NO_APP`; `401 SESSAO_INVALIDA` (dispositivo revogado ou sem refresh token vivo, ex.: após logout ou troca de senha em outro aparelho) |
| `POST auth/trocar-senha` | sim; **liberada** com troca pendente | `{ senhaAtual, novaSenha, confirmarSenha }` | `200` `ApiResponse<SessaoApp>` | `400 REQUISICAO_INVALIDA` (mensagem para exibir: senha atual incorreta, confirmação não confere, nova igual à atual, política de senha); `401 SESSAO_INVALIDA` |
| `GET me` | sim; **liberada** com troca pendente | — | `200` `ApiResponse<MeAppResponse>`: `{ nome, cpfMascarado: "***.***.***-NN", contextoAtual, contextosDisponiveis, deveTrocarSenha }` | `401 SESSAO_INVALIDA` (usuário ou contexto não existe mais) |

`me` reflete o estado **atual** do servidor (não as roles do token): é a forma de o app saber se perdeu um contexto.

### Dispositivos e preferências de push (`AppDispositivosController`)

| Método e rota | Corpo | Sucesso | Erros específicos |
|---|---|---|---|
| `PUT devices/push-token` | `{ pushToken: string \| null }` (vazio/nulo limpa) | `204` | `400 REQUISICAO_INVALIDA` (token acima do tamanho da coluna); `401 SESSAO_INVALIDA` (dispositivo revogado) |
| `GET devices` | — | `200` `data` = lista de `{ id, plataforma, modelo, versaoApp, ultimoAcessoEm, ehEsteDispositivo }` (só dispositivos ativos do usuário) | — |
| `DELETE devices/{id}` | — | `204` (revoga refresh tokens e limpa push token; pode ser o próprio aparelho = logout) | `404 DISPOSITIVO_NAO_ENCONTRADO` (inexistente ou de outro usuário, indistinguíveis) |
| `GET preferencias-push` | — | `200` `data` = lista `{ tipo, ativo }` para os 3 tipos (padrão `ativo = true`) | — |
| `PUT preferencias-push/{tipo}` | `{ ativo: bool }`; `{tipo}` = nome (`NotaLancada`) ou número (`2`) | `204` | `400 REQUISICAO_INVALIDA` ("Tipo de notificação inválido.") |

O push token é gravado no dispositivo **do próprio token de acesso** (o app não informa `id`). As preferências são por usuário, não por dispositivo.

### Notificações (`AppNotificacoesController`)

Sempre restritas ao **contexto do token** (instituição + vínculo atual). Notificação de outro contexto é indistinguível de inexistente.

| Método e rota | Parâmetros / corpo | Sucesso | Erros específicos |
|---|---|---|---|
| `GET notificacoes` | query `antesDeId` (cursor, opcional), `quantidade` (padrão 30, máx. 100; `<= 0` vale 30) | `200` `data` = `{ itens: [...], proximoAntesDeId: int \| null }`, do `id` maior para o menor | `400 REQUISICAO_INVALIDA` (parâmetro não numérico, negativo, decimal ou estourado) |
| `GET notificacoes/nao-lidas/contagem` | — | `200` `data` = `{ quantidade }` | — |
| `POST notificacoes/{id}/lida` | — | `204` (idempotente) | `404 NOTIFICACAO_NAO_ENCONTRADA` |
| `POST notificacoes/lidas` | — | `204` (marca todas do contexto) | — |

Item de `notificacoes`: `{ id, titulo, mensagem, data, lida, tipo, entidadeRelacionadaId, entidadeRelacionadaTipo }`. `tipo` é o nome do enum (`Info`, `Aviso`, `Alerta`, `Sucesso`, `Lembrete`, `Sistema`). `data` **não** vem em UTC: é o horário do servidor (America/Sao_Paulo), sem indicação de fuso; não a trate como UTC. Paginação: enquanto `proximoAntesDeId` não for nulo, chame de novo com `antesDeId = proximoAntesDeId`.

### Qualquer outra rota sob `/api/app/**`

Responde `404` com `{ success:false, code:"NAO_ENCONTRADO", ... }` (JSON, nunca redirecionamento ao login).

---

## 4. Códigos de erro e como o app deve reagir

| HTTP | `code` | Quando | Reação do app |
|---|---|---|---|
| 401 | `NAO_AUTENTICADO` | Sem bearer, bearer inválido ou access token expirado. Com token presente, vem `WWW-Authenticate: Bearer error="invalid_token"` | Tentar **um** `auth/refresh` e repetir a requisição original **uma vez**. Se o refresh falhar, tratar como `SESSAO_INVALIDA`. Nunca ficar em laço. |
| 401 | `SESSAO_INVALIDA` | Refresh token inválido, expirado, revogado ou reusado fora da janela; dispositivo revogado; usuário/contexto não existe mais | Apagar os tokens e **voltar ao login**, **preservando a fila local de lançamentos** (não descartar dados pendentes; reenviar após novo login, no mesmo contexto). |
| 401 | `CREDENCIAIS_INVALIDAS` | Só no login | Mostrar a mensagem; não revela qual campo errou. |
| 403 | `SEM_PERMISSAO` | Autenticado, mas a rota exige uma permissão que o token não tem | Mostrar "sem permissão"; não tentar refresh. |
| 403 | `PERFIL_NAO_DISPONIVEL_NO_APP` | Login de usuário sem perfil Aluno/Professor; troca para contexto que não existe | Mostrar a `message`; no login, informar que o acesso é só para alunos e professores; na troca de contexto, atualizar a lista com `GET me`. |
| 403 | `SENHA_TROCA_OBRIGATORIA` | Token com troca de senha pendente chamando rota não liberada | Ir para a tela de troca de senha (`auth/trocar-senha`); depois usar a sessão nova devolvida. |
| 400 | `REQUISICAO_INVALIDA` | Parâmetro/corpo inválido ou regra de negócio (ex.: senha fraca) | Exibir `message` ao usuário; não repetir automaticamente. Ver limitação sobre corpo malformado (seção 7). |
| 404 | `NAO_ENCONTRADO`, `DISPOSITIVO_NAO_ENCONTRADO`, `NOTIFICACAO_NAO_ENCONTRADA` | Rota/recurso inexistente ou de outro dono (nas rotas `aluno/**` o corpo é sempre o mesmo, seção 8.1) | Tratar como "não existe mais"; atualizar a lista. |
| 429 | — (**texto puro**) | Mais de 10 chamadas/min por IP em `auth/login`, mais de 120/min por IP em `auth/refresh`, ou o limite global do servidor (300/min por IP, todas as rotas). Corpo hoje: `Muitas requisições. Por favor, aguarde um momento.` (não é JSON) | Não ler JSON nesse status. Aguardar (sugestão: 30–60 s, com recuo) e tentar de novo; avisar o usuário. Atenção: redes móveis com CGNAT compartilham IP. |
| 503 | `MANUTENCAO` | Modo manutenção ativo (`AppSettings:ManutencaoAtiva`). **Toda** rota `/api/app/**` responde 503, inclusive login e refresh (o 503 vem antes do 401). Só o admin global autenticado pelo bearer passa. Corpo: `{ success:false, message:<mensagem configurada ou "O sistema está em manutenção. Tente novamente mais tarde.">, code:"MANUTENCAO" }`. **A `message` pode vir vazia (`""`)**: o compose de produção define `MANUTENCAO_MENSAGEM:-` (vazio quando não configurada) e o servidor só usa o texto padrão quando a configuração não existe | Exibir a `message` (se vier vazia ou só com espaços, usar um texto próprio do app, ex.: "Sistema em manutenção. Tente novamente mais tarde."), **manter a sessão** (não apagar tokens, não tratar como logout) e tentar de novo mais tarde com recuo. |
| 500 | `ERRO_INTERNO` | Exceção não prevista (detalhes só no log do servidor) | Mensagem genérica; permitir nova tentativa manual. |

---

## 5. Push

O push é só um **aviso de que há novidade**: o conteúdo vem de `GET notificacoes`.

- **O que é enviado (FCM):** título fixo `SEGEPES` e texto **genérico** por tipo, sem nome, nota ou qualquer dado pessoal (LGPD):
  - `SolicitacaoAtualizada` — "Sua solicitação foi atualizada."
  - `NotaLancada` — "Você tem uma nova nota."
  - `AvisoInstitucional` — "Você tem um novo aviso."
- **Payload `data`** (todos os valores são **strings**): `tipo` = número do tipo **como string** (`"1"`, `"2"`, `"3"`) e `notificacaoId` = id da notificação (omitido se não houver). Prioridade alta no Android e `apns-priority: 10` no iOS.
- **Tipos** (`TipoPush`): `SolicitacaoAtualizada = 1`, `NotaLancada = 2`, `AvisoInstitucional = 3`. Mapeamento: notificação ligada a `SolicitacaoAluno` → 1; ligada a `Avaliacao` → 2; tipo de notificação `Sistema` → 3. **Frequência (e qualquer outro tipo) não gera push**, só a notificação na lista.
- **Preferências:** `GET preferencias-push` e `PUT preferencias-push/{tipo}`; por usuário, padrão ligado. Tipo desligado = push não é enviado (a notificação continua na lista).
- **Registro do token:** após o login (e sempre que o FCM renovar o token), `PUT devices/push-token` com `{ "pushToken": "<token FCM>" }`. Um token pertence a um único dispositivo (o registro move-o). `null`/vazio limpa. Logout e revogação limpam o token do dispositivo. Token que o FCM declara morto (`Unregistered`/`InvalidArgument`) é limpo pelo servidor.
- **Ao receber o push:** use `notificacaoId`/`tipo` apenas para navegar; busque o conteúdo em `GET notificacoes` (e atualize a contagem em `notificacoes/nao-lidas/contagem`). O app precisa estar no contexto do destinatário; se o usuário tiver trocado de contexto, o `notificacaoId` não será encontrado (`404`) e a notificação aparecerá ao voltar ao contexto certo.
- O envio é **melhor esforço**: sem a credencial FCM configurada o servidor sobe e funciona normalmente, só não envia push (as notificações continuam na lista).

---

## 6. Operação e pré-requisitos de deploy

> **PRÉ-REQUISITOS DE DEPLOY (leia antes de publicar esta versão)**
>
> 1. **Aplicar a migration `AddAppMobileFundacao` (`20261212002843`) no banco ANTES de subir a nova imagem.** O sistema **não aplica migrations sozinho** no startup.
> 2. **Definir `APP_API_JWT_KEY` no `.env` de produção** (≥ 32 bytes) **ANTES do `git pull` / `deploy/deploy.sh update`**. Sem ela o `docker compose up` **falha** (de propósito) antes de recriar o container — e, a partir do momento em que o `docker-compose.yml` novo estiver no servidor, **também falham** `docker compose ps/logs/restart/down/exec` (o `deploy/deploy.sh` usa `-f docker-compose.yml` nos comandos `status`, `logs`, `restart` e `stop`). O contêiner que já está rodando **não é afetado** até ser recriado; só a operação via compose fica bloqueada até a variável existir.
> 3. (Opcional) configurar o segredo do FCM para ativar o push.

### 6.1 Migration `AddAppMobileFundacao` (20261212002843)

**Situação:** este ramo (`feat/app-fase1-fundacao`) **não aplicou a migration em nenhum banco** (nem local, nem HML, nem produção), e **nenhum script SQL foi versionado**. O SQL que o autor gerou para revisão existe apenas no ambiente de trabalho dele; quem for aplicar deve **gerá-lo de novo** e revisá-lo:

```bash
# na raiz do repositório, na versão do código que contém a migration
dotnet ef migrations script 20261120221549_AddConselhoClasse 20261212002843_AddAppMobileFundacao \
  --idempotent --project SEGEPES.Infrastructure --startup-project SEGEPES.Web \
  --output app-mobile-fundacao.sql
```

(`20261120221549_AddConselhoClasse` é a migration imediatamente anterior no repositório; confirme com `dotnet ef migrations list` e aplique o script ao banco-alvo com o processo habitual de DBA/backup. O `--idempotent` torna o script seguro contra reexecução.)

O que a migration faz (`Up`): **somente cria** as tabelas `DispositivoApp`, `PreferenciaPushApp` e `RefreshTokenApp`, com chaves estrangeiras e índices. Não altera nem apaga nada existente — a versão anterior do site continua funcionando com as tabelas novas presentes (o que facilita o rollback do código).

**O que acontece se a imagem nova subir sem a migration:** o website segue funcionando, mas login/refresh/dispositivos do app falham com `500 ERRO_INTERNO` e os workers do app (limpeza diária de tokens, envio de push) registram erros no log.

### 6.2 Variáveis de ambiente

Definidas em `docker-compose.yml` (produção) e `docker-compose.nginx.yml`; valem para o serviço `segepes-web`. O `docker-compose.local.yml` (Development) não as define de propósito: sem chave o app gera uma chave efêmera por processo e avisa no log (tokens deixam de valer a cada reinício).

| Variável no `.env` | Vira | Obrigatória | Padrão | Notas |
|---|---|---|---|---|
| `APP_API_JWT_KEY` | `AppApi__JwtKey` | **sim, em produção** | — (o compose aborta se vazia) | Chave HS256 com **mínimo de 32 bytes** (UTF-8). Gere com `openssl rand -base64 48`. **Nunca no repositório.** Se tiver menos de 32 bytes ou faltar fora de Development/Testing, **o app não sobe** (exceção na inicialização). Trocar a chave invalida os access tokens em circulação (refresh tokens são opacos e seguem válidos: os apps renovam sozinhos). |
| `APP_API_ISSUER` | `AppApi__Issuer` | não | `segepes-app` | Não pode ser vazio. Só mude se precisar; igual ao padrão do código. |
| `APP_API_AUDIENCE` | `AppApi__Audience` | não | `segepes-app` | Não pode ser vazio. |
| `FCM_CREDENTIALS_PATH` | `Push__Fcm__CredentialsPath` | **não** | vazio = push desativado | Caminho **dentro do contêiner** do JSON da service account do Firebase. |

No `.env.example` constam os **nomes** (sem valores). Para gerar a chave e gravá-la sem ecoar na tela:

```bash
printf 'APP_API_JWT_KEY=%s\n' "$(openssl rand -base64 48)" >> .env && chmod 600 .env
```

Observação: com `:?` no compose, **qualquer** comando `docker compose` que leia o arquivo de produção (inclusive `ps`, `logs`, `restart`, `down`, `exec`, usados em `deploy/deploy.sh` e scripts de validação) exige `APP_API_JWT_KEY` no ambiente/`.env` do diretório. **Ordem obrigatória no servidor:** 1) gravar `APP_API_JWT_KEY` no `.env`; 2) só então `git pull` / `deploy/deploy.sh update`. Se o `git pull` vier antes, o contêiner em execução continua no ar, mas `deploy.sh status/logs/restart/stop` passam a falhar até a variável ser definida.

Ajustes avançados (`AppApi__AccessTokenMinutes`, `AppApi__RefreshTokenDays`, `AppApi__RefreshReusoGracaSegundos`) existem no código, mas não foram expostos no compose; se precisar, adicione ao `.env`/compose.

### 6.3 Segredo do FCM (opcional): montar como arquivo somente leitura

Sem `FCM_CREDENTIALS_PATH` (ou com caminho inexistente/ilegível) o app **sobe normalmente**, registra um aviso no log (`CredentialsPath aponta para arquivo inexistente ou ilegível; push desativado`) e usa o `NullPushSender`. Nunca é logado o conteúdo da credencial.

O compose versionado **não monta nenhum arquivo** de propósito: um bind mount de um arquivo que não existe no host faz o Docker **criar um diretório** naquele caminho, que depois parece um arquivo existente. Para ativar o push, use este snippet **opt-in** (não versionar):

1. Coloque o JSON da service account no host, fora do repositório, com permissão restrita (exemplo de caminho — ajuste ao seu servidor):

   ```bash
   install -m 600 -o root -g root fcm-service-account.json <caminho-no-host>/fcm-service-account.json
   ```

2. Crie `docker-compose.override.yml` ao lado do `docker-compose.yml` (carregado automaticamente pelo `docker compose up`), com a forma longa que **recusa criar o caminho** se o arquivo faltar:

   ```yaml
   services:
     segepes-web:
       volumes:
         - type: bind
           source: <caminho-no-host>/fcm-service-account.json
           target: /run/secrets/fcm-service-account.json
           read_only: true
           bind:
             create_host_path: false
   ```

3. No `.env`:

   ```
   FCM_CREDENTIALS_PATH=/run/secrets/fcm-service-account.json
   ```

4. `docker compose up -d` e conferir no log que **não** aparece o aviso de push desativado. Se o arquivo do host faltar, o `up` falha com erro claro (em vez de criar um diretório).

O `docker-compose.override.yml` só é carregado automaticamente pelo `docker compose` **sem `-f`**, executado no diretório do `docker-compose.yml`. Comandos com `-f docker-compose.yml` explícito ignoram o override (ok para `ps`/`logs`). **Variante nginx:** com `docker compose -f docker-compose.nginx.yml ...` o override **não** é carregado — repita o bloco `volumes:` acima num arquivo próprio e passe os dois arquivos (`docker compose -f docker-compose.nginx.yml -f docker-compose.override.yml up -d`), senão o push fica desativado sem erro. O contêiner da imagem padrão roda como root, então lê o arquivo sem ajuste de dono; se a imagem passar a usar usuário não-root, ajuste dono/grupo do arquivo.

### 6.4 HML (aplicar manualmente)

Os arquivos do HML (`hml-segepes/`) ficam **fora deste repositório** e **não foram alterados** por este ramo. Para habilitar a API do app no HML, um humano deve:

1. Aplicar a migration (6.1) no **banco do HML**.
2. No `.env` do HML:

   ```
   APP_API_JWT_KEY=<gerar com: openssl rand -base64 48>
   # opcionais (padrões): APP_API_ISSUER=segepes-app, APP_API_AUDIENCE=segepes-app
   # FCM_CREDENTIALS_PATH=/run/secrets/fcm-service-account.json   (só se for ativar push)
   ```

3. No `docker-compose.yml` do HML, na lista `environment:` do serviço web:

   ```yaml
         - "AppApi__JwtKey=${APP_API_JWT_KEY:?defina APP_API_JWT_KEY no .env (mínimo 32 bytes, gere com: openssl rand -base64 48)}"
         - AppApi__Issuer=${APP_API_ISSUER:-segepes-app}
         - AppApi__Audience=${APP_API_AUDIENCE:-segepes-app}
         - Push__Fcm__CredentialsPath=${FCM_CREDENTIALS_PATH:-}
   ```

   Se o HML rodar em `ASPNETCORE_ENVIRONMENT=Development`, a chave pode faltar (o app gera uma efêmera), mas **recomenda-se definir sempre**, para os tokens sobreviverem a reinícios. Para push no HML, aplique também o snippet opt-in da seção 6.3 (com o secreto do projeto Firebase de teste).
4. Registrar no README do HML as variáveis novas.

### 6.5 Swagger do app (`app-v1`)

- O documento **`app-v1`** (título "SEGEPES App API") contém **somente** `api/app/v1/**`, com o esquema `Bearer` (botão **Authorize**: cole o `accessToken`; login e refresh não mostram cadeado). O documento `v1` (API do website) **não** inclui as rotas do app.
- **Só em Development:** UI em `/api-docs`, seletor com os dois documentos; JSON em `/swagger/app-v1/swagger.json`. Fora de Development o Swagger **não é exposto** (inclusive produção e HML não-Development).
- Em HML e produção o Swagger não existe: teste com `curl` (seção 9). O documento `app-v1` inclui as 14 operações de `aluno/**`, verificado por `DocumentoAppV1_ContemRotasDoAluno_ENenhumaRotaDoSite`.
- Configuração: `SEGEPES.Web/Extensions/SwaggerExtensions.cs` (`AddSegepesSwagger`); teste: `SEGEPES.Tests/Infrastructure/AppSwaggerDocumentTests.cs`.

---

## 7. Limitações conhecidas da fase 1

1. **Sem sincronização offline.** A API não oferece fila de lançamentos, versionamento de dados nem resolução de conflitos; isso é da **fase 3**. O portal do aluno (boletim, frequência, horário, solicitações etc.) entrou na fase 2A (seção 8); os dados do diário do **professor** ainda não têm endpoints no app. A fase 1 entrega autenticação, dispositivos, preferências, notificações e push.
2. **Notificações de nota só no lançamento em lote da API.** O aluno recebe a notificação (e o push) de nota quando as avaliações são lançadas pelo fluxo em lote da API; **lançar pela tela do diário do website não notifica**.
3. **Corpo malformado pode vir fora do envelope.** JSON inválido, ausência de campo obrigatório ou tipo errado no corpo podem ser rejeitados pelo MVC com o `ProblemDetails` padrão (`400`, `type/title/status/errors`), **sem** `success`/`code`. Trate um `400` sem `code` como requisição inválida genérica. (Nos parâmetros de `notificacoes` e `preferencias-push/{tipo}` isso foi tratado e volta no envelope.)
4. **`429` em texto puro**, sem `code` JSON (e sem `Retry-After` garantido).
5. **Access token de dispositivo revogado vale até expirar** (até 15 min, +30 s de tolerância de relógio). Rotas que consultam o dispositivo (`auth/contexto`, `auth/trocar-senha`, `devices/push-token`, refresh) já respondem `SESSAO_INVALIDA`; as de leitura (`me`, `notificacoes*`) só passam a falhar quando o token expira. `auth/contexto` e `auth/trocar-senha` também respondem `401 SESSAO_INVALIDA` quando o dispositivo **não tem mais refresh token vivo** (não revogado, não usado e não expirado) — por exemplo depois de `auth/logout` nesse aparelho, ou depois de a senha ser trocada em outro aparelho, no app ou no site. Assim um access token ainda válido não consegue abrir uma sessão nova de 30 dias.
6. **Push perdido em reinício do servidor.** A fila de push é em memória (capacidade 1000; cheia = descarta). Pushes pendentes no momento de um reinício ou com a fila cheia **não são reenviados**; a notificação, porém, está persistida e aparece em `GET notificacoes`. O app deve atualizar a lista ao abrir/voltar ao primeiro plano.
7. **Datas de notificação sem fuso** (horário do servidor, America/Sao_Paulo), enquanto as datas da sessão vêm em UTC.
8. **Rate limit por IP**: `auth/login` 10/min/IP; `auth/refresh` 120/min/IP (política própria, para não disputar com o login). Além disso, o **limitador global pré-existente do servidor (300 requisições/min por IP, janela deslizante, todas as rotas do site e do app)** também conta o tráfego do app: muitos aparelhos atrás do mesmo IP (NAT de uma escola, CGNAT de operadora) dividem esse teto. Particionar por dispositivo/usuário é item da **fase 2**.
9. **Aviso de operação:** trocar `APP_API_JWT_KEY` derruba os access tokens vigentes (os apps renovam via refresh); migration e variáveis são pré-requisitos manuais (seção 6).

---

## 8. API do aluno (fase 2A)

Rotas do portal do aluno sob `/api/app/v1/aluno/**` (controller `AppAlunoController`; DTOs em `Infrastructure/AppApi/AppAlunoModels.cs`; regra nos serviços compartilhados com o site `IPortalAlunoService` e `IPortalAlunoSolicitacaoService`). Valem as convenções da seção 1 (envelope `ApiResponse<T>`, camelCase, enums como texto, erro `{ success:false, code, message }`).

### 8.1 Regras gerais

- **Perfil e escopo.** Todas as rotas exigem token do contexto **Aluno**. Token de outro perfil (ex.: Professor) → `403 PERFIL_NAO_DISPONIVEL_NO_APP`. O aluno e a instituição vêm **sempre do token**; nenhuma rota recebe id de aluno, de usuário ou de instituição. Trocou de contexto (`auth/contexto`)? Descarte todo o cache do aluno.
- **Todo `404` de `aluno/**` é idêntico.** `{ "success": false, "code": "NAO_ENCONTRADO", "message": "Recurso não encontrado." }` para "não existe", "é de outro aluno", "é de outra instituição", "ainda não liberado" etc. O app não consegue (nem deve tentar) distinguir os casos.
- **`alunoTurmaId` (query, opcional)** nas rotas `boletim`, `frequencia`, `horario`, `disciplinas/{id}/conteudos` e `carteirinha`:
  - Ausente: o servidor escolhe a matrícula **ativa mais recente**; sem nenhuma ativa, a mais recente entre as que o portal exibe. (`GET aluno/turmas` lista as opções; use o campo `alunoTurmaId` de cada item.)
  - Id de **outro aluno**, inexistente ou de outra instituição → `404`. Texto não numérico, negativo ou decimal → `400 REQUISICAO_INVALIDA` (`"Parâmetro alunoTurmaId inválido."`).
  - Id **do próprio aluno, porém de matrícula inativa**: em `boletim`, `frequencia`, `horario` e `conteudos` o servidor **usa essa matrícula** (histórico). Em `carteirinha` (só matrícula ativa, como no site) o servidor **cai na matrícula ativa mais recente**; sem nenhuma ativa → `404`.
  - A resposta de `boletim` e `frequencia` traz `alunoTurmaId`: a matrícula efetivamente usada.
- **Aluno sem matrícula:** `GET aluno/turmas` devolve lista vazia (`200`); as demais rotas que dependem de matrícula respondem `404`. Aluno cujo vínculo não tem cadastro de aluno: `404` em todas.
- **O app não calcula nada.** Nota total, situação, percentual de frequência, totais de aulas/faltas: tudo vem pronto do servidor e é só exibido. Não some, não faça média e **não derive situação**: mostre as strings `situacao`/`situacaoFinal` exatamente como chegam (valores em 8.3) e não conclua "aprovado/reprovado" a partir de notas ou frequência.
- **Disciplina sem dado acadêmico a mostrar** (dispensada, com notas ocultas, "Ainda nao cursada", ou linha da grade sem registro do aluno) vem com os campos de nota, faltas e percentual **nulos**, nunca zero. Mostre "—" (ou o rótulo da `situacao`), nunca `0`.
- **`notaTotal` não é média.** É a **soma das notas finais** das disciplinas avaliáveis, calculada pelo servidor (`IConsolidacaoService.GerarBoletimAluno`; "Nota Total" nas telas do site). O app **não deve chamá-la de "média"**, **não deve recalculá-la** e deve exibir o valor recebido.
- **Datas e horas.**
  - `geradoEm` (boletim e frequência) está em **UTC**, com offset `+00:00` (ex.: `2026-12-12T13:20:00+00:00`).
  - `emitidaEm`/`expiraEm` (carteirinha) e `criadaEm`/`atualizadaEm`/`previstaPara` (solicitações) e `em` (mensagens) vêm com o **deslocamento do servidor** (hoje America/Sao_Paulo, ex.: `-03:00`), porque o banco guarda horário local. **Interprete pelo instante** (`DateTimeOffset`/`DateTime.parse` com offset) e converta para o fuso do aparelho; nunca pelo relógio de parede da string, e nunca assuma UTC.
  - `data` de uma aula é só data (`yyyy-MM-dd`), sem fuso. `hora` do horário é `HH:mm`.
- **Dia da semana:** `diaSemana` é o número (0 = domingo ... 6 = sábado) e `diaSemanaNome` um texto do servidor (ex.: "Segunda-Feira"). Localize a partir do **número**.
- **Cache.** `aluno/foto` e `aluno/solicitacoes/{id}/arquivo` respondem `Cache-Control: private, no-store`: não guarde em cache compartilhado/CDN; se guardar localmente, apague no logout e na troca de contexto.
- **Id fora do formato** (`{id}` não numérico ou maior que um inteiro de 32 bits) não casa a rota e cai no `404 NAO_ENCONTRADO` de rota inexistente.

### 8.2 Rotas

Todas `Auth = Bearer (Aluno)`. "Sucesso" descreve o conteúdo de `data`. Erros comuns (seção 8.5) não se repetem.

| Método e rota | Parâmetros / corpo | Sucesso | Erros específicos |
|---|---|---|---|
| `GET aluno/turmas` | — | `200` lista de `TurmaAluno`: `{ alunoTurmaId, nomeTurma, curso, periodoLetivo, situacao, ativa }` (por ano e período, mais recente primeiro). Sem matrícula: `[]` | `404` (vínculo sem cadastro de aluno) |
| `GET aluno/boletim` | query `alunoTurmaId?` | `200` `Boletim` (8.3) | `400` (`alunoTurmaId` malformado); `404` |
| `GET aluno/frequencia` | query `alunoTurmaId?` | `200` `Frequencia`: `{ alunoTurmaId, frequenciaGeral, frequenciaMinimaAprovacao, geradoEm, disciplinas: [{ alunoDisciplinaId, nomeDisciplina, totalAulas, totalFaltas, percentualFrequencia, dispensado }] }` | `400`; `404` |
| `GET aluno/horario` | query `alunoTurmaId?` | `200` lista `{ diaSemana, diaSemanaNome, hora, nomeDisciplina }`, por dia e hora | `400`; `404` |
| `GET aluno/disciplinas/{alunoDisciplinaId}/conteudos` | path `alunoDisciplinaId`; query `alunoTurmaId?` | `200` lista `{ data, conteudo, presenca }` das aulas **ministradas**, mais recentes primeiro. `conteudo` é `null` quando o professor não descreveu a aula (o app mostra um texto padrão). `presenca`: `Presente`, `Falta`, `FaltaJustificada` ou `Indefinido` | `400`; `404` (disciplina que não é do aluno **nesta matrícula**, inexistente, de outra instituição, ou id `<= 0`) |
| `GET aluno/carteirinha` | query `alunoTurmaId?` | `200` `Carteirinha` (8.4). **Pode emitir a carteirinha** (ver aviso abaixo) | `400`; `404` (sem matrícula ativa; nada é emitido) |
| `GET aluno/foto` | — | `200` bytes de `image/jpeg` (foto do próprio usuário) ou, sem foto, o `image/png` padrão do site. Confira o `Content-Type` | `404` |
| `GET aluno/solicitacoes/tipos` | — | `200` lista `{ id, nome, descricao, exigeAnexoAluno, prazoDiasPadrao }` dos tipos de documento **ativos** da instituição | `404` |
| `GET aluno/solicitacoes` | — | `200` lista `SolicitacaoResumo` (8.4), da mais recente para a mais antiga | `404` |
| `POST aluno/solicitacoes` | JSON (8.4) | `201` `ApiResponse<SolicitacaoResumo>` + cabeçalho `Location` (URL do detalhe) | `400` (8.4); `404` |
| `GET aluno/solicitacoes/{id}` | — | `200` `SolicitacaoDetalhe` (8.4) | `404` |
| `POST aluno/solicitacoes/{id}/mensagens` | `{ "mensagem": "..." }` | `204` | `400` (vazia, acima de 2000 caracteres, solicitação encerrada, corpo inválido); `404` |
| `POST aluno/solicitacoes/{id}/cancelar` | sem corpo | `204` | `400` ("Apenas solicitações pendentes podem ser canceladas."); `404` |
| `GET aluno/solicitacoes/{id}/arquivo` | — | `200` PDF (8.4) | `404` (qualquer negativa, sem motivo) |

> **Aviso: `GET aluno/carteirinha` escreve.** Como no site, se o aluno ainda não tem carteirinha o servidor **emite** uma (grava no banco) e devolve a nova. Não chame a rota "só para testar" com um aluno real; em teste, use um aluno de teste.

### 8.3 Boletim

`GET aluno/boletim`. Campos:

| Campo | Tipo | Observação |
|---|---|---|
| `alunoTurmaId` | int | matrícula usada |
| `nomeTurma`, `anoLetivo` | string | |
| `situacaoFinal` | string | texto do servidor, **exibido como veio** (valores abaixo) |
| `notaTotal` | number \| null | **soma** das notas finais das disciplinas avaliáveis (não é média; ver 8.1). `null` sem disciplina avaliável |
| `frequenciaGeral` | number \| null | percentual geral calculado pelo servidor; `null` sem disciplina avaliável |
| `notaMinimaAprovacao`, `frequenciaMinimaAprovacao` | number | política da turma, só para exibir |
| `geradoEm` | datetime UTC | |
| `disciplinas[]` | | abaixo |

Disciplina: `alunoDisciplinaId`, `nomeDisciplina`, `nomeModulo`, `cargaHoraria`, `dispensado`, `situacao`, `notaFinal`, `notaRecuperacao`, `notaFinalComRecuperacao` (todas `number | null`), `etapas` (`[{ nomeEtapa, numeroEtapa, nota }]` ou `null`).

**Valores de `situacao` e `situacaoFinal`** (texto do servidor, com a grafia exata abaixo, sem acento nos dois últimos). O app **exibe a string recebida e não deriva situação própria** (não conclui "aprovado" nem "reprovado" de nota, frequência ou destes textos):

| Campo | Caminho normal (turma com módulos não cancelados) | Só em caminhos de saída antecipada |
|---|---|---|
| `situacao` (disciplina) | `Dispensado` (dispensada); senão pelo status do módulo: `Em andamento` (módulo ativo ou em fechamento), `Concluido` (módulo fechado), `Ainda nao cursada` (demais). Disciplina que não pertence a nenhum módulo da turma mantém o texto da consolidação (ex.: `Aprovado`, `Reprovado`, `Recuperação`) ou `Em andamento` se vier vazio | texto da consolidação (ex.: `Aprovado`, `Reprovado`, `Recuperação`) |
| `situacaoFinal` | `Sem disciplinas`, `Dispensado` (todas dispensadas), `Em andamento` (alguma disciplina não dispensada em andamento), `Concluido` (todas as não dispensadas concluídas), `Ainda nao cursada` (todas ainda não cursadas), `Parcial` (qualquer outra mistura) | texto da consolidação: `Aprovado`, `Reprovado`, `Em Recuperação`, `Em Andamento`, `Desistente`, `Remanejado`, `Sem disciplinas` |

"Saída antecipada" = o servidor devolve o boletim da consolidação sem o ajuste do portal: turma sem módulos não cancelados, turma não encontrada ou matrícula/instituição fora de contexto. Na prática o app recebe sobretudo os valores do caminho normal, mas deve tolerar qualquer texto. **`Concluido` significa módulo encerrado, não aprovação.**

- **`alunoDisciplinaId = 0`** significa **"sem conteúdo disponível"**: é uma linha da grade do módulo sem registro do aluno (não é uma disciplina real). Não chame `conteudos` com 0 (responde `404`); desabilite o acesso ao conteúdo dessa linha.
- Dispensada, com notas ocultas, `"Ainda nao cursada"` (grafia exata, sem acento) ou `alunoDisciplinaId = 0`: `notaFinal`, `notaRecuperacao`, `notaFinalComRecuperacao` e `etapas` vêm `null` (nunca zero) e, em `frequencia`, `totalAulas`, `totalFaltas` e `percentualFrequencia` também.

Exemplo (valores fictícios; uma disciplina dispensada e uma linha sem registro):

```json
{
  "success": true, "message": null, "errors": null, "timestamp": "2026-12-12T13:20:00Z",
  "data": {
    "alunoTurmaId": 1201,
    "nomeTurma": "Turma Exemplo A",
    "anoLetivo": "2026",
    "situacaoFinal": "Parcial",
    "notaTotal": 143.5,
    "frequenciaGeral": 90.25,
    "notaMinimaAprovacao": 60,
    "frequenciaMinimaAprovacao": 75,
    "geradoEm": "2026-12-12T13:20:00+00:00",
    "disciplinas": [
      {
        "alunoDisciplinaId": 5001, "nomeDisciplina": "Matemática Exemplo", "nomeModulo": "Módulo I",
        "cargaHoraria": 80, "dispensado": false, "situacao": "Concluido",
        "notaFinal": 78.5, "notaRecuperacao": null, "notaFinalComRecuperacao": 78.5,
        "etapas": [
          { "nomeEtapa": "1ª Etapa", "numeroEtapa": 1, "nota": 38.0 },
          { "nomeEtapa": "2ª Etapa", "numeroEtapa": 2, "nota": 40.5 }
        ]
      },
      {
        "alunoDisciplinaId": 5002, "nomeDisciplina": "Português Exemplo", "nomeModulo": "Módulo I",
        "cargaHoraria": 60, "dispensado": false, "situacao": "Concluido",
        "notaFinal": 65.0, "notaRecuperacao": null, "notaFinalComRecuperacao": 65.0,
        "etapas": [
          { "nomeEtapa": "1ª Etapa", "numeroEtapa": 1, "nota": 30.0 },
          { "nomeEtapa": "2ª Etapa", "numeroEtapa": 2, "nota": 35.0 }
        ]
      },
      {
        "alunoDisciplinaId": 5003, "nomeDisciplina": "Artes Exemplo", "nomeModulo": "Módulo I",
        "cargaHoraria": 40, "dispensado": true, "situacao": "Dispensado",
        "notaFinal": null, "notaRecuperacao": null, "notaFinalComRecuperacao": null, "etapas": null
      },
      {
        "alunoDisciplinaId": 0, "nomeDisciplina": "Informática Exemplo", "nomeModulo": "Módulo II",
        "cargaHoraria": 40, "dispensado": false, "situacao": "Ainda nao cursada",
        "notaFinal": null, "notaRecuperacao": null, "notaFinalComRecuperacao": null, "etapas": null
      }
    ]
  }
}
```

(A disciplina dispensada e a linha com `alunoDisciplinaId` 0 não entram na `notaTotal` nem na `frequenciaGeral`: 78,5 + 65,0 = 143,5. `situacaoFinal` é `Parcial` porque, entre as não dispensadas, há `Concluido` e `Ainda nao cursada`.)

### 8.4 Carteirinha e solicitações

**Carteirinha** (`GET aluno/carteirinha`). Sem CPF. O servidor **não envia imagem**: o app desenha o QR a partir de `urlValidacao` (rota pública de validação do site). `emitidaEm`/`expiraEm` com o deslocamento do servidor (8.1); `expiraEm` pode ser `null`.

```json
{
  "success": true, "message": null, "errors": null, "timestamp": "2026-12-12T13:21:00Z",
  "data": {
    "nome": "Aluno Exemplo",
    "matricula": "2026000123",
    "nomeInstituicao": "Instituição Exemplo",
    "curso": "Curso Técnico Exemplo",
    "turma": "Turma Exemplo A",
    "urlValidacao": "https://exemplo.invalid/carteirinha/validar/TOKEN-EXEMPLO",
    "emitidaEm": "2026-03-02T09:00:00-03:00",
    "expiraEm": "2026-12-31T23:59:59-03:00"
  }
}
```

**Fluxo do documento final: "aluno solicita → secretaria anexa/gera o PDF → status Pronto → push → app baixa".**

1. O app lista `GET aluno/solicitacoes/tipos` e abre a solicitação com `POST aluno/solicitacoes` (status `Pendente`).
2. A secretaria atende **no site**: analisa, muda o status e anexa o PDF final ou o gera (a declaração de matrícula tem gerador automático; os demais tipos entram por envio de PDF pela secretaria). A fase 2A **não** tem rota para o aluno enviar anexo: `exigeAnexoAluno` do tipo é só informativo.
3. Cada mudança de status cria uma notificação do aluno (`entidadeRelacionadaTipo = "SolicitacaoAluno"`, `entidadeRelacionadaId` = id da solicitação) e, com o FCM configurado e a preferência ligada, o push genérico "Sua solicitação foi atualizada." (seção 5). Ao receber, o app abre `GET aluno/solicitacoes/{entidadeRelacionadaId}`.
4. Quando `temArquivo = true`, o app oferece `GET aluno/solicitacoes/{id}/arquivo`.

- **`temArquivo`** é `true` somente quando existe arquivo final **e** o status é `Pronto`, `Entregue` ou `Concluida`. Fora disso o download responde `404` (igual a qualquer outra negativa) mesmo que a secretaria já tenha anexado o PDF.
- **Substituir o arquivo.** Se a secretaria **trocar o PDF** com a solicitação já em `Pronto`, o que o app baixa passa a ser o novo, **sem novo push** e sem mudança no JSON do detalhe. O app não deve assumir que um PDF baixado antes continua sendo o atual; ofereça "baixar de novo" e não use cache.
- **Download.** `200`, `Content-Type: application/pdf` (sempre, qualquer que seja o tipo guardado), `Content-Disposition: attachment` com nome **saneado** (só letras, dígitos, `-`, `_`, `.`; termina em `.pdf`), `Cache-Control: private, no-store`, `X-Content-Type-Options: nosniff`. Qualquer negativa (inexistente, de outro aluno ou instituição, sem arquivo, status que ainda não libera, arquivo ausente ou vazio) é o **mesmo** `404 NAO_ENCONTRADO`. **Falha real de infraestrutura** (banco, timeout) é `500 ERRO_INTERNO` e não vira 404: o app pode oferecer "tentar de novo".

**Criar solicitação** (`POST aluno/solicitacoes`, JSON, corpo de no máximo **16 KB**):

```json
{ "tipo": "Outros", "descricao": "Preciso de ...", "finalidade": "Apresentar no estágio", "alunoTurmaId": 1201, "tipoDocumentoSolicitacaoId": 3 }
```

| Campo | Regra |
|---|---|
| `descricao` | **Sempre obrigatória** (também com tipo de catálogo). Máx. **1000** caracteres |
| `tipo` | **Nome** do enum, sem diferenciar caixa: `SegundaViaDeclaracao`, `HistoricoEscolarOficial`, `DeclaracaoEspecial`, `AtestadoConclusao`, `Transferencia`, `TrancamentoMatricula`, `RevisaoNota`, `JustificativaFalta`, `Outros`. Número não vale. Nome desconhecido → `400` ("Tipo da solicitação inválido."). Sem `tipoDocumentoSolicitacaoId` o `tipo` é obrigatório. Com `tipoDocumentoSolicitacaoId` e sem `tipo`, a solicitação é gravada com o tipo legado do catálogo ou, se o tipo do catálogo não tiver um, como `Outros`. Quando o tipo do catálogo **tem** tipo legado, ele **vence**: um `tipo` enviado junto é ignorado (mas, se for um nome desconhecido, ainda dá `400`) |
| `tipoDocumentoSolicitacaoId` | Opcional; id de `GET aluno/solicitacoes/tipos`. Tipo inexistente, inativo ou de outra instituição → `400` ("O tipo de documento selecionado não está disponível.") |
| `alunoTurmaId` | Opcional; precisa ser matrícula do próprio aluno, senão `400` ("A turma selecionada não pertence ao aluno autenticado.") |
| `finalidade` | Opcional. Máx. **500** caracteres (sem contar espaços nas pontas) |

Todo erro de regra é `400 REQUISICAO_INVALIDA` com a `message` da regra (exiba ao usuário) e **nada é criado**. Corpo vazio, `null`, JSON malformado, campo com tipo errado ou maior que 16 KB também é `400 REQUISICAO_INVALIDA` (aqui, no envelope do app; não há `ProblemDetails`).

**Mensagem** (`POST aluno/solicitacoes/{id}/mensagens`): `{ "mensagem": "..." }`, obrigatória, até **2000** caracteres (sem contar espaços nas pontas). Só enquanto a solicitação **não estiver encerrada**.

**`SolicitacaoResumo`** (lista e resposta do `POST`): `{ id, protocolo, tipo, status, criadaEm, atualizadaEm }`. `tipo` e `status` são o **nome** do enum (`status`: `Pendente`, `EmAnalise`, `Aprovada`, `Concluida`, `Rejeitada`, `Cancelada`, `AguardandoComplemento`, `EmProducao`, `Pronto`, `Entregue`, `Indeferido`; mostre rótulos próprios; um valor novo desconhecido deve cair num rótulo genérico, não quebrar). `atualizadaEm` pode ser `null`.

**`SolicitacaoDetalhe`**: os mesmos campos do resumo, **exceto `atualizadaEm`** (o detalhe não a traz), mais `descricao`, `finalidade`, `resposta` (texto da secretaria ao aluno, pode ser `null`), `previstaPara` (pode ser `null`), `podeCancelar`, `podeEnviarMensagem`, `temArquivo` e `mensagens`.

- `podeCancelar` é `true` **somente** em `Pendente`.
- `podeEnviarMensagem` é `true` quando a solicitação **não está encerrada** (regra do site): encerradas são `Concluida`, `Entregue`, `Rejeitada`, `Indeferido` e `Cancelada`. Não é só "aguardando complemento".
- `mensagens` traz **somente as visíveis ao aluno**, da mais antiga para a mais nova. `autor` é `"Você"` (resposta do próprio aluno) ou `"Secretaria"` (qualquer outro autor); nenhum nome de servidor sai. Observação interna da secretaria e comentários internos **nunca** saem.
- O id do arquivo final não sai; use a rota de download.

```json
{
  "success": true, "message": null, "errors": null, "timestamp": "2026-12-12T13:22:00Z",
  "data": {
    "id": 9001,
    "protocolo": "20261201-9001",
    "tipo": "DeclaracaoEspecial",
    "status": "Pronto",
    "descricao": "Declaração de matrícula para apresentar no estágio.",
    "finalidade": "Estágio",
    "resposta": "Documento disponível para download.",
    "criadaEm": "2026-12-01T10:15:00-03:00",
    "previstaPara": "2026-12-08T00:00:00-03:00",
    "podeCancelar": false,
    "podeEnviarMensagem": true,
    "temArquivo": true,
    "mensagens": [
      { "autor": "Secretaria", "texto": "Pode retirar o documento no app.", "em": "2026-12-05T14:02:00-03:00" },
      { "autor": "Você", "texto": "Obrigado!", "em": "2026-12-05T14:30:00-03:00" }
    ]
  }
}
```

### 8.5 Erros das rotas do aluno

| HTTP | `code` | Quando nas rotas `aluno/**` |
|---|---|---|
| 400 | `REQUISICAO_INVALIDA` | `alunoTurmaId` malformado; corpo/campo inválido, limite de tamanho, tipo desconhecido, regra de solicitação (descrição vazia, turma ou tipo de documento indisponível, solicitação encerrada ou não pendente, mensagem vazia). Exiba a `message` |
| 401 | `NAO_AUTENTICADO` | Sem bearer, bearer inválido/expirado ou token sem as claims esperadas: um `auth/refresh` e repetir uma vez (seção 4) |
| 403 | `SENHA_TROCA_OBRIGATORIA` | Token com troca de senha pendente (checado **antes** do perfil) |
| 403 | `PERFIL_NAO_DISPONIVEL_NO_APP` | Token de contexto que não é Aluno (ex.: Professor) |
| 404 | `NAO_ENCONTRADO` | Recurso inexistente **ou** que não é do aluno (indistinguíveis), aluno sem matrícula, arquivo não liberado, rota inexistente (inclui `{id}` fora do formato) |
| 429 | — (texto puro) | Limitador global (300/min/IP). Não leia JSON |
| 500 | `ERRO_INTERNO` | Falha inesperada ou de infraestrutura (inclui o download do arquivo). Mensagem genérica; pode tentar de novo |
| 503 | `MANUTENCAO` | Modo manutenção (a `message` pode vir vazia; mantenha a sessão) |

`401 SESSAO_INVALIDA` e `CREDENCIAIS_INVALIDAS` pertencem às rotas de `auth/*` (seção 4). Nenhuma rota do aluno devolve `403 SEM_PERMISSAO`.

---

## 9. Testar com curl

O HML é testado com `curl` (o Swagger só existe em Development). **Use somente placeholders**: nunca cole CPF, senha, token ou host reais neste guia, em ticket, chat ou histórico compartilhado.

> **Cuidados.** O login usa **credenciais reais** do ambiente: use um **aluno de teste** (e um professor de teste para o item 9.5). `GET aluno/carteirinha` **pode emitir** a carteirinha (grava, como no site). `POST aluno/solicitacoes` cria uma solicitação de verdade na secretaria. Ao final, faça logout e apague as variáveis (seção 9.6). Requer `curl` e `jq`.

### 9.1 Variáveis e login

```bash
HOST="https://<host-do-ambiente>"          # sem barra final
BASE="$HOST/api/app/v1"
CPF="<cpf-do-aluno-de-teste>"
DEVICE_ID="curl-teste-001"                 # instalacaoId: qualquer texto de até 64 caracteres
read -rs -p "Senha: " SENHA; echo          # não grava a senha no histórico
export CPF SENHA                           # exportadas para o jq ler do ambiente (a senha não vai na linha de comando, logo não aparece em `ps`)

# login (jq monta o JSON com escape correto; o corpo segue por stdin)
RESP=$(jq -n --arg dev "$DEVICE_ID" \
  '{cpf:$ENV.CPF, senha:$ENV.SENHA, instalacaoId:$dev, plataforma:"Android", versaoApp:"0.0.0-curl", modelo:"curl"}' \
  | curl -sS -X POST "$BASE/auth/login" -H 'Content-Type: application/json' -d @-)
echo "$RESP" | jq '{deveTrocarSenha: .data.deveTrocarSenha, contexto: .data.contextoAtual}'   # nunca imprima os tokens
TOKEN=$(echo "$RESP" | jq -r '.data.accessToken')
REFRESH=$(echo "$RESP" | jq -r '.data.refreshToken')
```

O contexto inicial prefere Professor sobre Aluno; se o usuário tiver os dois perfis, troque para Aluno antes dos passos abaixo:

```bash
RESP=$(curl -sS -X POST "$BASE/auth/contexto" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"instituicaoId": <id-da-instituicao>, "perfil": "Aluno"}')
TOKEN=$(echo "$RESP" | jq -r '.data.accessToken'); REFRESH=$(echo "$RESP" | jq -r '.data.refreshToken')
```

Quando o access token expirar (15 min, `401 NAO_AUTENTICADO`), renove (o refresh é rotativo: guarde os **dois** novos):

```bash
RESP=$(jq -n --arg r "$REFRESH" --arg dev "$DEVICE_ID" '{refreshToken:$r, instalacaoId:$dev}' \
  | curl -sS -X POST "$BASE/auth/refresh" -H 'Content-Type: application/json' -d @-)
TOKEN=$(echo "$RESP" | jq -r '.data.accessToken'); REFRESH=$(echo "$RESP" | jq -r '.data.refreshToken')
```

Se `deveTrocarSenha` for `true`, só `auth/trocar-senha`, `me` e `auth/logout` funcionam (seção 2); troque a senha antes.

### 9.2 As 14 rotas do aluno (GET)

```bash
# atalho: GET autenticado, mostra o corpo e o status HTTP
aluno_get() { curl -sS -w '\nHTTP %{http_code}\n' -H "Authorization: Bearer $TOKEN" "$BASE/$1"; }

aluno_get "aluno/turmas"                                    # 1
ALUNO_TURMA_ID="<alunoTurmaId-de-uma-turma>"                # opcional nas rotas abaixo; vem de aluno/turmas
aluno_get "aluno/boletim"                                   # 2 (matrícula padrão)
aluno_get "aluno/boletim?alunoTurmaId=$ALUNO_TURMA_ID"      #   (matrícula escolhida)
aluno_get "aluno/frequencia"                                # 3
aluno_get "aluno/horario"                                   # 4
ALUNO_DISCIPLINA_ID="<alunoDisciplinaId-do-boletim>"        # nunca 0
aluno_get "aluno/disciplinas/$ALUNO_DISCIPLINA_ID/conteudos"                             # 5
aluno_get "aluno/disciplinas/$ALUNO_DISCIPLINA_ID/conteudos?alunoTurmaId=$ALUNO_TURMA_ID" #   (com matrícula)
aluno_get "aluno/carteirinha"                               # 6  ATENÇÃO: pode emitir a carteirinha
aluno_get "aluno/solicitacoes/tipos"                        # 8
aluno_get "aluno/solicitacoes"                              # 9 (lista)
```

A rota 7, a foto, devolve binário: grave em arquivo e veja os cabeçalhos (`Content-Type` é `image/jpeg`, ou `image/png` para a foto padrão; `Cache-Control: private, no-store`):

```bash
curl -sS -D - -o foto.img -H "Authorization: Bearer $TOKEN" "$BASE/aluno/foto"          # 7
file foto.img
```

### 9.3 Criar, consultar, responder e cancelar uma solicitação (rotas 10 a 13)

```bash
# criar (rota 10; 201 + Location). Com tipo legado por nome:
RESP=$(curl -sS -X POST "$BASE/aluno/solicitacoes" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"tipo":"Outros","descricao":"Teste via curl - pode cancelar","finalidade":"Teste"}')
echo "$RESP" | jq .
ID=$(echo "$RESP" | jq -r '.data.id')

# ou com tipo do catálogo (id de aluno/solicitacoes/tipos); "descricao" continua obrigatória:
#   -d '{"tipoDocumentoSolicitacaoId": <id-do-tipo>, "descricao": "Teste via curl"}'

aluno_get "aluno/solicitacoes/$ID"                          # 11 (detalhe)

# 12: enviar mensagem (204, sem corpo)
curl -sS -w 'HTTP %{http_code}\n' -X POST "$BASE/aluno/solicitacoes/$ID/mensagens" \
  -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d '{"mensagem":"Mensagem de teste via curl"}'
aluno_get "aluno/solicitacoes/$ID"                          # a mensagem aparece como autor "Você"

# 13: cancelar (204; só enquanto Pendente, senão 400)
curl -sS -w 'HTTP %{http_code}\n' -X POST "$BASE/aluno/solicitacoes/$ID/cancelar" -H "Authorization: Bearer $TOKEN"
```

### 9.4 Baixar o arquivo final

Só responde `200` quando a secretaria já anexou/gerou o PDF e o status é `Pronto`, `Entregue` ou `Concluida` (use o id de uma solicitação assim; caso contrário o resultado é `404`). `-D -` imprime os cabeçalhos; `-o` grava o PDF:

```bash
curl -sS -D - -o documento.pdf -H "Authorization: Bearer $TOKEN" "$BASE/aluno/solicitacoes/$ID/arquivo"   # 14
head -c 5 documento.pdf; echo        # deve imprimir %PDF-
```

Nos cabeçalhos confira `Content-Type: application/pdf`, `Content-Disposition: attachment; filename=...`, `Cache-Control: private, no-store` e `X-Content-Type-Options: nosniff`. Em caso de `404`, o corpo gravado em `documento.pdf` é o JSON de erro, não um PDF.

### 9.5 Checagem negativa: token de professor em `aluno/**`

```bash
# login com um professor de teste (mesmo procedimento de 9.1; contexto Professor), guardando em TOKEN_PROF
read -rs -p "Senha do professor de teste: " SENHA_PROF; echo
export CPF_PROF="<cpf-do-professor-de-teste>" SENHA_PROF       # no ambiente, não na linha de comando
TOKEN_PROF=$(jq -n --arg dev "$DEVICE_ID-prof" \
  '{cpf:$ENV.CPF_PROF, senha:$ENV.SENHA_PROF, instalacaoId:$dev, plataforma:"Android", versaoApp:"0.0.0-curl", modelo:"curl"}' \
  | curl -sS -X POST "$BASE/auth/login" -H 'Content-Type: application/json' -d @- | jq -r '.data.accessToken')

curl -sS -i -H "Authorization: Bearer $TOKEN_PROF" "$BASE/aluno/turmas"
# esperado: HTTP/1.1 403  e  {"success":false,"code":"PERFIL_NAO_DISPONIVEL_NO_APP","message":"..."}
```

Outras negativas úteis: sem `Authorization` → `401 NAO_AUTENTICADO`; `aluno/solicitacoes/<id-de-outro-aluno>` e `aluno/boletim?alunoTurmaId=<matricula-de-outro-aluno>` → `404 NAO_ENCONTRADO` idêntico ao de um id inexistente.

### 9.6 Encerrar

```bash
curl -sS -w 'HTTP %{http_code}\n' -X POST "$BASE/auth/logout" -H "Authorization: Bearer $TOKEN"     # 204
unset TOKEN REFRESH CPF SENHA CPF_PROF SENHA_PROF TOKEN_PROF
```
