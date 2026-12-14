> **Cópia de referência.** A fonte de verdade é `docs/central/guias/API_APP_V1_PROFESSOR_APP.md` no repositório do backend (SEGEPES), branch `feat/app-fase3-professor-backend`. Se mudar lá, atualize esta cópia; em divergência, vale o backend.

# Instruções para o aplicativo (fila offline, sincronização e conflitos)

Companheiro do contrato [API_APP_V1_PROFESSOR.md](API_APP_V1_PROFESSOR.md) (v1.1, implementado na branch `feat/app-fase3-professor-backend`). Público: a sessão que escreve o app Flutter do professor. Aqui está **o que o app precisa fazer**, passo a passo; formatos, regras e códigos completos estão no contrato (as referências `§` abaixo são dele). Texto e contrato apenas: nenhuma decisão de implementação Flutter está fixada aqui. Em divergência, o contrato e o servidor valem.

---

## 1. Princípios

1. **O servidor decide tudo o que é acadêmico.** O app nunca calcula elegibilidade, bloqueio, média, situação, percentual nem pontos distribuídos: mostra o que veio do servidor, com o `geradoEm` ("atualizado em…").
2. **Nada se perde em silêncio.** Toda operação feita offline fica numa fila local até o servidor responder `aceito`, `ja_aplicado`, ou até o professor **decidir** explicitamente (conflito, recusa).
3. **Reaja ao código, nunca ao texto.** `resultado` e `codigo` são estáveis; `mensagem` é só para exibir (pode citar nomes de alunos: não registre em log nem envie a serviços externos).
4. **Dados de menores.** Banco local criptografado; nenhum CPF trafega nem deve ser guardado; nomes de alunos só no banco local.

## 2. Download e cache

1. **Lista:** `GET professor/disciplinas` (§3.1). Guarde as disciplinas com `bloqueio`, `modulo.status` e `periodo.status`. Não há "período atual": mostre tudo.
2. **Pacote por disciplina:** `GET professor/disciplinas/{id}/pacote` (§3.2). Use a janela padrão (hoje − 30 a hoje + 14). Se precisar de outra janela, mande **`aulasDe` e `aulasAte` juntos**, com no máximo 120 dias entre eles (um `aulasDe` sozinho combina com o `aulasAte` padrão e pode dar `400`).
3. **Guarde o pacote inteiro** (substituindo o anterior da mesma disciplina, de forma atômica): `geradoEm`, `disciplina`, `bloqueio`, `parametros`, `sincronizacao`, `etapas`, `alunos`, `aulas` (com `chamada.elegiveis`, `chamada.registros`, `podeLancar`, `motivoBloqueio`), `pendenciasFrequencia`, `avaliacoes` (com `versao`, `elegiveis`, `notas`) e `pontosDistribuidos`.
4. **Guarde também o `geradoEm`** como "última hora do servidor" (ver §5): ele é o `servidorEm` das capturas seguintes, junto com o instante do relógio monotônico em que a resposta chegou.
5. **Valor local × valor-base.** Para cada slot de chamada, conteúdo e nota, guarde **dois** valores: o **base** (o que o servidor mandou no último download) e o **local** (o que o professor editou). A operação da fila leva os dois (§3).
6. `quantidadeAulas` da aula é o número de slots que a chamada deve ter (o servidor compara com ele).
7. `registros` ausente para um aluno = todos `"vazio"`; nota ausente = sem lançamento (`null`, nunca `0`).
8. **Quando baixar de novo** (ver também §8): ao abrir a disciplina com rede; depois de cada `sync` que teve `aceito`/`conflito`/`recusado`; depois de qualquer erro numa rota online; ao receber `CHAMADA_INCOMPLETA`, `QUANTIDADE_DIVERGENTE`, `MES_ANTERIOR_PENDENTE`, `NAO_ENCONTRADO`, `CONFLITO_VERSAO`; quando o pacote local tiver mais de um dia.

## 3. O que vai para a fila offline

Só **três** tipos são offline: `chamada`, `conteudo` e `nota` (§4.6–4.8). Aulas (gerar, avulsa, cancelar) e avaliações (criar, editar, excluir) são **só online** (§5): sem rede, a interface não oferece a ação (ou avisa que precisa de sinal); nada disso entra na fila.

Cada item da fila guarda, no momento em que o professor confirma:

| Campo | Valor |
|---|---|
| `operationId` | UUID v4 novo, **36 caracteres** (`8-4-4-4-12`), gerado na criação do item e **nunca reaproveitado** para outra operação |
| `tipo` | `"chamada"`, `"conteudo"` ou `"nota"` |
| `capturado` | `{ "fonte", "servidorEm", "decorridoMs", "aparelhoEm" }` (§5) |
| alvo | `aulaId` (chamada, conteúdo) ou `avaliacaoId` (nota) |
| dados | ver abaixo |
| estado local | `pendente` / `enviando` / `conflito` / `recusado` / concluído (controle do app) |

Formas (exatamente como no contrato; campos desconhecidos são ignorados pelo servidor):

```json
{ "operationId": "6f1c3a52-0d4e-4b7a-9c11-2f0e5d6a7b80", "tipo": "chamada",
  "capturado": { "fonte": "servidor+monotonico", "servidorEm": "2026-12-14T13:00:00+00:00", "decorridoMs": 5400000, "aparelhoEm": "2026-12-14T11:30:00-03:00" },
  "aulaId": 7001,
  "alunos": [ { "alunoDisciplinaId": 9001, "slots": ["p", "f"], "base": ["p", "vazio"] },
              { "alunoDisciplinaId": 9002, "slots": ["p", "p"], "base": null } ] }

{ "operationId": "…", "tipo": "conteudo", "capturado": { … }, "aulaId": 7001,
  "conteudo": "Normalização, 3FN", "base": { "conteudo": null } }

{ "operationId": "…", "tipo": "nota", "capturado": { … }, "avaliacaoId": 4001,
  "notas": [ { "alunoDisciplinaId": 9001, "nota": 24, "observacao": null, "base": { "nota": null, "observacao": null } } ] }
```

Regras de montagem:

- **Chamada:** **todos** os `elegiveis` da aula, cada um com `quantidadeAulas` slots preenchidos (`"p"`, `"f"`; `"fj"` só onde o pacote já tinha `"fj"`, que o servidor preserva). O professor **não cria** falta justificada. `base` = os slots do pacote para o aluno, ou `null` se ele não tinha registro. Uma operação por aula (a última edição substitui a anterior **enquanto ainda não foi enviada**).
- **Conteúdo:** sempre envie o campo `conteudo` (use `null` explícito para limpar; `""` vale `null`); até 4000 caracteres. `base` é obrigatório (`{ "conteudo": null }` se estava vazio). Não ofereça edição de conteúdo em aula `Cancelada` (o campo guarda o motivo).
- **Nota:** inteiro entre 0 e `valor`; `observacao` até 500 caracteres ou `null`; `base` obrigatório em cada item, com **o inteiro que o pacote mostrou** (`base.nota = null` se não havia lançamento). Não há como apagar uma nota: não envie `nota: null`. Um aluno por item, sem repetir. Agrupe as notas de uma avaliação numa operação (até 500 itens).
- Não ofereça lançamento quando o pacote diz `podeLancar: false` (mostre o `motivoBloqueio`), com uma exceção conhecida: o servidor pode aceitar chamada em **correção residual** que o pacote mostra bloqueada (§4.6). Se o produto quiser permitir esse caso, a interface precisa de um caminho explícito ("tentar mesmo assim"); o padrão seguro é respeitar o pacote.
- Edições depois do envio criam **outra** operação (novo `operationId`), com `base` = o valor que o servidor confirmou.

## 4. Quando e como chamar o `sync`

1. **Quando:** ao recuperar a rede, ao abrir o app, ao voltar ao primeiro plano, depois de confirmar uma chamada (se houver rede) e periodicamente enquanto houver itens pendentes (sem passar de 30 requisições por minuto por usuário).
2. **Lotes:** até **`sincronizacao.maxOperacoesPorLote`** operações (100) e **`maxBytesPorLote`** bytes (512 KB) por requisição; use os valores do pacote. Fila maior = vários lotes **em sequência** (um de cada vez, nunca em paralelo). **Atenção ao primeiro `sync` grande:** o servidor processa as operações uma a uma e um lote cheio pode demorar mais que o corte de **60 s** do proxy reverso (o app recebe `504` ou estoura o tempo, mesmo com o servidor ainda trabalhando). Por isso:
   1. **Divida o primeiro `sync` (e qualquer fila grande) em lotes de no máximo 25 operações**, mesmo que o pacote permita 100. O tamanho definitivo será confirmado depois de medir no HML; até lá, 25 é o teto.
   2. **Trate `504` e tempo esgotado como "resultado desconhecido", não como falha:** nenhuma operação do lote deve ser descartada nem marcada como recusada. Volte os itens para `pendente` e **reenvie as mesmas operações, com os mesmos `operationId`** (o servidor é idempotente por estado: o que já foi gravado volta `ja_aplicado`). O servidor não inicia mais operações depois que a conexão cai; as já concluídas ficam gravadas.
   3. **Nunca rode dois `sync` do mesmo usuário ao mesmo tempo** (nem de dois aparelhos, na medida do possível): um reenvio concorrente compete pelas mesmas travas por disciplina e gera `OCUPADO`. Antes de reenviar depois de um tempo esgotado, espere a requisição anterior terminar ou ser abandonada pela rede, e use um recuo (ex.: 10 s, 30 s, 1 min).
3. **Ordem:** mantenha a fila em **FIFO** (ordem de criação). O servidor processa as chamadas por data da aula, depois conteúdos, depois notas (§4.4); mesmo assim, envie na ordem em que foram feitas.
4. **Corpo:** `{ "instalacaoId": "<o mesmo do login>", "operacoes": [ … ] }`. Nunca repita um `operationId` dentro do mesmo lote (a requisição inteira volta `400`).
5. **Marque os itens como `enviando`** antes da requisição. Se a resposta não chegar (rede caiu, tempo esgotado, `5xx`), **volte-os para `pendente` e reenvie depois**: o servidor é idempotente por estado e um reenvio de algo já gravado volta `ja_aplicado`.
6. **Respostas da requisição inteira:**

| HTTP | Significa | O app faz |
|---|---|---|
| `200` | um resultado por operação, na ordem do lote | trata cada um (§5 abaixo) |
| `400 REQUISICAO_INVALIDA` | o lote está malformado (JSON, tipos de valor, `operationId` repetido, mais de 100, acima de 512 KB, `instalacaoId` vazio) | **bug do app**: não reenvie o mesmo lote; registre o problema (sem dados de alunos), divida o lote ou corrija o item ofensor |
| `401 NAO_AUTENTICADO` | access expirado | um `auth/refresh` e repete **uma vez** |
| `401 SESSAO_INVALIDA` | sessão encerrada | vai ao login **preservando a fila**; reenvia depois do novo login, no mesmo contexto de professor |
| `403 SENHA_TROCA_OBRIGATORIA` | troca de senha pendente | leva à troca de senha; a fila espera |
| `403 PERFIL_NAO_DISPONIVEL_NO_APP` | o token não é de professor (contexto errado) | troca para o contexto Professor da mesma instituição; a fila é desse contexto |
| `429` (texto puro) | mais de 30 sync/min do usuário (todos os aparelhos somados) | espera com recuo (ex.: 30 s, 60 s, 120 s…) e tenta de novo; não leia JSON |
| `503 MANUTENCAO` | manutenção | mantém a sessão e a fila; tenta mais tarde com recuo |
| rede/`5xx` (inclusive `504` e tempo esgotado) | sem resposta útil: **resultado desconhecido** | itens voltam a `pendente`; reenvia as **mesmas** operações (mesmos `operationId`) depois, com recuo exponencial; considere lotes menores (item 2) |

## 5. Como interpretar cada resultado

| `resultado` | O app faz |
|---|---|
| `aceito` | remove da fila; o valor local vira o novo base. Se vierem `ignorados` (alunos não elegíveis na data, preservados como estavam) ou `preservados` (falta justificada existente mantida), mostre um aviso discreto e atualize os slots com o que o servidor manteve (o pacote novo confirma). |
| `ja_aplicado` | igual a `aceito`: o servidor já tinha esse valor. |
| `parcial` | só em `nota`: trate cada item de `itens` como abaixo; os aceitos saem da fila. |
| `conflito` | **pare** o item e peça decisão ao professor (§6). Em `chamada`, nada da aula foi gravado. |
| `recusado` | **definitivo**: mova para a tela de **pendências**, com a `mensagem` e o `codigo`. Não reenvie a mesma operação. O professor corrige (gera outra operação) ou descarta explicitamente. |
| `erro` | **transitório** (`OCUPADO` ou `ERRO_INTERNO`): mantém na fila e tenta de novo depois, com recuo exponencial (ex.: 10 s, 30 s, 1 min, 5 min…, com limite e variação aleatória). |

Por item (`nota`): `aceito`/`ja_aplicado` saem da fila; `conflito` com `atual: { nota, observacao }` vai para a decisão; `recusado` vai para pendências com o código do item.

**Códigos transitórios:** só `OCUPADO` e `ERRO_INTERNO` (sempre em resultado `erro`). **Todo o resto é definitivo**, inclusive `REGRA_DE_NEGOCIO`.

O que mostrar e o que fazer em recusas comuns (lista completa no §6 do contrato):

| Código | Ação sugerida |
|---|---|
| `TOLERANCIA_EXCEDIDA` | "Lançamento feito há mais de N dias (`toleranciaDias`); não pode mais ser sincronizado. Registre pelo site com a secretaria." `detalhes.horaEfetiva` e `recebidoEm` ajudam a explicar. |
| `RELOGIO_INVALIDO` | bug ou relógio inconsistente: a hora da captura ficou no futuro ou faltou `servidorEm`/`decorridoMs`. Mostre e permita descartar; revise a montagem de `capturado`. |
| `CHAMADA_INCOMPLETA` | baixe o pacote, peça ao professor só os alunos de `detalhes.faltantes` e crie **outra** operação com todos. |
| `QUANTIDADE_DIVERGENTE` | a aula mudou de quantidade (`detalhes.quantidadeAulas`): baixe o pacote e refaça a chamada. |
| `MES_ANTERIOR_PENDENTE` | mostre os meses de `detalhes.pendencias`; complete-os primeiro e reenvie como operação nova. |
| `FALTA_JUSTIFICADA_NAO_PERMITIDA` | troque o `"fj"` novo por `"f"` (o professor não cria falta justificada) e crie outra operação. |
| `AULA_CANCELADA`, `NAO_ENCONTRADO` | a aula/avaliação não existe mais para este professor (ou ele foi substituído na disciplina): descarte e baixe a lista e o pacote. |
| `SEM_PERMISSAO_DISCIPLINA` | o professor não estava atribuído na data da aula/avaliação: descarte; é assunto da secretaria. |
| `PERIODO_ENCERRADO`, `FECHAMENTO_CONCLUIDO`, `PAUTA_OFICIAL_CONGELADA`, `MODULO_NAO_PERMITE` | diário fechado para o app: mostre a `mensagem` (e, no pacote, `orientacaoReabertura`). Uma operação **já gravada** e reenviada depois do congelamento também volta assim: confira no pacote novo antes de dizer ao professor que "não foi salvo". |
| `NOTA_NAO_INTEIRA`, `NOTA_FORA_DA_FAIXA`, `ALUNO_*`, `FICHA_FECHADA` | por item: mostre o aluno e o motivo; o professor corrige e reenvia só ele. |
| `REQUISICAO_INVALIDA` (por operação) | bug de montagem (UUID fora do formato, `base` ausente, nota `null`, observação longa): registre e permita descartar. |
| `REGRA_DE_NEGOCIO` | mostre a `mensagem` como veio; permita descartar. |

## 6. Conflito: "usar o do servidor" × "manter o meu"

Quando `resultado` é `conflito` (operação, ou item em `nota`), o app mostra lado a lado o **valor do professor** e o **`atual`** do servidor e oferece duas ações, sem mesclar:

- **Usar o do servidor:** descarta a operação (ou o item) e grava `atual` no banco local como valor e como base.
- **Manter o meu:** cria **uma operação nova** (novo `operationId`, nova `capturado` com a hora da decisão) com o **mesmo valor novo** e **`base` = o `atual` devolvido**. Se ninguém mudar o valor de novo, ela volta `aceito`.

Onde está o `atual`:

| Tipo | `atual` |
|---|---|
| `chamada` | em `itens`, por aluno em conflito: `{ "slots": [...] }`. A operação nova precisa trazer **todos** os elegíveis de novo; só a `base` dos alunos em conflito muda. |
| `conteudo` | na operação: `{ "conteudo": "…" }` (ou `null`) |
| `nota` | no item: `{ "nota": 18, "observacao": null }` (`nota: null` = não há mais lançamento) |

Para mostrar o estado completo do servidor antes da decisão, use `GET professor/aulas/{id}/chamada` ou `GET professor/avaliacoes/{id}/notas`. **Nota legada fracionária** (ex.: 17,6 aparece como 18): "manter o meu" com `base.nota = 18` grava normalmente.

## 7. Relógio e tolerância

1. **Guarde a última hora do servidor:** em toda resposta do servidor que traga um instante (`geradoEm` dos GETs, `recebidoEm` do `sync`), guarde o instante **e** a leitura do relógio monotônico do aparelho naquele momento (o relógio que não muda quando o usuário altera a hora e que só zera ao reiniciar o aparelho).
2. **Na captura** (quando o professor confirma a chamada, o conteúdo ou a nota):
   - se o relógio monotônico continua válido desde aquela resposta (o aparelho **não** reiniciou): `fonte: "servidor+monotonico"`, `servidorEm` = o instante guardado, `decorridoMs` = monotônico agora − monotônico guardado (inteiro, em ms, nunca negativo);
   - se o aparelho reiniciou (monotônico perdido): `fonte: "aparelho"`, `servidorEm` = o instante guardado, `aparelhoEm` = relógio do aparelho agora;
   - **sempre** mande `aparelhoEm` (relógio do aparelho, com offset) e `servidorEm` (nunca `null`: um `null` derruba o lote inteiro com `400`). Os textos de `fonte` são exatos, em minúsculas.
3. **Tolerância:** `sincronizacao.toleranciaDias` (hoje 7). Uma operação capturada há mais que isso volta `TOLERANCIA_EXCEDIDA`. O app deve **avisar** o professor quando houver itens pendentes perto do limite (ex.: a partir de 5 dias: "Sincronize até <data>"), calculando pela hora da captura guardada. Exatamente 7 dias ainda passa.
4. Divergência de mais de 5 minutos entre `aparelhoEm` e a hora efetiva não recusa nada: só fica registrada na auditoria.
5. As regras de data ("aula futura", "mês anterior incompleto", janela excepcional e **atribuição do professor**) usam a **data da captura**; as de estado (período, pauta, fechamento, ficha, módulo) usam o **recebimento**. Um professor substituído na disciplina ainda sincroniza o que capturou **antes** da troca; o que capturar depois volta `NAO_ENCONTRADO`.

## 8. Quando baixar o pacote de novo

- Depois de um `sync` com qualquer `aceito`, `conflito` ou `recusado` naquela disciplina (para confirmar o estado e as bases).
- Ao receber `CHAMADA_INCOMPLETA`, `QUANTIDADE_DIVERGENTE`, `MES_ANTERIOR_PENDENTE`, `NAO_ENCONTRADO`, `AULA_CANCELADA`, `CONFLITO_VERSAO` ou um bloqueio (`PERIODO_ENCERRADO`, `FECHAMENTO_CONCLUIDO`, `PAUTA_OFICIAL_CONGELADA`, `MODULO_NAO_PERMITE`).
- **Depois de qualquer erro numa rota online** (gerar, avulsa, cancelar, criar/editar/excluir avaliação): a ação pode ter sido feita mesmo com erro (a aula avulsa, por exemplo, pode ter sido criada).
- Ao abrir a disciplina com rede, e quando o pacote local tiver mais de um dia.
- **Antes** de baixar, envie a fila pendente da disciplina (para não sobrescrever o valor local com o base antigo); se algum item ficar em `conflito`/`recusado`, preserve-o.

## 9. Rotas online: cuidados do app

- **Aula avulsa** (`POST …/aulas`): depois de um erro, baixe o pacote antes de tentar de novo; reenviar a mesma data volta `AULA_DUPLICADA`.
- **Criar avaliação** não é idempotente: se a resposta se perder, baixe o pacote e procure a avaliação antes de reenviar (senão cria duas).
- **Editar avaliação** com `versao`: um `PUT` repetido depois de perder o `200` volta `409 CONFLITO_VERSAO`. Baixe a avaliação (`GET avaliacoes/{id}/notas` ou o pacote) e compare: se já tem os valores enviados, considere feito; senão, mostre o conflito com `detalhes.versaoAtual` e os dados novos.
- **Excluir avaliação:** `?versao=<versao>` e, só depois de o professor confirmar, `&confirmarExclusaoDeNotas=true` (minúsculas, uma vez). Sem a confirmação e com notas, o servidor responde `409 AVALIACAO_TEM_NOTAS` com `detalhes.quantidadeNotas`: use isso para perguntar ("Excluir também as N notas?").
- **`404` no `pacote` ou na `chamada` não é prova de que a disciplina saiu:** nessas duas rotas o servidor traduz qualquer exceção de regra para `404`, então um `404` pode ser um problema passageiro. **Nunca apague operações da fila por causa de um `404` em `GET …/pacote` ou `GET …/chamada`.** Baixe de novo a **lista de disciplinas** (`GET professor/disciplinas`) antes de concluir qualquer coisa: se a disciplina continua nela, mantenha a fila e tente o pacote mais tarde; só se ela sumiu da lista é que as operações dela viram pendências para o professor decidir (nunca descarte automático).
- **Status:** `404` = não existe (mais) para este professor; `403 SEM_PERMISSAO_DISCIPLINA` = não atribuído na data; `409 OCUPADO` = tente de novo em instantes; `409 CONFLITO_VERSAO`/`AVALIACAO_TEM_NOTAS` = decisão do usuário; `400` = regra (mostre a `message`); `500` = erro genérico, permita nova tentativa manual. `detalhes` pode vir em qualquer recusa: leia as chaves documentadas e ignore as desconhecidas.

## 10. Telas e textos mínimos

- **Pendências:** lista dos itens `conflito` e `recusado`, por disciplina, com o motivo e as ações (resolver conflito, corrigir, descartar). Descartar pede confirmação.
- **Indicador de fila:** quantos itens aguardam envio e a hora da última sincronização bem-sucedida.
- **Aviso de prazo:** itens pendentes perto de `toleranciaDias`.
- **"Atualizado em"**: `geradoEm` do pacote em toda tela com dados calculados pelo servidor (situação, percentual, pontos distribuídos).
- **Disciplina bloqueada:** `bloqueio.mensagem` e `orientacaoReabertura`, sem botões de lançamento.

## 11. Roteiro de testes manuais contra o HML

Use os comandos de [API_APP_V1_PROFESSOR.md §9](API_APP_V1_PROFESSOR.md#9-testar-com-curl) com **placeholders** (`<host>`, `<token>`, `<cpf-do-professor-de-teste>`…; nunca valores reais em ticket, chat ou histórico compartilhado), um **professor de teste** e uma **disciplina de teste** (as gravações são reais). Marque cada item:

1. [ ] Login do professor de teste; `GET professor/disciplinas` lista só as disciplinas dele; `totalAlunos` bate com `alunos` do pacote.
2. [ ] Pacote com janela padrão; com `aulasDe`+`aulasAte` válidos; com janela de mais de 120 dias → `400 REQUISICAO_INVALIDA`.
3. [ ] Disciplina de outro professor e id inexistente → **o mesmo** `404 NAO_ENCONTRADO`.
4. [ ] `sync` com chamada completa (todos os elegíveis) → `aceito`; o mesmo lote de novo → `ja_aplicado` nas três operações (chamada, conteúdo, nota).
5. [ ] Chamada sem um elegível → `recusado` `CHAMADA_INCOMPLETA` com `faltantes`; nada gravado.
6. [ ] Chamada com `"fj"` novo → `FALTA_JUSTIFICADA_NAO_PERMITIDA` com `itens`.
7. [ ] Conflito: altere a chamada (ou a nota) pelo site depois do download e envie pelo app com a base antiga → `conflito` com `atual`; "manter o meu" (operação nova com `base` = `atual`) → `aceito`.
8. [ ] Nota `24.5` → item `NOTA_NAO_INTEIRA`; nota acima do valor → `NOTA_FORA_DA_FAIXA` com `detalhes.valor`; nota válida para outro aluno no mesmo item → `parcial`.
9. [ ] `operationId` repetido no lote → `400` inteiro; `operationId: "abc"` → só aquela operação `REQUISICAO_INVALIDA`.
10. [ ] Captura com `servidorEm` e `aparelhoEm` de 8 dias atrás (`fonte: "aparelho"`) → `TOLERANCIA_EXCEDIDA` com `horaEfetiva`, `recebidoEm`, `toleranciaDias`; `fonte: "outra"` → `RELOGIO_INVALIDO`.
11. [ ] Lote com chamada de um mês e chamada do mês anterior, enviados fora de ordem → o servidor processa a mais antiga primeiro; resultados na ordem do lote.
12. [ ] Mais de 30 `sync` em um minuto → `429` em texto puro; o app espera e retoma.
13. [ ] Aula avulsa antes de gerar o período → `400 AULAS_DO_PERIODO_INCOMPLETAS`; depois de gerar → `201`; a mesma data de novo → `400 AULA_DUPLICADA`; cancelar sem frequência → `204`; cancelar de novo → `400 AULA_CANCELADA`.
14. [ ] Criar avaliação → `201 {avaliacao, pontosDistribuidos}`; editar com a versão → `200`; repetir o mesmo `PUT` → `409 CONFLITO_VERSAO`; excluir com notas sem confirmar → `409 AVALIACAO_TEM_NOTAS`; com `confirmarExclusaoDeNotas=true` → `204`.
15. [ ] Disciplina com pauta congelada (se houver uma de teste): `bloqueio` no pacote, `podeLancar:false`, e o `sync` volta `PAUTA_OFICIAL_CONGELADA`.
16. [ ] Token de aluno em `professor/**` → `403 PERFIL_NAO_DISPONIVEL_NO_APP`; sem bearer → `401 NAO_AUTENTICADO`.
17. [ ] Logout; apague as variáveis e os arquivos temporários (`pacote.json`, `sync.json`).
