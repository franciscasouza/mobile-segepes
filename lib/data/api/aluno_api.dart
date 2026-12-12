import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../models/solicitacao.dart';
import 'api_chamada.dart';
import 'dio_factory.dart';

/// Rotas `aluno/**`. As leituras que passam pelo cache devolvem o `data` JSON
/// cru (quem converte é o repositório, dentro de `cachedFetch`); as demais já
/// devolvem o modelo.
///
/// `alunoTurmaId` só entra na query quando não é nulo.
class AlunoApi {
  AlunoApi(Dio dio) : _c = ApiChamada(dio);

  final ApiChamada _c;

  static Map<String, Object?>? _turma(int? alunoTurmaId) =>
      alunoTurmaId == null ? null : {'alunoTurmaId': alunoTurmaId};

  Future<Object?> turmas() => _c.dados('GET', 'aluno/turmas');

  Future<Object?> boletim({int? alunoTurmaId}) =>
      _c.dados('GET', 'aluno/boletim', query: _turma(alunoTurmaId));

  Future<Object?> frequencia({int? alunoTurmaId}) =>
      _c.dados('GET', 'aluno/frequencia', query: _turma(alunoTurmaId));

  Future<Object?> horario({int? alunoTurmaId}) =>
      _c.dados('GET', 'aluno/horario', query: _turma(alunoTurmaId));

  Future<Object?> conteudos(int alunoDisciplinaId, {int? alunoTurmaId}) =>
      _c.dados(
        'GET',
        'aluno/disciplinas/$alunoDisciplinaId/conteudos',
        query: _turma(alunoTurmaId),
      );

  /// ATENÇÃO: a rota pode EMITIR a carteirinha (escreve no servidor). Só a
  /// tela da carteirinha chama isto.
  Future<Object?> carteirinha({int? alunoTurmaId}) =>
      _c.dados('GET', 'aluno/carteirinha', query: _turma(alunoTurmaId));

  Future<Uint8List> foto() => _c.bytes('aluno/foto');

  Future<List<TipoDocumento>> tiposDocumento() async => lerLista(
    await _c.dados('GET', 'aluno/solicitacoes/tipos'),
    TipoDocumento.fromJson,
  );

  Future<List<SolicitacaoResumo>> solicitacoes() async => lerLista(
    await _c.dados('GET', 'aluno/solicitacoes'),
    SolicitacaoResumo.fromJson,
  );

  Future<SolicitacaoResumo> criarSolicitacao(NovaSolicitacao n) async =>
      lerObjeto(
        await _c.dados('POST', 'aluno/solicitacoes', corpo: n.toJson()),
        SolicitacaoResumo.fromJson,
      );

  Future<SolicitacaoDetalhe> solicitacao(int id) async => lerObjeto(
    await _c.dados('GET', 'aluno/solicitacoes/$id'),
    SolicitacaoDetalhe.fromJson,
  );

  Future<void> enviarMensagem(int id, String texto) => _c.vazio(
    'POST',
    'aluno/solicitacoes/$id/mensagens',
    corpo: <String, Object?>{'mensagem': texto},
  );

  Future<void> cancelarSolicitacao(int id) =>
      _c.vazio('POST', 'aluno/solicitacoes/$id/cancelar');

  /// Só devolve bytes que começam com `%PDF-`: um `200` em HTML (portal
  /// cativo, proxy) é resposta inválida e não pode ser gravado como PDF.
  Future<Uint8List> arquivo(int id) async {
    final bytes = await _c.bytes('aluno/solicitacoes/$id/arquivo');
    if (!_ehPdf(bytes)) throw respostaInvalida();
    return bytes;
  }

  static const _magicPdf = <int>[0x25, 0x50, 0x44, 0x46, 0x2d]; // %PDF-

  static bool _ehPdf(Uint8List b) {
    if (b.length < _magicPdf.length) return false;
    for (var i = 0; i < _magicPdf.length; i++) {
      if (b[i] != _magicPdf[i]) return false;
    }
    return true;
  }
}
