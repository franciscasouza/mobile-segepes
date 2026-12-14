/// Textos do app para os códigos do contrato do professor (§6). O app reage
/// ao código; a `mensagem` do servidor, quando houver, é exibida como veio.
String textoDoMotivo(String? codigo) => switch (codigo) {
  null || '' => '',
  'AULA_CANCELADA' => 'Aula cancelada.',
  'PERIODO_ENCERRADO' => 'Período letivo encerrado para lançamentos.',
  'FECHAMENTO_CONCLUIDO' => 'Fechamento da disciplina concluído.',
  'PAUTA_OFICIAL_CONGELADA' => 'Pauta oficial congelada.',
  'MODULO_NAO_PERMITE' => 'O módulo não permite lançamentos agora.',
  'SEM_PERMISSAO_DISCIPLINA' =>
    'Você não estava atribuído à disciplina nesta data.',
  'AULA_DATA_FUTURA' => 'A aula ainda não aconteceu.',
  'MES_ANTERIOR_PENDENTE' => 'Há mês anterior com chamada incompleta.',
  'AVALIACAO_RF_SISTEMICA' =>
    'Recuperação final gerada pelo sistema: lance pelo site.',
  final outro => outro,
};

/// Rótulo do status da aula (texto do servidor; desconhecido fica como veio).
String rotuloStatusAula(String status) => switch (status) {
  'Pendente' => 'Pendente',
  'Ministrada' => 'Ministrada',
  'NaoMinistrada' => 'Não ministrada',
  'Cancelada' => 'Cancelada',
  'DirecionadaAOutroFim' => 'Direcionada a outro fim',
  final outro => outro,
};

/// Rótulo da origem da aula.
String rotuloOrigemAula(String origem) => switch (origem) {
  'Regular' => 'Regular',
  'Reposicao' => 'Reposição',
  'Complementacao' => 'Complementação',
  final outro => outro,
};

const _meses = [
  'janeiro',
  'fevereiro',
  'março',
  'abril',
  'maio',
  'junho',
  'julho',
  'agosto',
  'setembro',
  'outubro',
  'novembro',
  'dezembro',
];

/// "novembro de 2026".
String nomeDoMes(int mes, int ano) =>
    mes >= 1 && mes <= 12 ? '${_meses[mes - 1]} de $ano' : '$mes/$ano';
