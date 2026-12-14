// ignore_for_file: prefer_initializing_formals
import 'dart:convert';

import 'package:flutter/services.dart';

import '../cache/cache_store.dart';

/// Leitura do relógio monotônico do aparelho: milissegundos desde a
/// inicialização (não muda com a hora do usuário) e um identificador da
/// inicialização, para saber se o aparelho reiniciou.
typedef LeituraMonotonica = ({int monotonicoMs, String inicializacao});

/// Fonte do relógio monotônico. A da plataforma usa um canal nativo
/// (Android `SystemClock.elapsedRealtime`, iOS `CLOCK_MONOTONIC`).
abstract class LeitorMonotonico {
  Future<LeituraMonotonica?> ler();
}

class LeitorMonotonicoDaPlataforma implements LeitorMonotonico {
  const LeitorMonotonicoDaPlataforma();

  static const _canal = MethodChannel('br.com.segepes.app/relogio');

  @override
  Future<LeituraMonotonica?> ler() async {
    try {
      final m = await _canal.invokeMapMethod<String, Object?>('ler');
      final ms = (m?['monotonicoMs'] as num?)?.toInt();
      if (ms == null) return null;
      return (
        monotonicoMs: ms,
        inicializacao: m?['inicializacao'] as String? ?? '',
      );
    } on Object {
      // Sem o canal (testes, plataforma sem suporte): cai para o aparelho.
      return null;
    }
  }
}

/// Hora da captura, no formato do contrato (§4.2): `servidor+monotonico`
/// quando o relógio monotônico continua válido desde a última hora do
/// servidor; senão `aparelho`. `servidorEm` e `aparelhoEm` vão sempre.
class Capturado {
  const Capturado({
    required this.fonte,
    required this.servidorEm,
    required this.decorridoMs,
    required this.aparelhoEm,
  });

  factory Capturado.fromJson(Map<String, dynamic> j) => Capturado(
    fonte: j['fonte'] as String,
    servidorEm: DateTime.parse(j['servidorEm'] as String),
    decorridoMs: (j['decorridoMs'] as num?)?.toInt(),
    aparelhoEm: DateTime.parse(j['aparelhoEm'] as String),
  );

  static const fonteMonotonica = 'servidor+monotonico';
  static const fonteAparelho = 'aparelho';

  final String fonte;
  final DateTime servidorEm;
  final int? decorridoMs;
  final DateTime aparelhoEm;

  /// Estimativa da hora efetiva (só para o aviso de prazo; quem decide é o
  /// servidor).
  DateTime get horaEfetiva => fonte == fonteMonotonica && decorridoMs != null
      ? servidorEm.add(Duration(milliseconds: decorridoMs!))
      : aparelhoEm;

  Map<String, Object?> toJson() => {
    'fonte': fonte,
    'servidorEm': instanteComOffset(servidorEm),
    if (decorridoMs != null) 'decorridoMs': decorridoMs,
    'aparelhoEm': instanteComOffset(aparelhoEm),
  };
}

/// ISO-8601 com o deslocamento explícito (`+00:00` para UTC, `-03:00` para o
/// horário local), sem fração de segundo.
String instanteComOffset(DateTime d) {
  String dois(int n) => n.toString().padLeft(2, '0');
  final offset = d.isUtc ? Duration.zero : d.timeZoneOffset;
  final sinal = offset.isNegative ? '-' : '+';
  final abs = offset.abs();
  return '${d.year.toString().padLeft(4, '0')}-${dois(d.month)}-${dois(d.day)}'
      'T${dois(d.hour)}:${dois(d.minute)}:${dois(d.second)}'
      '$sinal${dois(abs.inHours)}:${dois(abs.inMinutes % 60)}';
}

const _chave = 'relogio:servidor';

/// Guarda a última hora do servidor (com a leitura monotônica daquele
/// momento) e monta o [Capturado] de cada lançamento (contrato §4.2 e guia
/// §7).
class RelogioCaptura {
  RelogioCaptura({
    required CacheStore armazenamento,
    LeitorMonotonico leitor = const LeitorMonotonicoDaPlataforma(),
    DateTime Function() agora = DateTime.now,
  }) : _store = armazenamento,
       _leitor = leitor,
       _agora = agora;

  final CacheStore _store;
  final LeitorMonotonico _leitor;
  final DateTime Function() _agora;

  /// Chamar com todo instante que o servidor devolver (`geradoEm` das
  /// leituras novas, `recebidoEm` do `sync`).
  Future<void> registrarHoraDoServidor(DateTime servidorEm) async {
    final leitura = await _leitor.ler();
    try {
      await _store.write(
        _chave,
        jsonEncode({
          'servidorEm': servidorEm.toUtc().toIso8601String(),
          'monotonicoMs': leitura?.monotonicoMs,
          'inicializacao': leitura?.inicializacao,
        }),
      );
    } on Object {
      // Sem gravar, a próxima captura cai para a fonte do aparelho.
    }
  }

  Future<Capturado> capturar() async {
    final aparelhoEm = _agora();
    final guardado = await _lerGuardado();
    final leitura = await _leitor.ler();
    if (guardado == null) {
      // Nunca falamos com o servidor neste aparelho: a única referência é o
      // relógio do aparelho (o servidor limita a hora a [servidorEm,
      // recebidoEm]).
      return Capturado(
        fonte: Capturado.fonteAparelho,
        servidorEm: aparelhoEm,
        decorridoMs: null,
        aparelhoEm: aparelhoEm,
      );
    }
    final monoGuardado = guardado.monotonicoMs;
    final mesmoBoot =
        leitura != null &&
        monoGuardado != null &&
        guardado.inicializacao == leitura.inicializacao &&
        leitura.monotonicoMs >= monoGuardado;
    if (mesmoBoot) {
      return Capturado(
        fonte: Capturado.fonteMonotonica,
        servidorEm: guardado.servidorEm,
        decorridoMs: leitura.monotonicoMs - monoGuardado,
        aparelhoEm: aparelhoEm,
      );
    }
    return Capturado(
      fonte: Capturado.fonteAparelho,
      servidorEm: guardado.servidorEm,
      decorridoMs: null,
      aparelhoEm: aparelhoEm,
    );
  }

  Future<({DateTime servidorEm, int? monotonicoMs, String? inicializacao})?>
  _lerGuardado() async {
    try {
      final e = await _store.read(_chave);
      if (e == null) return null;
      final j = jsonDecode(e.json) as Map<String, dynamic>;
      return (
        servidorEm: DateTime.parse(j['servidorEm'] as String),
        monotonicoMs: (j['monotonicoMs'] as num?)?.toInt(),
        inicializacao: j['inicializacao'] as String?,
      );
    } on Object {
      return null;
    }
  }
}
