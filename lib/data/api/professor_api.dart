import 'package:dio/dio.dart';

import 'api_chamada.dart';

/// Rotas de leitura `professor/**` (contrato docs/API_APP_V1_PROFESSOR.md
/// §3). Devolvem o `data` JSON cru: quem converte é o repositório, dentro do
/// cache (`cachedFetch`).
class ProfessorApi {
  ProfessorApi(Dio dio) : _c = ApiChamada(dio);

  final ApiChamada _c;

  Future<Object?> disciplinas() => _c.dados('GET', 'professor/disciplinas');

  /// Janela padrão do servidor (hoje − 30 a hoje + 14). Para outra janela,
  /// os dois limites vão juntos (só um deles pode dar `400`).
  Future<Object?> pacote(int disciplinaId, {DateTime? de, DateTime? ate}) {
    assert((de == null) == (ate == null), 'aulasDe e aulasAte vão juntos');
    return _c.dados(
      'GET',
      'professor/disciplinas/$disciplinaId/pacote',
      query: de == null || ate == null
          ? null
          : {'aulasDe': _dataCivil(de), 'aulasAte': _dataCivil(ate)},
    );
  }

  Future<Object?> chamada(int aulaId) =>
      _c.dados('GET', 'professor/aulas/$aulaId/chamada');

  Future<Object?> notas(int avaliacaoId) =>
      _c.dados('GET', 'professor/avaliacoes/$avaliacaoId/notas');

  Future<Object?> resultados(int disciplinaId) =>
      _c.dados('GET', 'professor/disciplinas/$disciplinaId/resultados');

  static String _dataCivil(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
