// ignore_for_file: prefer_initializing_formals
import 'dart:io';
import 'dart:typed_data';

import '../api/aluno_api.dart';
import '../api/api_chamada.dart';
import '../cache/cache_store.dart';
import '../cache/cached_fetch.dart';
import '../models/aluno_boletim.dart';
import '../models/aluno_carteirinha.dart';
import '../models/aluno_conteudo.dart';
import '../models/aluno_frequencia.dart';
import '../models/aluno_horario.dart';
import '../models/aluno_turma.dart';
import '../models/solicitacao.dart';
import 'solicitacao_arquivo_store.dart';

/// Leituras do aluno (com cache criptografado) e solicitações (sem cache).
///
/// Lança sempre `AppException`. O dado antigo só sai do cache para
/// offline/5xx/manutenção (ver `cachedFetch`); a carteirinha só é buscada pelo
/// método [carteirinha], que a tela da carteirinha chama (a rota pode emitir).
class AlunoRepository {
  AlunoRepository({
    required AlunoApi api,
    required CacheStore cache,
    required SolicitacaoArquivoStore arquivos,
    DateTime Function() agora = DateTime.now,
  }) : _api = api,
       _cache = cache,
       _arquivos = arquivos,
       _agora = agora;

  final AlunoApi _api;
  final CacheStore _cache;
  final SolicitacaoArquivoStore _arquivos;
  final DateTime Function() _agora;

  static String _sufixo(int? alunoTurmaId) =>
      alunoTurmaId?.toString() ?? 'default';

  Future<Loaded<T>> _lido<T>(
    String chave,
    Future<Object?> Function() buscar,
    T Function(Object? json) ler,
  ) => cachedFetch<T>(
    cache: _cache,
    key: chave,
    fetch: buscar,
    // Também lê entradas do cache: ali, qualquer erro conta como ausente.
    parse: (json) => lerJson(json, ler),
    agora: _agora,
  );

  Future<Loaded<List<TurmaAluno>>> turmas() => _lido(
    'aluno:turmas',
    _api.turmas,
    (j) => lerLista(j, TurmaAluno.fromJson),
  );

  Future<Loaded<Boletim>> boletim({int? alunoTurmaId}) => _lido(
    'aluno:boletim:${_sufixo(alunoTurmaId)}',
    () => _api.boletim(alunoTurmaId: alunoTurmaId),
    (j) => lerObjeto(j, Boletim.fromJson),
  );

  Future<Loaded<Frequencia>> frequencia({int? alunoTurmaId}) => _lido(
    'aluno:frequencia:${_sufixo(alunoTurmaId)}',
    () => _api.frequencia(alunoTurmaId: alunoTurmaId),
    (j) => lerObjeto(j, Frequencia.fromJson),
  );

  Future<Loaded<List<HorarioItem>>> horario({int? alunoTurmaId}) => _lido(
    'aluno:horario:${_sufixo(alunoTurmaId)}',
    () => _api.horario(alunoTurmaId: alunoTurmaId),
    (j) => lerLista(j, HorarioItem.fromJson),
  );

  Future<Loaded<List<ConteudoAula>>> conteudos(
    int alunoDisciplinaId, {
    int? alunoTurmaId,
  }) => _lido(
    'aluno:conteudos:$alunoDisciplinaId:${_sufixo(alunoTurmaId)}',
    () => _api.conteudos(alunoDisciplinaId, alunoTurmaId: alunoTurmaId),
    (j) => lerLista(j, ConteudoAula.fromJson),
  );

  /// Só a tela da carteirinha chama: a rota pode EMITIR a carteirinha.
  Future<Loaded<Carteirinha>> carteirinha({int? alunoTurmaId}) => _lido(
    'aluno:carteirinha:${_sufixo(alunoTurmaId)}',
    () => _api.carteirinha(alunoTurmaId: alunoTurmaId),
    (j) => lerObjeto(j, Carteirinha.fromJson),
  );

  /// Bytes em memória; sem cache de dados.
  Future<Uint8List> foto() => _api.foto();

  Future<List<TipoDocumento>> tiposDocumento() => _api.tiposDocumento();

  Future<List<SolicitacaoResumo>> solicitacoes() => _api.solicitacoes();

  Future<SolicitacaoResumo> criarSolicitacao(NovaSolicitacao n) =>
      _api.criarSolicitacao(n);

  Future<SolicitacaoDetalhe> solicitacao(int id) => _api.solicitacao(id);

  Future<void> enviarMensagem(int id, String texto) =>
      _api.enviarMensagem(id, texto);

  Future<void> cancelarSolicitacao(int id) => _api.cancelarSolicitacao(id);

  /// Baixa o PDF final e o grava no armazenamento temporário privado.
  ///
  /// Se um `limpar()` do armazenamento (logout, troca de contexto) acontecer
  /// enquanto o download está em andamento, nada é gravado e lança
  /// `AppException` `sessaoInvalida`. Sempre baixa de novo (o PDF pode ter sido
  /// substituído no servidor).
  Future<File> baixarArquivo(int id) async {
    final geracao = _arquivos.geracao;
    final bytes = await _api.arquivo(id);
    return _arquivos.salvar(id, bytes, geracaoEsperada: geracao);
  }
}
