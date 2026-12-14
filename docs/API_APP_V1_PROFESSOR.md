> **Cópia de referência.** A fonte de verdade é `docs/central/guias/API_APP_V1_PROFESSOR.md` no repositório do backend (SEGEPES), branch `feat/app-fase3-professor-backend`. Se mudar lá, atualize esta cópia; em divergência, vale o backend.

# API do app mobile — professor (`/api/app/v1/professor/**`)

**Status: implementado** na branch `feat/app-fase3-professor-backend` (fechamento do contrato em 14/12/2026; ainda **não publicado** em HML nem em produção). Contrato v1 aprovado pelo usuário em 13/12/2026; esta revisão (**v1.1**) foi conferida rota a rota e código a código contra o servidor e corrigida onde divergia. Fase 3 do app. Público: quem desenvolve o app Flutter (lado do professor) e quem opera o servidor. Complementa [API_APP_V1.md](API_APP_V1.md) (fase 1: login, refresh, dispositivos; fase 2A: aluno). Tudo que está definido lá (envelopes, `Authorization: Bearer`, JSON camelCase, enums como texto, `404`/`403`/`503` em JSON, `429` em texto puro) vale aqui.

> Escrito a partir do código: `SEGEPES.Web/Controllers/AppApi/AppProfessorController.cs`, `SEGEPES.Web/Infrastructure/AppApi/AppApiErroDetalhado.cs` e `AppSyncRateLimit.cs`, os serviços `SEGEPES.Application/Services/ProfessorApp*.cs`, os DTOs em `SEGEPES.Application/Models/ProfessorApp/` e os códigos em `ProfessorAppCodigo`. Em divergência entre este documento e o servidor, **vale o servidor**, e este documento deve ser corrigido. O passo a passo para quem escreve o app (fila offline, sincronização, conflitos e testes manuais) está em [API_APP_V1_PROFESSOR_APP.md](API_APP_V1_PROFESSOR_APP.md).

> **Decisões que mudaram em relação à versão aprovada (13/12/2026)** — leia antes de tudo:
>
> 1. **Troca de professor (§8, item 3; §1; §6).** A versão aprovada dizia que "registros de datas anteriores à troca continuam do professor anterior" e que a fila antiga dele "pode ser recusada com `SEM_PERMISSAO_DISCIPLINA`". **O servidor faz diferente:** no `sync`, o escopo é conferido na **data da captura** (o dia em que o professor lançou no aparelho). Se nessa data ele **já não estava atribuído** à disciplina, a operação volta **`recusado` `NAO_ENCONTRADO`** (como se a aula/avaliação não existisse), **mesmo que a aula seja de antes da troca**. O professor substituído não grava mais nada pelo app depois da troca (dentro da tolerância de 7 dias o relógio de captura é declarado pelo aparelho, ver [§4.2](#42-relógio-e-tolerância)); o que ele lançou no aparelho **antes** da troca ainda sobe. `SEM_PERMISSAO_DISCIPLINA` só aparece quando o professor está atribuído hoje (ou na data da captura), mas **não estava** na data da aula/avaliação (por exemplo, quem assumiu a disciplina no meio do período e tenta lançar uma aula anterior). Escolha restritiva de propósito: nenhum direito novo para quem saiu.
> 2. **Ordem das chamadas no `sync` (§4.4):** por data da aula em **todo o lote** (não "dentro da mesma disciplina").
> 3. **`operationId` (§4.1):** precisa ser um **UUID de 36 caracteres** (`8-4-4-4-12`); fora disso a **operação** é recusada (`REQUISICAO_INVALIDA`), a requisição não.
> 4. **Cancelar aula (§5.1)** também recusa por módulo (`MODULO_NAO_PERMITE`) e período (`PERIODO_ENCERRADO`), não só por congelamento e escopo.
> 5. **`OCUPADO` nas rotas online** responde **`409`** (a versão aprovada só citava `409` para `CONFLITO_VERSAO`); `AVALIACAO_TEM_NOTAS` também é `409`.
> 6. **Correção residual na chamada (§4.6):** o `sync` só libera o bloqueio de módulo ou de período quando **as três** condições valem: (a) o **período não está `Aberto`** (`EmFechamento` ou `Encerrado`); (b) há **janela excepcional** de fechamento vigente na **data da captura**; (c) a disciplina **não** está congelada (sem fechamento concluído nem pauta oficial congelada). Um bloqueio **só do módulo** com o período `Aberto` **nunca** é liberado, e a janela sozinha não basta. É a regra do site (`ElegivelCorrecaoResidual`). O pacote é mais conservador e mostra essas aulas como bloqueadas.
> 7. **Corpo das avaliações (§5.2):** campos além dos listados são **ignorados** (não gravam nada), não recusados.
> 8. **Detalhes que o servidor ainda não devolve (§6):** `statusFechamento` e `statusPauta` não vêm em `detalhes`; `statusPeriodo` pode faltar em `PERIODO_ENCERRADO` no `sync`. Lacuna conhecida.
> 9. **Auditoria do conteúdo e do motivo de cancelamento** guarda só o **tamanho** do texto, não o texto (§7).

Atalhos: [Regras gerais](#1-regras-gerais) · [Rotas](#2-mapa-das-rotas) · [Leitura](#3-leitura-download-para-o-aparelho) · [Sincronização](#4-sincronização-offline-post-professorsync) · [Rotas online](#5-rotas-só-online) · [Erros](#6-códigos) · [Servidor e deploy](#7-o-que-mudou-no-servidor-e-deploy) · [Em aberto](#8-pontos-em-aberto) · [**Testar com curl**](#9-testar-com-curl) · [Instruções para o app](#10-instruções-para-o-aplicativo-fila-offline-sincronização-e-conflitos)

---

## 1. Regras gerais

- **Perfil:** só o contexto `Professor`. Qualquer outro perfil recebe `403 PERFIL_NAO_DISPONIVEL_NO_APP`. Administrador, secretaria, coordenação e pedagogia **não** usam o app: o professor do app enxerga **apenas as próprias disciplinas**. Token com troca de senha pendente: `403 SENHA_TROCA_OBRIGATORIA` em todas as rotas do professor.
- **Escopo vem só do token** (usuário, vínculo usuário-instituição, instituição e perfil). Nenhum id de usuário, instituição ou professor trafega no corpo ou na URL. Disciplina, aula, avaliação ou aluno **fora do escopo** respondem **exatamente como inexistentes** (`404 NAO_ENCONTRADO`, ou resultado `recusado` com `NAO_ENCONTRADO` dentro do `sync`), sem revelar que existem. Id zero ou negativo também é `404`.
- **Disciplina do professor** = `DisciplinaModulo` em que ele está atribuído numa **data de referência** (histórico de atribuição; sem histórico, o professor padrão da disciplina):
  - leituras e rotas online: **hoje** (calendário da escola);
  - `sync`: a **data da captura** (§4.2).

  Além disso, quem grava precisa estar atribuído **na data do registro** (data da aula ou da avaliação; na edição de avaliação, na data antiga e na nova); senão `SEM_PERMISSAO_DISCIPLINA` (`403` nas rotas online, `recusado` no `sync`). Ver o quadro de decisões no topo e [§8](#8-pontos-em-aberto), item 3.
- **Datas.** `data` de aula e de avaliação, `inicio`/`fim` de período, `dataInicio`/`dataFim` de etapa e `entradaEm`/`saidaEm` de aluno são **datas civis** `"yyyy-MM-dd"` (sem fuso; calendário da escola, `America/Sao_Paulo`). Todo **instante** (`geradoEm`, `recebidoEm`, `capturado.*`, `detalhes.horaEfetiva`) é ISO-8601 **com offset**. O servidor escreve os seus instantes em UTC com `+00:00` (ex.: `"2026-12-14T13:00:00+00:00"`); o app deve aceitar qualquer offset (inclusive `Z`) e lê-lo como instante.
- **"Hoje" do servidor** é a data civil em `America/Sao_Paulo`, independente do fuso do processo.
- **O app não calcula nada acadêmico.** Média, nota final, situação, percentual de frequência, elegibilidade, bloqueios e pontos distribuídos vêm do servidor. Quando o app mostrar um valor calculado offline, mostra com o `geradoEm` do pacote ("atualizado em…").
- **Notas são inteiras** (0 a `valor` da avaliação, que pode ser fracionário, ex.: 2,5). "Sem nota" = ausência de lançamento; **nenhuma rota apaga uma nota** na v1 (a exclusão de avaliação com confirmação apaga as notas dela, §5.2).
- **Frequência por horário.** Uma aula tem `quantidadeAulas` horários (slots). Cada slot é `"p"` (presente), `"f"` (falta), `"fj"` (falta justificada) ou `"vazio"` (sem registro), em minúsculas. **O professor não cria falta justificada**: só a secretaria/administrador; o professor pode apenas **preservar** uma que já existe.
- **Sem tabela nova e sem migration na v1.** Idempotência é por **estado** (ver §4.4), não por tabela de operações.
- **Erros** usam o envelope do app `{ "success": false, "code": "…", "message": "…" }`; nas rotas do professor ele pode trazer **`detalhes`** (objeto com chaves em camelCase, §6). Sem detalhes, a chave não aparece. Reaja ao `code`, nunca ao texto.
- **Limite de uso:** `POST professor/sync` aceita **30 requisições por minuto por usuário** (política `AppSyncPolicy`, janela fixa de 1 minuto, sem fila; todos os aparelhos do mesmo usuário dividem a cota; sem bearer válido a cota é a do IP). As demais rotas seguem o limite global do servidor (300/min por IP). Excedente: `429` em **texto puro** (`Muitas requisições. Por favor, aguarde um momento.`), sem `Retry-After` garantido.
- **Manutenção:** `503 MANUTENCAO` em JSON; nada é processado.

## 2. Mapa das rotas

Todas exigem `Authorization: Bearer <accessToken>` (nenhuma é anônima) e aparecem no documento Swagger `app-v1` (só em Development; ver [API_APP_V1.md §6.5](API_APP_V1.md#65-swagger-do-app-app-v1)). Nenhuma aparece no documento `v1` do site.

| # | Método e rota | Uso | Offline | Sucesso |
|---|---|---|---|---|
| 1 | `GET professor/disciplinas` | disciplinas do professor, com bloqueios | baixa | `200` |
| 2 | `GET professor/disciplinas/{id}/pacote` | tudo da disciplina para trabalhar offline | baixa | `200` |
| 3 | `GET professor/aulas/{id}/chamada` | estado atual da chamada (resolver conflito) | baixa | `200` |
| 4 | `GET professor/avaliacoes/{id}/notas` | estado atual das notas (resolver conflito) | baixa | `200` |
| 5 | `GET professor/disciplinas/{id}/resultados` | boletim da disciplina (só leitura) | baixa | `200` |
| 6 | `POST professor/sync` | **chamada, conteúdo da aula e notas** feitos offline | **sobe** | `200` |
| 7 | `POST professor/disciplinas/{id}/aulas/gerar` | gera as aulas do período pela grade | só online | `200` |
| 8 | `POST professor/disciplinas/{id}/aulas` | aula avulsa | só online | `201` |
| 9 | `POST professor/aulas/{id}/cancelar` | cancela aula (com motivo) | só online | `204` |
| 10 | `POST professor/disciplinas/{id}/avaliacoes` | cria avaliação | só online | `201` |
| 11 | `PUT professor/avaliacoes/{id}` | edita avaliação | só online | `200` |
| 12 | `DELETE professor/avaliacoes/{id}` | exclui avaliação | só online | `204` |

Por que criar/editar avaliação e mexer em aula **não** são offline: dependem do estado atual (soma máxima por disciplina, sequência cronológica das aulas, janela de etapa) e uma fila antiga produziria recusas em cascata. Chamada, conteúdo e notas são o que o professor faz em sala sem sinal.

---

## 3. Leitura (download para o aparelho)

Todas devolvem o envelope `ApiResponse<T>` (`{ success, message, data, errors, timestamp }`); abaixo, o conteúdo de `data`. Campos sem valor aparecem como `null` (não são omitidos) nestas rotas.

### 3.1 `GET professor/disciplinas`

```json
{
  "geradoEm": "2026-12-14T13:00:00+00:00",
  "disciplinas": [
    {
      "id": 301,
      "nome": "Banco de Dados",
      "turma": { "id": 12, "nome": "3º Módulo A" },
      "curso": "Informática",
      "modulo": { "id": 8, "nome": "Módulo 3", "status": "Ativo" },
      "periodo": { "id": 2, "nome": "2026/2", "status": "Aberto", "inicio": "2026-08-01", "fim": "2026-12-20" },
      "totalAlunos": 34,
      "bloqueio": null
    }
  ]
}
```

- Só disciplinas de **turmas ativas** em que o professor está atribuído **hoje**. Disciplina cujo período letivo não se resolve (sem período no módulo nem na turma, ou de outra instituição) fica **fora** da lista (e o pacote dela é `404`).
- `curso` pode ser `null`. `modulo.status`: `Planejado`, `Ativo`, `EmFechamento`, `Fechado`, `Cancelado`. `periodo.status`: `Aberto`, `EmFechamento`, `Encerrado`.
- `totalAlunos` = alunos que o diário do site exibe (os mesmos de `alunos` no pacote, §3.2).
- `bloqueio` é `null` ou `{ "codigo": "PAUTA_OFICIAL_CONGELADA", "mensagem": "…", "orientacaoReabertura": "…" }` (`orientacaoReabertura` pode ser `null`). Há **um** bloqueio por disciplina: com vários motivos, vale o primeiro na ordem **período (`PERIODO_ENCERRADO`) → fechamento (`FECHAMENTO_CONCLUIDO`) → pauta (`PAUTA_OFICIAL_CONGELADA`)**.
- A tela de seleção pode ser montada só com isto. Não há "período atual" implícito: o servidor lista tudo o que o professor pode ver.

### 3.2 `GET professor/disciplinas/{id}/pacote?aulasDe=yyyy-MM-dd&aulasAte=yyyy-MM-dd`

**Janela de aulas:** padrão `aulasDe = hoje − 30 dias` e `aulasAte = hoje + 14 dias`. Cada parâmetro é opcional; o que faltar vale o padrão. A janela é válida quando `aulasAte ≥ aulasDe` e `aulasAte − aulasDe ≤ 120` dias; data fora de `yyyy-MM-dd` ou janela inválida → `400 REQUISICAO_INVALIDA`. **Atenção:** só `?aulasDe=` (sem `aulasAte`) combina com o `aulasAte` padrão (hoje + 14); um `aulasDe` mais de 106 dias no passado, ou depois de hoje + 14, dá `400`. Mande os dois quando quiser outra janela. Avaliações e notas vêm **completas** (não dependem da janela).

```json
{
  "geradoEm": "2026-12-14T13:00:00+00:00",
  "disciplina": { "id": 301, "nome": "Banco de Dados", "turma": { "id": 12, "nome": "3º Módulo A" },
    "modulo": { "id": 8, "nome": "Módulo 3", "status": "Ativo" },
    "periodo": { "id": 2, "nome": "2026/2", "status": "Aberto", "inicio": "2026-08-01", "fim": "2026-12-20" } },
  "bloqueio": null,
  "parametros": { "notaMaxima": 100, "notaMinimaAprovacao": 60, "frequenciaMinimaAprovacao": 75 },
  "sincronizacao": { "toleranciaDias": 7, "maxOperacoesPorLote": 100, "maxBytesPorLote": 524288 },
  "etapas": [ { "id": 5, "numero": 1, "nome": "1ª etapa", "dataInicio": "2026-08-01", "dataFim": "2026-10-15" } ],
  "alunos": [
    { "alunoDisciplinaId": 9001, "nome": "<nome do aluno>", "situacao": "Cursando",
      "entradaEm": null, "saidaEm": null, "dispensado": false, "fichaFechada": false }
  ],
  "aulas": [
    { "id": 7001, "data": "2026-12-10", "status": "Ministrada", "origem": "Regular",
      "quantidadeAulas": 2, "conteudo": "Normalização, 3FN",
      "chamada": {
        "podeLancar": true, "motivoBloqueio": null,
        "elegiveis": [9001],
        "registros": [ { "alunoDisciplinaId": 9001, "slots": ["p", "f"] } ]
      } }
  ],
  "pendenciasFrequencia": [ { "ano": 2026, "mes": 11, "lancamentosFaltando": 3 } ],
  "avaliacoes": [
    { "id": 4001, "versao": "<64 caracteres hexadecimais>", "titulo": "AVA 1", "descricao": null, "tipo": "AVA1", "valor": 30,
      "data": "2026-09-20", "etapaId": 5, "permiteRecuperacao": true, "notaMinimaRecuperacao": null,
      "avaliacaoOrigemId": null, "recuperacaoFinalSistemica": false,
      "podeLancar": true, "motivoBloqueio": null, "elegiveis": [9001],
      "notas": [ { "alunoDisciplinaId": 9001, "nota": 24, "observacao": null } ] }
  ],
  "pontosDistribuidos": 90
}
```

Pontos que o app **deve** respeitar:

- **Escopo:** atribuição **hoje**. O pacote **não** confere o status da turma: uma disciplina que saiu da lista (§3.1) porque a turma deixou de estar ativa ainda pode ser aberta pelo id enquanto o professor estiver atribuído; as gravações conferem módulo, período e congelamento por conta própria.
- **`alunos`** = quem o diário do site exibe: matrículas **ativas** (`situacao: "Cursando"`) e as **saídas com histórico** (`Transferido`, `Desistente`, `Remanejado`, `Evadido`, `Trancado`…, com o nome da situação); **sem** concluídos/reprovados. Ordem: nome (pt-BR, sem diferenciar maiúsculas) e, no empate, id. O nome é o de exibição do diário (nome social quando houver). `entradaEm` só vem quando o aluno entrou na turma **depois do início do período**; `saidaEm` só para saída com histórico (data da saída). `fichaFechada` = ficha do aluno na disciplina fechada.
- **Quem pode receber lançamento** em cada aula/avaliação é **`elegiveis`**, calculado pelo servidor para aquela data (transferido, desistente, dispensado, entrada posterior, ficha fechada ficam de fora). `elegiveis` **independe** de `podeLancar`: uma aula bloqueada ainda lista quem seria elegível. O app **não** reproduz essas regras: mostra os elegíveis e deixa os demais visíveis e bloqueados.
- **`aulas`**: as da janela, por data e id. `status`: `Pendente`, `Ministrada`, `NaoMinistrada`, `Cancelada`, `DirecionadaAOutroFim`. `origem`: `Regular`, `Reposicao`, `Complementacao`. `quantidadeAulas` é a quantidade **efetiva pela grade de horários** (a mesma que o site usa na chamada), no mínimo 1; o `sync` compara os slots com **este** número.
- **`chamada.podeLancar`/`motivoBloqueio`** e **`avaliacao.podeLancar`/`motivoBloqueio`** são **informativos para a interface** (mesmos códigos de §6). O servidor revalida tudo no `sync`, com a data da captura. Ordem do `motivoBloqueio` da chamada: `AULA_CANCELADA` → bloqueio da disciplina (`PERIODO_ENCERRADO`/`FECHAMENTO_CONCLUIDO`/`PAUTA_OFICIAL_CONGELADA`) → `MODULO_NAO_PERMITE` (módulo fora de `Ativo`/`EmFechamento`) → `SEM_PERMISSAO_DISCIPLINA` (não atribuído na data da aula) → `AULA_DATA_FUTURA` (depois de **hoje**) → `MES_ANTERIOR_PENDENTE`. Da avaliação: `AVALIACAO_RF_SISTEMICA` → bloqueio da disciplina → `MODULO_NAO_PERMITE` → `SEM_PERMISSAO_DISCIPLINA`. O pacote é **mais conservador** que o `sync` num caso: correção residual com janela excepcional (§4.6) aparece como bloqueada, mas o `sync` pode aceitar.
- **`registros`**: alunos sem linha na chamada **não aparecem**; para o app equivalem a `["vazio", …]`. Só aparecem alunos que estão em `alunos`.
- **`pendenciasFrequencia`**: meses **anteriores ao mês corrente** com chamada incompleta (a regra do site bloqueia lançar num mês enquanto houver mês anterior incompleto). Serve para avisar o professor e para ordenar o trabalho; o servidor impõe a regra no `sync`.
- **`sincronizacao`**: limites vigentes do `sync` (configuráveis no servidor, §7). Use estes valores, não constantes do app.
- **`avaliacoes`**: por data e id. **`versao`** é o identificador do estado da avaliação, exigido nas rotas 11 e 12: SHA-256 em **64 caracteres hexadecimais minúsculos** (formato v2) sobre título, descrição, valor, data, tipo, etapa, permite recuperação, nota mínima de recuperação e avaliação de origem. Lançar notas **não** muda a `versao`. Trate-a como texto opaco.
- **`notas`**: só quem tem lançamento (sem linha = sem item, nunca `0`) e está em `alunos`. `observacao` é a observação gravada junto da nota pelo lançamento (a do professor), não uma observação interna da secretaria. Uma nota **legada fracionária** (ex.: 17,6, de antes da regra de notas inteiras) aparece **arredondada** (18; meio ponto para longe de zero); ver §4.8.
- **`recuperacaoFinalSistemica: true`** (avaliação que o sistema gera sozinho): somente leitura no app (`podeLancar:false`, `motivoBloqueio:"AVALIACAO_RF_SISTEMICA"`, `elegiveis: []`); o lançamento continua pelo site.
- **Recuperação vinculada** (`avaliacaoOrigemId` preenchido): `elegiveis` = alunos com nota na avaliação principal **estritamente abaixo** da nota de corte; sem nota na principal = não elegível.
- **`pontosDistribuidos`** = soma de `valor` das avaliações regulares da disciplina (recuperações e recuperação final ficam de fora), de todas as etapas.
- Alunos são dados de menores: o banco local do app é criptografado (já decidido) e **nenhum CPF ou e-mail** trafega nestas rotas.

### 3.3 `GET professor/aulas/{id}/chamada`

```json
{ "aulaId": 7001, "geradoEm": "2026-12-14T13:00:00+00:00", "status": "Ministrada", "quantidadeAulas": 2,
  "podeLancar": true, "motivoBloqueio": null, "elegiveis": [9001],
  "registros": [ { "alunoDisciplinaId": 9001, "slots": ["p", "f"] } ] }
```

Mesmo cálculo da aula no pacote (escopo hoje). Usada para mostrar o **valor atual do servidor** quando há `conflito` e para atualizar uma chamada sem baixar o pacote inteiro.

### 3.4 `GET professor/avaliacoes/{id}/notas`

```json
{ "avaliacaoId": 4001, "versao": "<64 caracteres hexadecimais>", "geradoEm": "2026-12-14T13:00:00+00:00", "valor": 30,
  "podeLancar": true, "motivoBloqueio": null, "elegiveis": [9001],
  "notas": [ { "alunoDisciplinaId": 9001, "nota": 24, "observacao": null } ] }
```

Mesmo cálculo da avaliação no pacote. Uma regra do site que falhe nesta leitura responde `400 REQUISICAO_INVALIDA` (não `404`).

### 3.5 `GET professor/disciplinas/{id}/resultados`

Boletim da disciplina, **somente leitura e 100% calculado no servidor**:

```json
{
  "geradoEm": "2026-12-14T13:00:00+00:00",
  "parametros": { "notaMaxima": 100, "notaMinimaAprovacao": 60, "frequenciaMinimaAprovacao": 75 },
  "alunos": [
    { "alunoDisciplinaId": 9001, "nome": "<nome do aluno>",
      "notaTotal": 82.0, "notaFinal": 82.0, "percentualFrequencia": 91.5, "situacao": "Aprovado",
      "notas": [ { "avaliacaoId": 4001, "nota": 24, "notaValida": 24, "notaRecuperacao": null } ] }
  ]
}
```

- Mesmos alunos e mesma ordem do pacote. Escopo hoje; não confere o status da turma.
- `notas`: uma linha por avaliação **principal** em que o aluno tem lançamento, considerando só o período em que ele esteve na turma. `nota` = original, `notaRecuperacao` = a da recuperação vinculada (ou `null`), `notaValida` = a maior das duas. Inteiros (legado fracionário arredondado, como no pacote).
- `notaTotal` = soma bruta das notas válidas; `notaFinal` = a nota gravada na ficha, normalizada pelo servidor (teto e arredondamento em meio ponto). **Não é média e não é escala 0–100.** Sem nota lançada: os dois `null` (exceto `notaFinal` de ficha fechada).
- `percentualFrequencia` = o calculado agora a partir das chamadas; `null` quando nenhuma aula contou para o aluno.
- `situacao` é o rótulo do servidor, o mesmo da pauta do site ("Aprovado", "Recuperação", "Reprovado por Falta", "Dispensado"…); o app só exibe. **Duas observações:**
  - a `situacao` vem da **ficha** do aluno, cujo percentual de frequência é o último consolidado; por isso ela pode **não bater** com o `percentualFrequencia` ao lado (que é o de agora), como acontece na pauta do site;
  - numa ficha **fechada** o rótulo pode ser "Reprovado por Frequência"; no cálculo em andamento, "Reprovado por Falta". São o mesmo resultado com rótulos diferentes vindos do site; não converta.
  - Aluno sem nada a avaliar ainda (sem nota, sem aula contada e sem resultado definitivo) vem com `situacao: null` (o site mostraria "Reprovado por Falta", enganoso).
- **Dispensado:** `notaTotal`, `notaFinal` e `percentualFrequencia` `null`, `situacao: "Dispensado"`.
- Valores nulos aparecem como `null`, nunca `0`. Uma regra do site que falhe nesta leitura responde `400 REQUISICAO_INVALIDA`.

---

## 4. Sincronização offline (`POST professor/sync`)

Um único endpoint recebe a **fila** do aparelho. Cada item da fila é uma **operação**; o servidor responde **operação por operação**. Nada é descartado em silêncio: toda recusa volta com `codigo` e motivo, e o app a mostra numa tela de pendências.

### 4.1 Requisição

```json
{
  "instalacaoId": "<instalacaoId do login>",
  "operacoes": [
    {
      "operationId": "6f1c3a52-0d4e-4b7a-9c11-2f0e5d6a7b80",
      "tipo": "chamada",
      "capturado": {
        "fonte": "servidor+monotonico",
        "servidorEm": "2026-12-14T13:00:00+00:00",
        "decorridoMs": 5400000,
        "aparelhoEm": "2026-12-14T11:30:00-03:00"
      },
      "aulaId": 7001,
      "alunos": [
        { "alunoDisciplinaId": 9001, "slots": ["p", "f"], "base": ["p", "vazio"] },
        { "alunoDisciplinaId": 9002, "slots": ["p", "p"], "base": null }
      ]
    }
  ]
}
```

- **`operationId`:** UUID gerado no app, único por operação, no formato **`8-4-4-4-12` (36 caracteres)**, hexadecimal em qualquer caixa. É devolvido no resultado e gravado na auditoria. Fora do formato (ausente, vazio, outro texto) → **a operação** volta `recusado` `REQUISICAO_INVALIDA`.
- **`tipo`:** `chamada`, `conteudo` ou `nota` (minúsculas), em qualquer posição do objeto.
- **`instalacaoId`:** o mesmo do login; obrigatório (não vazio). Hoje o servidor só exige a presença; não o confere com o dispositivo do token.
- **Limites:** até **100 operações** e **512 KB** de corpo por requisição (valores de `sincronizacao` no pacote). Em fila maior, o app envia em **vários lotes seguidos**.
- **A requisição é recusada inteira** (`400 REQUISICAO_INVALIDA`, nada processado) quando: corpo ausente, vazio ou acima de 512 KB (inclusive `Content-Length` declarado acima); JSON inválido; **tipo de valor errado em qualquer campo** (ex.: `"aulaId": "x"`, `decorridoMs` com casas decimais, `"servidorEm": null`, nota fora da faixa do decimal como `1e30`); `tipo` ausente ou desconhecido; `instalacaoId` ausente ou vazio; `operacoes` ausente, vazio ou com mais de 100; `operationId` **repetido** na requisição (o mesmo UUID em outra caixa conta como repetido). **Qualquer outro problema é por operação** (ou por item, em `nota`).
- Campos desconhecidos são ignorados. Nenhum id de professor, usuário ou disciplina é aceito no corpo.

### 4.2 Relógio e tolerância

Vale a **hora do lançamento** no aparelho (decisão do usuário), com tolerância limitada.

- **`capturado.fonte`** (texto exato, minúsculas):
  - `"servidor+monotonico"` (preferido): `servidorEm` = hora do servidor na **última resposta recebida** antes da captura; `decorridoMs` = milissegundos (inteiro) do relógio **monotônico** desde essa resposta até a captura. Hora efetiva da captura = `servidorEm + decorridoMs`. Imune a relógio do celular alterado. `decorridoMs` é obrigatório nesta fonte.
  - `"aparelho"` (só quando o monotônico não existe, por exemplo após reinício do aparelho): hora efetiva = `aparelhoEm`, **limitada** ao intervalo `[servidorEm, recebidoEm]`. `aparelhoEm` é obrigatório nesta fonte.
- **`servidorEm` é sempre obrigatório** (ausente → `RELOGIO_INVALIDO`; `null` explícito → `400` da requisição inteira, ver §4.1). **`aparelhoEm`** deve ser sempre enviado: vai para a auditoria e, se divergir mais de 5 minutos da hora efetiva, a operação ainda é aceita e a divergência é registrada.
- **Regras** (`recebidoEm` = instante em que a requisição chegou ao servidor):
  - `capturado` ausente, `fonte` ausente ou desconhecida, `servidorEm` ausente ou posterior a `recebidoEm`, `decorridoMs` ausente (fonte monotônica) ou negativo, `aparelhoEm` ausente (fonte aparelho), ou hora efetiva mais de 5 minutos **depois** de `recebidoEm` → `recusado` `RELOGIO_INVALIDO`. Hora efetiva até 5 minutos no futuro é aceita e limitada a `recebidoEm`.
  - `recebidoEm − horaEfetiva > toleranciaDias` → `recusado` `TOLERANCIA_EXCEDIDA`, com `detalhes` `{ "horaEfetiva", "recebidoEm", "toleranciaDias" }`. **Exatamente** `toleranciaDias` (7 dias) ainda é aceito; 7 dias e 1 segundo, não. `toleranciaDias` vem no pacote (`sincronizacao`); hoje **7**, ainda **a acordar com os CEETs**.
- **O que a hora efetiva muda no servidor:** a **data da captura** (data civil da hora efetiva em `America/Sao_Paulo`) substitui "hoje" em: escopo do professor (atribuição), janela excepcional de fechamento, "aula em data futura" e "mês anterior incompleto". As regras que dependem de **estado** (período encerrado, pauta congelada, fechamento concluído, ficha fechada, módulo sem permissão) valem **no instante do recebimento**. Ver [§8](#8-pontos-em-aberto), item 1.
- O servidor grava **as duas horas** (captura efetiva e recebimento) e a do aparelho na auditoria de cada gravação aceita.
- **O relógio de captura é declarado pelo cliente.** `servidorEm` e `decorridoMs` (ou `aparelhoEm`) vêm do aparelho e o servidor só confere que são plausíveis (não no futuro, não além da tolerância); ele **não consegue provar** que a hora é verdadeira. A tolerância de 7 dias é, portanto, uma **janela de confiança**: um cliente adulterado pode recuar a data da captura em até 7 dias, o que permite (i) **reaproveitar uma janela excepcional que já terminou** (a janela é avaliada na data da captura) e (ii) deixar um professor **removido nos últimos 7 dias** continuar gravando (a atribuição também é avaliada na data da captura). Logo, a afirmação "o professor substituído não grava mais nada depois da troca" (quadro de decisões, item 1, e [§8](#8-pontos-em-aberto), item 3) vale **por política, não por prova**, dentro da tolerância. As regras de **estado** (período, pauta, fechamento, ficha, módulo) não dependem desse relógio e continuam valendo no recebimento. Melhoria possível na v2: um **token assinado pelo servidor** para `servidorEm` (o servidor o emite nas respostas e o app o devolve em `capturado`), que torna a hora verificável sem guardar estado.

### 4.3 Resposta

`200` com `data`:

```json
{
  "recebidoEm": "2026-12-14T16:05:11+00:00",
  "resultados": [
    { "operationId": "6f1c3a52-0d4e-4b7a-9c11-2f0e5d6a7b80", "tipo": "chamada", "resultado": "aceito" },
    { "operationId": "9d0e7b10-1a2b-4c3d-8e4f-5a6b7c8d9e0f", "tipo": "nota", "resultado": "parcial",
      "itens": [ { "alunoDisciplinaId": 9001, "resultado": "aceito" },
                 { "alunoDisciplinaId": 9002, "resultado": "conflito", "atual": { "nota": 18, "observacao": null } },
                 { "alunoDisciplinaId": 9003, "resultado": "recusado", "codigo": "NOTA_FORA_DA_FAIXA", "mensagem": "…",
                   "detalhes": { "valor": 30 } } ] }
  ]
}
```

- Sempre `200` quando o envelope é válido, **mesmo que todas as operações sejam recusadas**. `400`/`401`/`403`/`429`/`503` valem como acima.
- Os resultados vêm **na mesma ordem da requisição**, um por operação, cada um com `operationId` e `tipo`. Uma operação `null` dentro de `operacoes` volta `recusado` `REQUISICAO_INVALIDA` com `operationId: ""` e `tipo: ""`.
- Campos opcionais do resultado (`codigo`, `mensagem`, `detalhes`, `itens`, `ignorados`, `preservados`, `atual`) **são omitidos** quando não se aplicam. O que vai **dentro** de `atual` sai inteiro, com os seus `null` (`{"atual":{"conteudo":null}}`).
- **`resultado` da operação:**

| Valor | Significa | O app faz |
|---|---|---|
| `aceito` | gravado agora | remove da fila |
| `ja_aplicado` | o estado do servidor **já é** o enviado (reenvio, ou alguém gravou o mesmo valor) | remove da fila |
| `parcial` | só em `nota`: itens com resultados diferentes (ver `itens`) | trata cada item |
| `recusado` | regra impede; `codigo`, `mensagem` e, às vezes, `detalhes` explicam. **Definitivo para esta operação** | mostra em pendências; o professor corrige e enfileira outra operação, ou descarta explicitamente |
| `conflito` | o valor do servidor mudou desde o download (§4.5) | mostra os dois valores e pede decisão |
| `erro` | falha transitória do servidor (`codigo` `ERRO_INTERNO` ou `OCUPADO`, mensagem fixa) | **mantém na fila** e tenta de novo depois, com recuo |

**Transitório × definitivo:** só `erro` (`ERRO_INTERNO`, `OCUPADO`) é transitório. **Todo** `recusado` é definitivo, inclusive `REGRA_DE_NEGOCIO` e `PERIODO_ENCERRADO`: reenviar a mesma operação não muda o resultado.

### 4.4 Idempotência, ordem e atomicidade

- **Idempotência por estado:** reenviar uma operação já gravada devolve `ja_aplicado`, porque o estado atual coincide com o novo. O servidor **não guarda** `operationId`s: o app **pode reenviar** qualquer operação cuja resposta se perdeu, com o mesmo ou outro `operationId`. Casos em que o reenvio **não** volta `ja_aplicado`:
  - **outra pessoa alterou o valor depois** do primeiro envio → `conflito`;
  - **as regras de estado são conferidas antes da comparação**: se a pauta foi congelada (ou o fechamento concluído, o período encerrado) entre o primeiro envio e o reenvio, uma operação **já aplicada** volta `recusado` (`PAUTA_OFICIAL_CONGELADA` etc.), embora o dado esteja gravado. O app deve tratar isso como "não foi possível confirmar"; o pacote novo mostra o que ficou gravado;
  - **chamada em aula `Pendente`**: um `ja_aplicado` ainda tenta marcar a aula como `Ministrada`; se o site recusar essa transição (por exemplo, módulo em fechamento), a operação volta `recusado` `REGRA_DE_NEGOCIO`;
  - **nota legada fracionária**: reenviar 18 sobre uma nota gravada 17,6 grava 18 (`aceito`), não `ja_aplicado`.
- **Ordem de processamento:** primeiro **todas as `chamada`**, ordenadas pela **data civil da aula**, da mais antiga para a mais nova, **em todo o lote** (empate e aula inexistente mantêm a ordem da requisição; aula inexistente vai por último); depois as **`conteudo`** e por fim as **`nota`**, ambas na ordem da requisição. Motivo: a regra do site só aceita lançar num mês se os anteriores estiverem completos. Os resultados voltam **na ordem da requisição**. Chamada de um mês que depende de outro mês ainda incompleto volta `MES_ANTERIOR_PENDENTE` **sem gravar nada**, com `detalhes.pendencias`.
- **Isolamento:** cada operação roda no seu próprio contexto e na sua própria transação; uma falha numa operação nunca derruba as outras. O lote **não** é uma transação única.
- **Duração do lote e desconexão.** As operações rodam **em sequência**: um lote grande (até 100 operações) pode demorar mais que o corte de **60 s** do proxy reverso (`proxy_read_timeout`), e o app então recebe `504` embora o servidor esteja trabalhando. Quando o cliente (ou o proxy) desconecta, o servidor **não inicia** as operações seguintes: confere a desconexão **entre** uma operação e outra, nunca no meio de uma (cada uma termina ou se desfaz sozinha). As já concluídas **ficam aplicadas** e o reenvio das mesmas operações as encontra como `ja_aplicado`. Orientação ao app: [guia do app, §4](API_APP_V1_PROFESSOR_APP.md#4-quando-e-como-chamar-o-sync).
- **Atomicidade.** Cada operação de **`chamada`** e de **`conteudo`** é **atômica** (grava tudo ou nada). Uma operação de **`nota`** é avaliada **item a item**; itens válidos são gravados mesmo que outros sejam recusados.
- **Concorrência no servidor.** Chamada e conteúdo usam a trava por disciplina e a transação serializável da chamada do site; notas usam a transação serializável do lançamento de notas do site. Uma gravação concorrente (do site ou de outro aparelho) faz a operação esperar ou devolver `erro` `OCUPADO`; o app tenta depois. Uma gravação concorrente **já confirmada** vira `conflito` na comparação.

### 4.5 Conflito (comparar e gravar)

Não há versão nas tabelas de frequência e de notas, e **não vamos criar** na v1. Cada operação leva o **valor-base** que o app conhecia ao baixar; o servidor compara com o valor atual (lido dentro da trava):

| Situação | Resultado |
|---|---|
| valor atual == valor novo | `ja_aplicado` |
| valor atual == base | grava, `aceito` |
| valor atual != base **e** != novo | `conflito` (com `atual`) |

**Resolução (decisão do professor, sem mesclagem):**
- **Manter o meu:** o app **cria uma operação nova** (novo `operationId`) com o mesmo valor novo e `base` = o `atual` devolvido.
- **Usar o do servidor:** o app descarta a operação e atualiza o banco local com `atual`.

Última escrita **nunca** sobrescreve em silêncio. Onde vem o `atual`:

| Tipo | Forma do conflito |
|---|---|
| `chamada` | conflito **da aula inteira** (a operação é atômica: nenhum aluno é gravado); `itens` lista só os alunos em conflito: `{ "alunoDisciplinaId", "resultado": "conflito", "atual": { "slots": [...] } }` |
| `conteudo` | `atual` no nível da operação: `{ "atual": { "conteudo": "…" } }` (ou `null` dentro) |
| `nota` | por item: `{ "alunoDisciplinaId", "resultado": "conflito", "atual": { "nota": 18, "observacao": null } }` (sem lançamento: `nota` e `observacao` `null`) |

### 4.6 Operação `chamada`

```json
{ "tipo": "chamada", "operationId": "…", "capturado": { … }, "aulaId": 7001,
  "alunos": [ { "alunoDisciplinaId": 9001, "slots": ["p", "f"], "base": ["p", "vazio"] } ] }
```

- `slots` tem **um elemento por horário** da aula (`quantidadeAulas` do pacote), cada um `"p"`, `"f"` ou `"fj"`. `base` é o estado conhecido do aluno (mesma forma, com `"vazio"` onde não havia registro) ou `null` se o aluno não tinha nenhum registro (equivale a todos `"vazio"`). No máximo 500 alunos por operação.
- **Chamada completa:** a operação precisa trazer **todos os alunos elegíveis** da aula na data dela, todos os slots preenchidos (regra do site para o professor). Alunos **não elegíveis** para a data que vierem na operação são **preservados** (não gravados) e aparecem em `ignorados`.
- **Correção residual** (decisão R17): o bloqueio de módulo ou de período só é liberado quando **as três** condições valem: o **período não está `Aberto`** (`EmFechamento` ou `Encerrado`), há **janela excepcional** de fechamento vigente **na data da captura** e a disciplina **não** está congelada (sem fechamento concluído nem pauta oficial congelada). Então a chamada é aceita, como no site (`PautaCongelamentoService.ElegivelCorrecaoResidual`). Um bloqueio **só do módulo** com o período `Aberto` **nunca** é liberado (`MODULO_NAO_PERMITE`). O pacote mostra essas aulas como bloqueadas (é mais conservador).
- **Ordem das verificações** (vale a primeira que falha): escopo na data da captura (`NAO_ENCONTRADO`) → atribuição na data da aula (`SEM_PERMISSAO_DISCIPLINA`) → `AULA_CANCELADA` → `AULA_DATA_FUTURA` (data da aula depois da **data da captura**) → `MODULO_NAO_PERMITE` (`detalhes.statusModulo`; só `Ativo`/`EmFechamento`, salvo correção residual) → `PERIODO_ENCERRADO` (`detalhes.statusPeriodo`; período `Encerrado`, salvo correção residual) → congelamento (`PERIODO_ENCERRADO` sem janela, `FECHAMENTO_CONCLUIDO`, `PAUTA_OFICIAL_CONGELADA`, sem `detalhes`) → `MES_ANTERIOR_PENDENTE` (`detalhes.pendencias`) → forma do corpo, nesta ordem: `SLOTS_INVALIDOS`, `ALUNO_DUPLICADO`, `QUANTIDADE_DIVERGENTE` (`detalhes.quantidadeAulas`), `ALUNO_FORA_DA_DISCIPLINA` (cada uma com `itens` listando os alunos que a violam) → nenhum aluno elegível na data (`REGRA_DE_NEGOCIO`) → `CHAMADA_INCOMPLETA` (`detalhes.faltantes: [alunoDisciplinaId]`) → `FALTA_JUSTIFICADA_NAO_PERMITIDA` (operação inteira, com `itens` por aluno) → comparar e gravar.
- **Resultado de sucesso (`aceito`/`ja_aplicado`)** pode trazer:
  - `ignorados`: `[{ "alunoDisciplinaId": 9005, "motivo": "ALUNO_BLOQUEADO" }]` (ou `"FICHA_FECHADA"`);
  - `preservados`: `[{ "alunoDisciplinaId": 9006, "motivo": "FALTA_JUSTIFICADA_PROTEGIDA" }]` (falta justificada existente, que o professor não altera: o slot `"fj"` fica e o resto vale como enviado).
- **Efeitos no servidor** (iguais aos do site): aula `Pendente` vira `Ministrada`; na primeira chamada de uma aula pendente comum, a quantidade de horários é alinhada à grade (se não der para alinhar sem perder registros, `REGRA_DE_NEGOCIO`); totais de frequência da disciplina são recalculados; auditoria por aluno gravado, com `operationId`, hora efetiva, hora de recebimento e hora do aparelho.
- **Aluno novo na disciplina depois do download:** a chamada volta `CHAMADA_INCOMPLETA` com `faltantes`. O app baixa o pacote novo, pede ao professor só os slots dos que faltam, e envia uma **nova** operação com todos.
- `alunos` ausente ou `null` equivale a lista vazia (→ `CHAMADA_INCOMPLETA` se houver elegíveis). Um slot `null`, desconhecido ou em maiúsculas → `SLOTS_INVALIDOS`.

### 4.7 Operação `conteudo`

```json
{ "tipo": "conteudo", "operationId": "…", "capturado": { … }, "aulaId": 7001,
  "conteudo": "Normalização, 3FN", "base": { "conteudo": null } }
```

- `conteudo`: texto de até **4000** caracteres (unidades UTF-16, depois de aparar) ou `null` para limpar. Espaços nas pontas são removidos; `""` equivale a `null`. **Envie sempre o campo** (com `null` explícito para limpar): o servidor não distingue "ausente" de `null`. A mesma normalização vale para `base` e para o valor atual na comparação.
- `base` é **obrigatório** (`{ "conteudo": null }` quando não havia conteúdo); sem ele, ou com conteúdo acima de 4000, `recusado` `REQUISICAO_INVALIDA`.
- Altera **somente** o conteúdo ministrado; **não** muda o status da aula (uma aula `Pendente` continua `Pendente`).
- **Ordem das verificações:** escopo na data da captura (`NAO_ENCONTRADO`) → atribuição na data da aula (`SEM_PERMISSAO_DISCIPLINA`) → `AULA_CANCELADA` (numa aula cancelada o mesmo campo guarda o **motivo**, e o app não o edita) → `MODULO_NAO_PERMITE` (módulo precisa estar **Ativo**; `detalhes.statusModulo`) → `PERIODO_ENCERRADO` (período precisa estar **Aberto**; a janela excepcional **não** libera conteúdo; `detalhes.statusPeriodo`) → congelamento (`FECHAMENTO_CONCLUIDO`, `PAUTA_OFICIAL_CONGELADA`) → comparar e gravar.
- **Não há verificação de data futura** no conteúdo: o professor pode registrar o conteúdo de uma aula de data posterior à captura (planejamento).
- Esta rota de gravação é **nova**: o site hoje só altera o conteúdo pelo formulário completo da aula, que revalida data, dia letivo e duplicidade. Para o app, a regra é a mais estreita acima ([§8](#8-pontos-em-aberto), item 4).
- A auditoria registra a alteração com `operationId` e as horas, mas guarda **só o tamanho** do conteúdo anterior e do novo, não o texto (R19, §7).

### 4.8 Operação `nota`

```json
{ "tipo": "nota", "operationId": "…", "capturado": { … }, "avaliacaoId": 4001,
  "notas": [ { "alunoDisciplinaId": 9001, "nota": 24, "observacao": null,
               "base": { "nota": null, "observacao": null } } ] }
```

- `notas`: de 1 a 500 itens. `nota`: **inteiro** `0 ≤ nota ≤ valor` da avaliação (`24` e `24.0` valem; `24.5` não). `observacao`: até 500 caracteres ou `null` (espaços nas pontas não contam). `base` é **obrigatório** em cada item; `base.nota = null` quer dizer "não havia lançamento". Em `base.nota` mande **o inteiro que o pacote mostrou**.
- **Recusas da operação inteira**, na ordem (a mesma do `motivoBloqueio` do pacote): escopo na data da captura (`NAO_ENCONTRADO`) → `AVALIACAO_RF_SISTEMICA` → congelamento (`PERIODO_ENCERRADO` — sem `detalhes.statusPeriodo` aqui —, `FECHAMENTO_CONCLUIDO`, `PAUTA_OFICIAL_CONGELADA`; a janela excepcional vigente na data da captura libera o período, como no site) → `MODULO_NAO_PERMITE` (só `Ativo`/`EmFechamento`; `detalhes.statusModulo`) → `SEM_PERMISSAO_DISCIPLINA` (não atribuído na data da avaliação). Lista `notas` ausente, vazia, com mais de 500 ou com item `null` → `REQUISICAO_INVALIDA`. Não há regra de data futura para notas.
- **Por item**, `resultado` é `aceito`, `ja_aplicado`, `conflito` (com `atual: { nota, observacao }`) ou `recusado`. Recusas por item, na ordem: `ALUNO_DUPLICADO` (todas as ocorrências do aluno; o item aparece **uma vez** em `itens`) → `REQUISICAO_INVALIDA` (`nota` `null` — nenhuma rota apaga nota —, `base` ausente ou observação acima de 500) → `ALUNO_FORA_DA_DISCIPLINA` → `ALUNO_BLOQUEADO` (`detalhes.motivo`, texto do site) → `FICHA_FECHADA` (salvo recuperação final) → `NOTA_NAO_INTEIRA` → `NOTA_FORA_DA_FAIXA` (`detalhes.valor`) → `ALUNO_NAO_ELEGIVEL_RECUPERACAO` (recuperação vinculada) ou `ALUNO_BLOQUEADO` (fora dos elegíveis numa avaliação comum).
- **Resultado da operação:** todos os itens com o mesmo resultado → esse resultado (inclusive `ja_aplicado`, `conflito`, `recusado`); só `aceito` e `ja_aplicado` misturados → `aceito`; qualquer outra mistura → `parcial`. Todos recusados: `codigo` da operação = o código comum, ou `REGRA_DE_NEGOCIO` se os códigos diferem (veja cada item).
- **Nota legada fracionária** (ex.: 17,6 gravada antes da regra de notas inteiras): o pacote e o `atual` mostram **18**. A comparação usa esse mesmo inteiro como base, então "manter o meu" (reenviar com `base.nota = 18`) **grava** e não entra em conflito eterno; a auditoria registra 17,6 → valor novo. `ja_aplicado` exige o valor gravado igual ao enviado (17,6 ≠ 18).
- **Efeitos no servidor** (iguais ao lançamento do site): a nota final do aluno é recalculada; o aluno é avisado no **primeiro** lançamento (melhor esforço, na hora do processamento, não na da captura, e só depois da confirmação); auditoria de cada nota gravada, com valor anterior e novo (sem a observação).
- `nota` negativa **não** vira zero em silêncio (como acontece hoje no lote antigo): é recusada (`NOTA_FORA_DA_FAIXA`).

---

## 5. Rotas só online

Os corpos de sucesso abaixo são o conteúdo de `data` do envelope `ApiResponse`.

Falha de rede, `429` ou `503` aqui significam "tente de novo quando houver sinal"; **nada fica na fila**. Corpo das rotas com corpo: JSON lido pelo servidor com teto de tamanho (aulas: **32 KB**; avaliações: **16 KB**); corpo ausente, malformado, com tipo de valor errado ou acima do teto → `400 REQUISICAO_INVALIDA` ("Corpo da requisição inválido."). Campos desconhecidos são ignorados.

**Status HTTP das recusas** (envelope `{ success:false, code, message, detalhes? }`):

| Código | HTTP |
|---|---|
| `NAO_ENCONTRADO` | `404` (corpo genérico, idêntico ao de um id inexistente, sem `detalhes`) |
| `SEM_PERMISSAO_DISCIPLINA` | `403` |
| `CONFLITO_VERSAO`, `AVALIACAO_TEM_NOTAS`, `OCUPADO` | `409` |
| `ERRO_INTERNO` | `500` (corpo genérico) |
| todos os demais (regras, `REQUISICAO_INVALIDA`, `REGRA_DE_NEGOCIO`…) | `400` |

### 5.1 Aulas

Escopo: atribuição **hoje**. Bloqueios comuns às três rotas, nesta ordem: `MODULO_NAO_PERMITE` (módulo precisa estar **Ativo**; `detalhes.statusModulo`) → `PERIODO_ENCERRADO` (período precisa estar **Aberto**; a janela excepcional **não** libera mexer em aulas; `detalhes.statusPeriodo`) → congelamento (`FECHAMENTO_CONCLUIDO`, `PAUTA_OFICIAL_CONGELADA`).

- **`POST professor/disciplinas/{id}/aulas/gerar`** (sem corpo) → `200 { "criadas": 38 }`. Gera, pela grade de horários, as aulas do período que ainda não existem. Ordem: escopo (`404`) → bloqueios comuns → `SEM_HORARIOS` → `SEM_DATAS`. Não confere atribuição por data (sem `403`) e não é auditado (o site também não audita). Corrida com outra geração da mesma disciplina → `409 OCUPADO` (tente de novo: as que já existem não são recriadas).
- **`POST professor/disciplinas/{id}/aulas`** `{ "data": "yyyy-MM-dd", "conteudo": null }` → `201` com a aula **no formato do pacote** (§3.2, objeto de `aulas[]`), nascida `Pendente`, origem `Regular`, quantidade pela grade (mesmo com conteúdo). `data` obrigatória; `conteudo` opcional, até 4000 caracteres (senão `REQUISICAO_INVALIDA`). Sem cabeçalho `Location`. Ordem: escopo (`404`) → atribuição na data da aula (`403 SEM_PERMISSAO_DISCIPLINA`) → bloqueios comuns → `AULAS_DO_PERIODO_INCOMPLETAS` (aula avulsa só vale depois de **gerar o período**: o servidor exige ao menos uma aula e nenhuma data da grade até hoje sem aula) → `DATA_FORA_DO_PERIODO` → `DIA_NAO_LETIVO` → `SEM_HORARIO_NO_DIA` (dia de reposição letivo dispensa o horário) → `AULA_DUPLICADA` (já existe aula não cancelada no dia) → `AULA_ANTERIOR_PENDENTE`.
  - **Não é atômica com a resposta:** depois que a aula é criada, uma falha ao auditar ou montar a resposta devolve erro (`500`/`409`/`400`) **com a aula já criada**. Depois de **qualquer erro** nesta rota, baixe o pacote de novo antes de tentar; reenviar a mesma data volta `AULA_DUPLICADA`.
- **`POST professor/aulas/{id}/cancelar`** `{ "motivo": "Feriado local" }` → `204`. Marca `Cancelada` e grava o motivo no campo do conteúdo (o conteúdo anterior é substituído). `motivo` obrigatório, até 4000 caracteres depois de aparar (senão `REQUISICAO_INVALIDA`). Ordem (tudo lido dentro da trava da disciplina): escopo (`404`) → atribuição na data da aula (`403`) → `AULA_CANCELADA` (já cancelada) → `REGRA_DE_NEGOCIO` (só aula `Pendente` ou `NaoMinistrada`; `Ministrada`/`DirecionadaAOutroFim` não) → bloqueios comuns (`MODULO_NAO_PERMITE`, `PERIODO_ENCERRADO`, congelamento) → `AULA_COM_FREQUENCIA` (qualquer registro de frequência na aula). Regra nova: o site não tem ação própria para isto ([§8](#8-pontos-em-aberto), item 7).
- **Fora da v1:** excluir aula, editar a data de uma aula existente, atividades excepcionais.

### 5.2 Avaliações

Corpo comum (**modelo próprio**; campos além destes são ignorados):

```json
{ "titulo": "AVA 2", "descricao": null, "valor": 30, "data": "2026-10-20", "tipo": "AVA2",
  "etapaId": 5, "permiteRecuperacao": true, "notaMinimaRecuperacao": null, "avaliacaoOrigemId": null }
```

- **`POST professor/disciplinas/{id}/avaliacoes`** → `201` com `{ "avaliacao": { …formato do pacote, §3.2… }, "pontosDistribuidos": 120 }` (sem `Location`). **Não é idempotente:** reenviar depois de perder o `201` cria **outra** avaliação (o site também permite títulos repetidos). Depois de um erro de rede, baixe o pacote e confira antes de reenviar.
- **`PUT professor/avaliacoes/{id}`** com o mesmo corpo **mais** `"versao"` → `200` com a avaliação nova (formato do pacote, sem `pontosDistribuidos`). Não troca a disciplina; `avaliacaoOrigemId` do corpo é **ignorado** (o vínculo gravado fica). Um `PUT` repetido depois de perder o `200` volta **`409 CONFLITO_VERSAO`** (a primeira edição mudou a versão): o app baixa a avaliação (`GET avaliacoes/{id}/notas` ou o pacote) e, se ela já tem os valores enviados, considera feito.
- **`DELETE professor/avaliacoes/{id}?versao=…&confirmarExclusaoDeNotas=false`** → `204`. `versao` obrigatória, **uma vez**; `confirmarExclusaoDeNotas` opcional (ausente = `false`), **exatamente** `true` ou `false` em minúsculas, uma vez (`True`, `1`, vazio ou repetido → `400`). Se a avaliação tem notas lançadas e a confirmação não for `true`, responde `409 AVALIACAO_TEM_NOTAS` com `detalhes.quantidadeNotas`. Com `true`, apaga as notas junto e recalcula a nota final dos alunos afetados (como o site), tudo numa transação ([§8](#8-pontos-em-aberto), item 7).
- **`versao`** (PUT e DELETE): 64 caracteres hexadecimais **minúsculos**; fora desse formato → `400 REQUISICAO_INVALIDA` (a versão enviada nunca é ecoada). Versão no formato, mas diferente da atual → `409 CONFLITO_VERSAO` com `detalhes.versaoAtual`.
- **Campos:** `titulo` obrigatório, até 100 caracteres (aparado); `descricao` até 500; `data` obrigatória; `valor` > 0, até duas casas e no máximo 999,99 (`VALOR_INVALIDO`; ausente conta como 0); `tipo` texto exato (`TIPO_INVALIDO`); `etapaId` ≤ 0 → `ETAPA_INVALIDA`. Problema de corpo sem código próprio (título, descrição, data) → `REQUISICAO_INVALIDA`.
- **`tipo` aceito** (texto exato, sensível a maiúsculas): `AVA1`–`AVA4`, `REC1`–`REC4`, `Atividade`, `TrabalhoEmGrupo`, `TrabalhoIndividual`, `Projetos`, `Outro`. Recuperação final não é criada pelo professor. Uma avaliação com **tipo legado** (fora da lista) só pode ser editada trocando o tipo por um da lista. Numa recuperação vinculada (`avaliacaoOrigemId`), o servidor troca o tipo pelo `REC` correspondente ao da principal e desliga `permiteRecuperacao`/`notaMinimaRecuperacao`.
- **`etapaId`** é opcional: sem ele, o servidor usa a etapa da avaliação principal (recuperação), senão a única etapa do período, senão a que contém a `data`; na edição, por fim a etapa gravada. Se não achar, `ETAPA_OBRIGATORIA`. Precisa ser etapa do período da disciplina (`ETAPA_INVALIDA`). `notaMinimaRecuperacao` só é gravada com `permiteRecuperacao: true`.
- **Ordem das verificações.** Criar: corpo → escopo hoje (`404`) → atribuição na data da avaliação (`403`) → bloqueios → regras. Editar: formato da `versao` → corpo → escopo (`404`) → atribuição na data antiga **e** na nova (`403`) → `CONFLITO_VERSAO` → `AVALIACAO_RF_SISTEMICA` → bloqueios → regras. Excluir: formato da `versao` → escopo → atribuição → `CONFLITO_VERSAO` → `AVALIACAO_RF_SISTEMICA` → bloqueios → `AVALIACAO_TEM_RECUPERACAO` → `AVALIACAO_TEM_NOTAS`.
- **Bloqueios:** `MODULO_NAO_PERMITE` (só `Ativo`/`EmFechamento`, como no lançamento de notas; mais estrito que o site, que não confere o módulo para avaliações; `detalhes.statusModulo`) → congelamento (`PERIODO_ENCERRADO` com `detalhes.statusPeriodo`, `FECHAMENTO_CONCLUIDO`, `PAUTA_OFICIAL_CONGELADA`). Aqui a **janela excepcional libera** o período, como no site (diferente de aulas).
- **Regras**, na ordem: `RECUPERACAO_INVALIDA` com `detalhes.motivo` = `ORIGEM_NAO_ENCONTRADA` (origem inexistente, de outra disciplina ou a própria) → `ETAPA_OBRIGATORIA`/`ETAPA_INVALIDA` → `DATA_FORA_DA_ETAPA` → `RECUPERACAO_INVALIDA` com `motivo` `ORIGEM_E_RECUPERACAO`, `ORIGEM_NAO_PERMITE_RECUPERACAO`, `ETAPA_DIFERENTE_DA_ORIGEM` ou `ORIGEM_JA_TEM_RECUPERACAO` (ou `NOTA_MINIMA_INVALIDA` quando a nota mínima não fica entre 0 e o valor) → `SOMA_EXCEDE_NOTA_MAXIMA` (o teto é **por disciplina**, somando as avaliações regulares de **todas** as etapas, sem a própria na edição, até `parametros.notaMaxima`; também quando o `valor` sozinho passa do teto; `detalhes`: `somaAtual` = soma das **outras** regulares, `notaMaxima`). Outros: `AVALIACAO_TEM_RECUPERACAO` (excluir principal com recuperação vinculada), `AVALIACAO_RF_SISTEMICA` (não se edita nem exclui).
- O site não impede reduzir o `valor` abaixo de notas já lançadas nem recalcula a nota final ao editar; o app herda ([§8](#8-pontos-em-aberto), item 8).

---

## 6. Códigos

Reaja ao **`codigo`**/`code`, nunca ao texto de `mensagem`. Os textos do site têm caracteres corrompidos em alguns pontos e não são estáveis (a mensagem de `MES_ANTERIOR_PENDENTE` pode citar nomes de alunos: mostre só ao professor, não registre em log). Códigos gerais já existentes na API do app continuam valendo: `NAO_AUTENTICADO`, `SESSAO_INVALIDA`, `SEM_PERMISSAO`, `PERFIL_NAO_DISPONIVEL_NO_APP`, `SENHA_TROCA_OBRIGATORIA`, `REQUISICAO_INVALIDA`, `NAO_ENCONTRADO`, `MANUTENCAO`, `ERRO_INTERNO`.

Todos os códigos abaixo são **definitivos** (o mesmo envio dá o mesmo resultado), exceto `OCUPADO` e `ERRO_INTERNO`, que são **transitórios**.

| Código | Quando | Detalhes |
|---|---|---|
| `NAO_ENCONTRADO` | inexistente, de outra instituição, de outro professor, ou o professor não estava atribuído à disciplina na data de referência (hoje; no `sync`, a data da captura) | |
| `SEM_PERMISSAO_DISCIPLINA` | dentro do escopo, mas o professor não está atribuído **na data do registro** (aula, avaliação; data nova na edição) | |
| `REQUISICAO_INVALIDA` | corpo/parâmetro inválido; no `sync`, operação malformada (`operationId` fora do formato, limites, `base` ausente, nota `null`) | |
| `TOLERANCIA_EXCEDIDA` | passou `toleranciaDias` entre a captura e o recebimento | `horaEfetiva`, `recebidoEm`, `toleranciaDias` |
| `RELOGIO_INVALIDO` | captura no futuro, `decorridoMs` negativo ou ausente, `servidorEm` ausente ou inválido, `fonte` desconhecida | |
| `MODULO_NAO_PERMITE` | o status do módulo não permite o registro (aulas/conteúdo: só `Ativo`; frequência, notas e avaliações: `Ativo` ou `EmFechamento`) | `statusModulo` |
| `PERIODO_ENCERRADO` | período letivo não aberto, sem janela excepcional que cubra o caso (aulas e conteúdo exigem `Aberto`, janela não vale) | `statusPeriodo` **quando disponível**: vem nas verificações explícitas de período (chamada, conteúdo, aulas) e nas avaliações; **não** vem quando o motivo é o congelamento (operação `nota`, ou chamada por esse caminho) nem quando vem de uma regra do site |
| `FECHAMENTO_CONCLUIDO` | disciplina com fechamento concluído (diário congelado) | *(o contrato aprovado previa `statusFechamento`; o servidor ainda não devolve)* |
| `PAUTA_OFICIAL_CONGELADA` | pauta oficial gerada, em assinatura, em conferência ou homologada | *(o contrato aprovado previa `statusPauta`; o servidor ainda não devolve)* |
| `AULA_CANCELADA` | a aula está (ou já está) cancelada | |
| `AULA_DATA_FUTURA` | a data da aula é posterior à **data da captura** (só chamada) | |
| `MES_ANTERIOR_PENDENTE` | há mês anterior com frequência incompleta | `pendencias: [{ano, mes, lancamentosFaltando}]` |
| `QUANTIDADE_DIVERGENTE` | `slots` (ou `base`) não tem o tamanho da aula | `quantidadeAulas` |
| `SLOTS_INVALIDOS` | valor de slot fora de `p`/`f`/`fj` (ou de `base` fora dos quatro valores) | |
| `CHAMADA_INCOMPLETA` | faltam alunos elegíveis | `faltantes: [alunoDisciplinaId]` |
| `FALTA_JUSTIFICADA_NAO_PERMITIDA` | professor tentou registrar falta justificada nova | (alunos em `itens`) |
| `ALUNO_DUPLICADO` | o mesmo aluno aparece duas vezes na operação | |
| `ALUNO_FORA_DA_DISCIPLINA` | aluno não pertence à disciplina da aula/avaliação | |
| `ALUNO_BLOQUEADO` | transferido, desistente, dispensado, matrícula posterior à data, ou fora dos elegíveis | `motivo` (em `nota`) |
| `FICHA_FECHADA` | a ficha do aluno na disciplina está fechada | |
| `NOTA_NAO_INTEIRA` | nota com casas decimais | |
| `NOTA_FORA_DA_FAIXA` | nota menor que 0 ou maior que `valor` | `valor` |
| `ALUNO_NAO_ELEGIVEL_RECUPERACAO` | aluno sem nota na avaliação principal ou já na nota de corte ou acima | |
| `AVALIACAO_RF_SISTEMICA` | recuperação final gerada pelo sistema | |
| `ETAPA_OBRIGATORIA`, `ETAPA_INVALIDA`, `DATA_FORA_DA_ETAPA` | etapa da avaliação | |
| `VALOR_INVALIDO`, `SOMA_EXCEDE_NOTA_MAXIMA`, `TIPO_INVALIDO` | valor, teto por disciplina, tipo | `somaAtual`, `notaMaxima` (soma) |
| `RECUPERACAO_INVALIDA` | vínculo de recuperação | `motivo` (§5.2) |
| `AVALIACAO_TEM_RECUPERACAO` | excluir avaliação com recuperação vinculada | |
| `AVALIACAO_TEM_NOTAS` | excluir avaliação com notas sem confirmar (409) | `quantidadeNotas` |
| `CONFLITO_VERSAO` | `versao` da avaliação não confere (409) | `versaoAtual` |
| `SEM_HORARIOS`, `SEM_DATAS`, `AULAS_DO_PERIODO_INCOMPLETAS`, `DATA_FORA_DO_PERIODO`, `DIA_NAO_LETIVO`, `SEM_HORARIO_NO_DIA`, `AULA_DUPLICADA`, `AULA_ANTERIOR_PENDENTE`, `AULA_COM_FREQUENCIA` | aulas (§5.1) | |
| `OCUPADO` | disciplina em uso por outra gravação; tente de novo. **Transitório.** No `sync`: resultado `erro`; online: `409` | |
| `ERRO_INTERNO` | falha inesperada (detalhes só no log). **Transitório.** No `sync`: resultado `erro`; online: `500` | |
| `REGRA_DE_NEGOCIO` | regra do site sem código próprio (inclui "nenhum aluno elegível" na chamada e "itens recusados por motivos diferentes" em `nota`); `mensagem` vem do servidor, texto não estável, o app só exibe. **Definitivo** | |

---

## 7. O que mudou no servidor e deploy

**Nenhuma migration e nenhuma tabela ou coluna nova.** Código novo em `SEGEPES.Application` (`ProfessorApp*`) e `SEGEPES.Web` (`AppProfessorController`), reaproveitando serviços e entidades do site; mudanças em serviços compartilhados só **aditivas** ou com comportamento do site idêntico (coberto por testes).

- **Escopo do professor:** `ProfessorAppEscopoService` (lista por atribuição na data, `ObterDisciplina`, `PodeEditar`) sobre a consulta nova `IDisciplinaModuloRepository.ListarDoProfessor`. O filtro do site (atributo MVC/extensão de `IIdentity`) **não** foi substituído; continua como estava.
- **Data de referência por escopo, não por parâmetro:** em vez de um parâmetro opcional em cada verificação, há o serviço singleton `IDataReferenciaAcademica` (`Hoje` + `Usar(data)`, escopo ambiente por `AsyncLocal`). O `sync` envolve cada operação em `Usar(dataDaCaptura)`, e as verificações de janela excepcional (`PautaCongelamentoService`), "aula futura" (`AlunoAulaService`) e "mês anterior" (`FrequenciaMensalCompletudeService`) leem `Hoje` dele. Fora do `sync`, `Hoje` é a data de hoje em `America/Sao_Paulo` (o site passou a usar esse fuso explicitamente nessas três verificações).
- **Chamada:** `ProfessorAppChamadaService`. O núcleo de `AulaController.SalvarFrequencia` **não** foi extraído: o serviço reaproveita as mesmas peças (transação serializável com trava por disciplina `IFrequenciaChamadaTransaction`, `FrequenciaChamadaPlanejador`, `IAlunoAulaService`, transição para `Ministrada` por `IAulaService.Editar`, recálculo de totais) e compara e grava **por aluno** no lugar do hash `versaoChamada` do site. O endpoint antigo `api/LoteApi/frequencia` não é usado.
- **Conteúdo:** `ProfessorAppConteudoService`, com os aditivos `IAulaService.AtualizarConteudo`, `IAulaRepository.BuscarSemRastreio` e `AtualizarDescricao` (grava só a coluna do conteúdo; `IAulaService.Editar` do site ficou igual).
- **Notas:** `ProfessorAppNotaService` + o aditivo `IAvaliacaoAlunoService.SalvarNotasPorItem` (valida e grava **item a item**, na transação serializável do site) e `NotificarPrimeirosLancamentos`; `SalvarNotasLote` do site ficou igual. Regras de elegibilidade e bloqueio compartilhadas com o pacote (`ProfessorAppRegrasNota`).
- **Sync:** `ProfessorAppSyncService` (validação da requisição, relógio `ProfessorAppRelogioService`, ordem, **um escopo de DI por operação**, falha isolada) e o limitador `AppSyncPolicy` no `AddRateLimiter` existente (a partição usa o bearer validado, porque o limitador roda antes da autenticação).
- **Aulas e avaliações online:** `ProfessorAppAulaService` (com o aditivo `IAulaService.CancelarComMotivo`) e `ProfessorAppAvaliacaoService` (versão `AvaliacaoVersaoHelper`, formato v2).
- **Auditoria:** na auditoria acadêmica existente, sem coluna nova. No `sync`, a justificativa leva `app:op=<operationId>;captura=<ISO>;recebido=<ISO>[;aparelho=<ISO>][;relogioDivergente=1]`; nas rotas online, `app:online=<rota>;recebido=<ISO>`. **R19:** para conteúdo de aula, conteúdo da aula avulsa e motivo de cancelamento, a auditoria guarda **só o tamanho** do texto (ex.: "152 caracteres"), porque o texto pode citar alunos e a coluna tem 500 caracteres: o conteúdo anterior **não** é recuperável pela auditoria (decisão a confirmar com o usuário; a alternativa é guardar o texto truncado em 500). Avaliações: ids, nomes dos campos alterados, valores numéricos e tamanhos (nunca título/descrição). Notas: valor anterior e novo (nunca a observação).
- **Códigos:** `ProfessorAppCodigo` (tabela única) e `ProfessorAppExcecaoClassificador`, que traduz exceções do site pelo **tipo**, nunca pelo texto (`DefaultException`/`AcademicIntegrityException` → `REGRA_DE_NEGOCIO` ou o código do bloqueio; `PeriodoEncerradoException` → `PERIODO_ENCERRADO`; deadlock/trava/tempo esgotado → `OCUPADO`; resto → `ERRO_INTERNO`).
- **Envelope de erro com `detalhes`:** `AppApiErroDetalhado` (igual ao `AppApiErro` quando não há detalhes).
- **Swagger:** as 12 rotas entram no documento `app-v1` (pelo predicado de inclusão já existente, que pega todo `api/app/v1/**`), todas com o Bearer; nenhuma no `v1` do site. Testes em `SEGEPES.Tests/Infrastructure/AppSwaggerDocumentTests.cs`.

**Configuração (opcional):** seção `AppApi:Sync` (variáveis `AppApi__Sync__ToleranciaDias`, `AppApi__Sync__MaxOperacoes`, `AppApi__Sync__MaxBytes`); sem ela valem 7, 100 e 524288. O pacote publica os valores vigentes.

**Checklist de deploy:**

1. **Sem migration** e sem mudança de banco esperada. Nenhuma variável nova obrigatória.
2. **HML:** reconstruir a imagem com o código novo (não há passo de banco); conferir que o fuso `America/Sao_Paulo` existe na imagem (já existe hoje).
3. **Desempenho a observar:** as notas e as avaliações usam transação **serializável** (como o site). Não há índice conhecido em `AvaliacoesAlunos` além do único `(AvaliacaoId, AlunoDisciplinaId)`; travas de intervalo podem elevar a taxa de deadlock e, com isso, de `OCUPADO` sob uso concorrente (o servidor repete automaticamente antes de devolver `OCUPADO`). Acompanhar nos logs (`OCUPADO` aparece com o código).
4. O pacote faz algumas dezenas de consultas por chamada (constante em número de aulas e alunos); `GET professor/disciplinas` faz uma leitura de alunos por disciplina. Acompanhar o tempo de resposta com muitos professores.
5. **Medir o lote grande no HML antes de liberar.** O `sync` processa as operações em sequência e o proxy corta a requisição em **60 s** (`proxy_read_timeout`). Antes da liberação, medir no HML um lote de **100 `chamada`** (o pior caso) e **definir com o resultado** o tamanho máximo de lote que o app deve usar e o `proxy_read_timeout` do `sync`. Até a medição, o app usa lotes de **no máximo 25 operações** (guia do app, §4). Para o servidor, as opções `AppApi:Sync` são validadas na partida (`ToleranciaDias` 1 a 30, `MaxOperacoes` 1 a 500, `MaxBytes` 1024 a 4194304): valor fora da faixa impede a subida.
6. Os scripts `Scripts/Ops*` registram as dependências novas (eles já falhavam ao montar o grafo de DI antes desta fase, por falta de `IDistributedCache`; nada mudou nisso).

## 8. Pontos em aberto

1. **Hora do lançamento e congelamento (a confirmar com os CEETs).** O usuário decidiu que vale a hora do lançamento no aparelho, com tolerância (7 dias). Hoje o sistema **não guarda a data em que um período foi encerrado, uma pauta foi congelada ou um fechamento foi concluído**; só o estado atual. Por isso a v1 aplica a data de captura apenas às regras que dependem de **data**, e avalia o congelamento por **estado, no recebimento**: uma chamada feita na sexta, com a pauta congelada no sábado, é recusada se sincronizada na segunda (`PAUTA_OFICIAL_CONGELADA`; o caminho é a janela excepcional que já existe). Aceitar retroativamente exigiria **gravar a data do congelamento**, uma mudança de banco que só se faz com a sua autorização.
2. **Tolerância:** 7 dias é o valor configurado; o número exato precisa ser acordado (configurável sem novo deploy de código, §7).
3. **Troca de professor da disciplina (alterado em relação à versão aprovada).** No `sync`, o professor precisa estar atribuído à disciplina **na data da captura** (senão `NAO_ENCONTRADO`) **e** na data da aula/avaliação (senão `SEM_PERMISSAO_DISCIPLINA`). Consequência: o que o professor antigo lançou no aparelho **antes** da troca ainda sobe (dentro da tolerância); o que ele lançar **depois** da troca é recusado com `NAO_ENCONTRADO`, inclusive para aulas de antes da troca (**dentro da tolerância, isso depende do relógio declarado pelo aparelho**: ver §4.2, "O relógio de captura é declarado pelo cliente"). Nas leituras e rotas online, só vale a atribuição de **hoje**: quem saiu deixa de ver a disciplina. Se o produto quiser que o professor antigo continue lançando datas anteriores à troca, é uma mudança de regra a decidir.
4. **Conteúdo mais estreito que o site** (§4.7): o site revalida dia letivo e duplicidade ao editar o formulário da aula; o app não, e também não confere data futura. Confirmar que é aceitável.
5. **Recuperação final sistêmica** fica só no site na v1.
6. **Aula `DirecionadaAOutroFim`:** confirmado na implementação: a chamada e o conteúdo **não** a tratam de forma especial (como o site); o cancelamento a recusa (`REGRA_DE_NEGOCIO`).
7. **Cancelar aula pelo app** e a **confirmação de exclusão de avaliação com notas** são regras **novas** (o site não tem). Confirmar. O cancelamento substitui o conteúdo da aula pelo motivo (o conteúdo anterior se perde, e a auditoria só guarda o tamanho: R19).
8. **Avaliação editada com nota já lançada:** o site não impede reduzir o `valor` abaixo das notas existentes nem recalcula a nota final. O app **herda** o comportamento do servidor; corrigir isso é uma decisão de regra do site, fora deste contrato.
9. **Notificação ao aluno** no primeiro lançamento sai na hora do processamento, não na da captura; um lote offline pode gerar vários avisos de uma vez. Se a confirmação da transação se perder e o servidor repetir a gravação, os itens voltam `ja_aplicado` e esse primeiro aviso pode não sair.
10. **Fuso:** resolvido. O "hoje" acadêmico do servidor usa `America/Sao_Paulo` explicitamente (§7).
11. **`statusFechamento`/`statusPauta` em `detalhes`** (lacuna conhecida): o contrato aprovado os listava, mas o bloqueio do site não carrega o status de forma estruturada; o app deve usar só o código (e a `mensagem`/`orientacaoReabertura` para exibir). Também falta `statusPeriodo` em alguns `PERIODO_ENCERRADO` (§6).
12. **Auditoria só com o tamanho do texto** (R19, §7): confirmar com o usuário.
13. **Relógio de captura declarado pelo cliente** (§4.2): a tolerância de 7 dias é uma janela de confiança. Possível melhoria na v2: **token assinado pelo servidor para `servidorEm`**, que deixa de aceitar uma data recuada por um cliente adulterado.

---

## 9. Testar com curl

O HML é testado com `curl` (o Swagger só existe em Development). **Use somente placeholders**: nunca cole CPF, senha, token, host ou nomes de alunos reais neste guia, em ticket, chat ou histórico compartilhado. Requer `curl`, `jq` e `uuidgen`.

> **Cuidados.** O login usa **credenciais reais** de um **professor de teste**. O `sync` e as rotas online **gravam de verdade** (chamada, conteúdo, notas com aviso ao aluno, aulas, avaliações): use uma disciplina de teste. Ao final, faça logout e apague as variáveis (§9.6).

### 9.1 Variáveis e login (professor)

```bash
HOST="https://<host-do-ambiente>"          # sem barra final
BASE="$HOST/api/app/v1"
CPF="<cpf-do-professor-de-teste>"
DEVICE_ID="curl-prof-001"                  # instalacaoId: qualquer texto de até 64 caracteres
read -rs -p "Senha: " SENHA; echo          # não grava a senha no histórico
export CPF SENHA

RESP=$(jq -n --arg dev "$DEVICE_ID" \
  '{cpf:$ENV.CPF, senha:$ENV.SENHA, instalacaoId:$dev, plataforma:"Android", versaoApp:"0.0.0-curl", modelo:"curl"}' \
  | curl -sS -X POST "$BASE/auth/login" -H 'Content-Type: application/json' -d @-)
echo "$RESP" | jq '{deveTrocarSenha: .data.deveTrocarSenha, contexto: .data.contextoAtual}'   # nunca imprima os tokens
TOKEN=$(echo "$RESP" | jq -r '.data.accessToken')
REFRESH=$(echo "$RESP" | jq -r '.data.refreshToken')

# atalhos
prof_get()  { curl -sS -w '\nHTTP %{http_code}\n' -H "Authorization: Bearer $TOKEN" "$BASE/$1"; }
prof_send() { curl -sS -w '\nHTTP %{http_code}\n' -X "$1" "$BASE/$2" -H "Authorization: Bearer $TOKEN" \
                -H 'Content-Type: application/json' ${3:+-d "$3"}; }
```

O contexto precisa ser `Professor` (o login já prefere Professor; se não, use `POST auth/contexto` como em [API_APP_V1.md §9.1](API_APP_V1.md#91-variáveis-e-login)). O access token dura 15 minutos: renove com `auth/refresh` como no guia do aluno.

### 9.2 Leituras (rotas 1 a 5)

```bash
prof_get "professor/disciplinas"                                        # 1
DISC_ID="<id-de-uma-disciplina-da-lista>"
prof_get "professor/disciplinas/$DISC_ID/pacote" > pacote.json          # 2 (janela padrão)
sed '$d' pacote.json | jq '{geradoEm: .data.geradoEm, bloqueio: .data.bloqueio, sincronizacao: .data.sincronizacao,
  aulas: [.data.aulas[] | {id, data, status, quantidadeAulas, podeLancar: .chamada.podeLancar, motivo: .chamada.motivoBloqueio}],
  avaliacoes: [.data.avaliacoes[] | {id, titulo, versao, podeLancar, motivoBloqueio}]}'
prof_get "professor/disciplinas/$DISC_ID/pacote?aulasDe=<yyyy-MM-dd>&aulasAte=<yyyy-MM-dd>"   #   (janela de até 120 dias)
prof_get "professor/disciplinas/$DISC_ID/pacote?aulasDe=2000-01-01"     #   esperado: 400 REQUISICAO_INVALIDA (janela > 120 dias)

AULA_ID="<id-de-uma-aula-do-pacote-com-podeLancar-true>"
AVAL_ID="<id-de-uma-avaliacao-do-pacote-com-podeLancar-true>"
prof_get "professor/aulas/$AULA_ID/chamada"                             # 3
prof_get "professor/avaliacoes/$AVAL_ID/notas"                          # 4
prof_get "professor/disciplinas/$DISC_ID/resultados"                    # 5
```

(`sed '$d'` tira a linha `HTTP …` do atalho antes do `jq`.)

### 9.3 Sincronização: chamada, conteúdo e nota num lote, e o reenvio

Monta um lote a partir do pacote baixado: a chamada da aula com **todos os elegíveis presentes** (`"p"` em todos os horários), o conteúdo da mesma aula e a nota de um aluno elegível da avaliação. A captura usa `fonte: "aparelho"` com `servidorEm` = `geradoEm` do pacote.

```bash
ALUNO_ID="<alunoDisciplinaId-elegivel-na-avaliacao>"
NOTA="<nota-inteira-entre-0-e-o-valor>"
AGORA=$(date -u +%Y-%m-%dT%H:%M:%SZ)

sed '$d' pacote.json | jq --arg dev "$DEVICE_ID" --arg agora "$AGORA" \
  --argjson aula "$AULA_ID" --argjson aval "$AVAL_ID" --argjson aluno "$ALUNO_ID" --argjson nota "$NOTA" \
  --arg op1 "$(uuidgen)" --arg op2 "$(uuidgen)" --arg op3 "$(uuidgen)" '
  .data as $p
  | ($p.aulas[] | select(.id == $aula)) as $a
  | ($p.avaliacoes[] | select(.id == $aval)) as $v
  | {capturado: {fonte: "aparelho", servidorEm: $p.geradoEm, aparelhoEm: $agora}} as $c
  | (first($v.notas[] | select(.alunoDisciplinaId == $aluno)) // {nota: null, observacao: null}) as $nb
  | {instalacaoId: $dev, operacoes: [
      ({operationId: $op1, tipo: "chamada", aulaId: $a.id} + $c + {alunos: [
         $a.chamada.elegiveis[] as $id
         | {alunoDisciplinaId: $id,
            slots: [range($a.quantidadeAulas) | "p"],
            base: (first($a.chamada.registros[] | select(.alunoDisciplinaId == $id) | .slots) // null) }]}),
      ({operationId: $op2, tipo: "conteudo", aulaId: $a.id,
        conteudo: "Conteúdo de teste via curl", base: {conteudo: $a.conteudo}} + $c),
      ({operationId: $op3, tipo: "nota", avaliacaoId: $v.id,
        notas: [{alunoDisciplinaId: $aluno, nota: $nota, observacao: null,
                 base: {nota: $nb.nota, observacao: $nb.observacao}}]} + $c)
    ]}' > sync.json

curl -sS -w '\nHTTP %{http_code}\n' -X POST "$BASE/professor/sync" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' --data-binary @sync.json
# esperado: HTTP 200 e um resultado por operação, na ordem do lote: "aceito" (ou "ja_aplicado" se já era esse o estado)

# reenvio do MESMO lote (simula resposta perdida): o estado já é o enviado
curl -sS -X POST "$BASE/professor/sync" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' --data-binary @sync.json | jq '[.data.resultados[] | {tipo, resultado, codigo}]'
# esperado: as três operações com "resultado": "ja_aplicado"
```

Negativas úteis no `sync`: `operationId` repetido no lote → `400 REQUISICAO_INVALIDA` inteiro; `"operationId": "abc"` → só aquela operação `recusado` `REQUISICAO_INVALIDA`; `servidorEm` 8 dias antes de agora com `fonte: "aparelho"` e `aparelhoEm` igual → `recusado` `TOLERANCIA_EXCEDIDA` com `detalhes`; `"fonte": "outra"` → `RELOGIO_INVALIDO`; chamada sem um dos elegíveis → `CHAMADA_INCOMPLETA` com `detalhes.faltantes`; mais de 30 requisições em um minuto → `429` em texto.

### 9.4 Rotas online de aulas (7 a 9)

Os corpos de sucesso citados nos comentários são o conteúdo de `data` do envelope `ApiResponse` (§5).

```bash
prof_send POST "professor/disciplinas/$DISC_ID/aulas/gerar"                     # 7: 200, data = {"criadas": N} (ou 400 SEM_DATAS se nada a gerar)
prof_send POST "professor/disciplinas/$DISC_ID/aulas" '{"data":"<yyyy-MM-dd>","conteudo":null}'   # 8: 201, data = a aula
NOVA_AULA_ID="<id-da-aula-criada>"
prof_send POST "professor/aulas/$NOVA_AULA_ID/cancelar" '{"motivo":"Teste via curl"}'               # 9: 204 (sem frequência)
prof_send POST "professor/aulas/$NOVA_AULA_ID/cancelar" '{"motivo":"Teste via curl"}'               #    de novo: 400 AULA_CANCELADA
```

### 9.5 Rotas online de avaliações (10 a 12)

```bash
RESP=$(curl -sS -X POST "$BASE/professor/disciplinas/$DISC_ID/avaliacoes" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"titulo":"Teste curl","descricao":null,"valor":1,"data":"<yyyy-MM-dd>","tipo":"Atividade","etapaId":null,"permiteRecuperacao":false,"notaMinimaRecuperacao":null,"avaliacaoOrigemId":null}')
echo "$RESP" | jq '{code, avaliacao: .data.avaliacao | {id, versao, valor}, pontosDistribuidos: .data.pontosDistribuidos}'   # 10: 201
NOVA_AVAL_ID=$(echo "$RESP" | jq -r '.data.avaliacao.id'); VERSAO=$(echo "$RESP" | jq -r '.data.avaliacao.versao')

# 11: editar (200 com a avaliação e a versão nova)
RESP=$(jq -n --arg v "$VERSAO" '{titulo:"Teste curl (editado)",descricao:null,valor:1,data:"<yyyy-MM-dd>",tipo:"Atividade",etapaId:null,permiteRecuperacao:false,notaMinimaRecuperacao:null,versao:$v}' \
  | curl -sS -X PUT "$BASE/professor/avaliacoes/$NOVA_AVAL_ID" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d @-)
echo "$RESP" | jq '{titulo: .data.titulo, versao: .data.versao}'
# repetir o MESMO PUT com a versão antiga: 409 CONFLITO_VERSAO com detalhes.versaoAtual
NOVA_VERSAO=$(echo "$RESP" | jq -r '.data.versao')

# 12: excluir (204); com notas lançadas e sem confirmar: 409 AVALIACAO_TEM_NOTAS
prof_send DELETE "professor/avaliacoes/$NOVA_AVAL_ID?versao=$NOVA_VERSAO&confirmarExclusaoDeNotas=false"
```

### 9.6 Negativas e encerramento

```bash
curl -sS -i "$BASE/professor/disciplinas"                                       # sem bearer: 401 NAO_AUTENTICADO
prof_get "professor/disciplinas/<id-de-disciplina-de-outro-professor>/pacote"   # 404 NAO_ENCONTRADO, idêntico a
prof_get "professor/disciplinas/999999999/pacote"                               #   um id inexistente
# token de ALUNO em professor/** (login de aluno de teste como em API_APP_V1.md §9.1): 403 PERFIL_NAO_DISPONIVEL_NO_APP

curl -sS -w 'HTTP %{http_code}\n' -X POST "$BASE/auth/logout" -H "Authorization: Bearer $TOKEN"   # 204
rm -f pacote.json sync.json
unset TOKEN REFRESH CPF SENHA
```

---

## 10. Instruções para o aplicativo (fila offline, sincronização e conflitos)

O passo a passo para a sessão que escreve o app Flutter (download e cache do pacote, forma da fila offline, quando e como chamar o `sync`, como interpretar cada resultado, UX de conflito, relógio, códigos definitivos e transitórios, 401/403/429, e um roteiro de testes manuais contra o HML) está no documento companheiro [**API_APP_V1_PROFESSOR_APP.md**](API_APP_V1_PROFESSOR_APP.md). Em divergência, este contrato e o servidor valem.
