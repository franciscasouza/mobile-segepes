import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../app_providers.dart';
import '../../core/errors/app_exception.dart';
import '../../data/models/dispositivo.dart';
import '../../data/models/sessao.dart';
import '../aluno/boletim/boletim_providers.dart';
import '../aluno/solicitacoes/solicitacoes_page.dart' show comoAppException;

// Sem repetição automática do Riverpod: quem decide repetir é o usuário
// ("Tentar novamente"), e só em erro transitório.
Duration? _semRepeticao(int tentativa, Object erro) => null;

/// Identidade da sessão atual; sem sessão (saindo, expirada) lança
/// `sessaoInvalida` (silenciosa na tela) em vez de chamar a API sem token: um
/// `401` a mais poderia sobrescrever o aviso do login.
String _identidadeViva(Ref ref) {
  final identidade = ref.watch(identidadeSessaoProvider);
  if (!identidade.startsWith('aluno:')) {
    throw const AppException(code: AppErrorCode.sessaoInvalida, message: '');
  }
  return identidade;
}

/// Versão do app para o rodapé (sem dado pessoal). Os testes sobrescrevem:
/// nunca chamam o canal da plataforma.
final versaoAppProvider = FutureProvider<String>(
  (ref) async => (await PackageInfo.fromPlatform()).version,
);

/// Dados da pessoa e contextos, direto do servidor (`Autenticado.me` pode
/// estar `null`). Reconstruído quando a identidade da sessão muda: o usuário
/// B nunca vê o dado do A.
final meProvider = FutureProvider.autoDispose<MeApp>((ref) {
  _identidadeViva(ref);
  return ref.watch(meApiProvider).me();
}, retry: _semRepeticao);

/// Dispositivos ativos do usuário (a marca "este aparelho" vem do servidor).
final dispositivosProvider = FutureProvider.autoDispose<List<Dispositivo>>((
  ref,
) {
  _identidadeViva(ref);
  return ref.watch(notificacoesRepositoryProvider).dispositivos();
}, retry: _semRepeticao);

/// Preferências carregadas e os tipos com uma gravação em andamento.
class PreferenciasEstado {
  const PreferenciasEstado({required this.itens, this.salvando = const {}});

  /// Na ordem em que o servidor devolveu.
  final List<PreferenciaPush> itens;

  /// Tipos com `PUT` em andamento (o interruptor fica desabilitado).
  final Set<String> salvando;

  PreferenciasEstado copiar({
    List<PreferenciaPush>? itens,
    Set<String>? salvando,
  }) => PreferenciasEstado(
    itens: itens ?? this.itens,
    salvando: salvando ?? this.salvando,
  );
}

List<PreferenciaPush> _comAtivo(
  List<PreferenciaPush> itens,
  String tipo,
  bool ativo,
) => List.unmodifiable([
  for (final p in itens)
    if (p.tipo == tipo) PreferenciaPush(tipo: tipo, ativo: ativo) else p,
]);

/// Preferências de push com atualização otimista: o interruptor muda na hora
/// e volta ao valor anterior se o servidor recusar. Um tipo só tem uma
/// gravação por vez, então a volta nunca desfaz uma mudança mais nova do
/// mesmo tipo; uma recarga (nova "geração") descarta respostas antigas.
///
/// [definir] lança `AppException`; quem chama decide como avisar.
class PreferenciasNotifier extends AsyncNotifier<PreferenciasEstado> {
  int _geracao = 0;

  @override
  Future<PreferenciasEstado> build() async {
    _geracao++;
    _identidadeViva(ref);
    final lista = await ref
        .watch(notificacoesRepositoryProvider)
        .preferencias();
    return PreferenciasEstado(itens: List.unmodifiable(lista));
  }

  PreferenciasEstado? get _atual =>
      state.isLoading || state.hasError ? null : state.value;

  bool _vale(int geracao) => ref.mounted && geracao == _geracao;

  Future<void> definir(String tipo, bool ativo) async {
    final atual = _atual;
    if (atual == null || atual.salvando.contains(tipo)) return;
    final anterior = atual.itens.where((p) => p.tipo == tipo).firstOrNull;
    if (anterior == null || anterior.ativo == ativo) return;
    final geracao = _geracao;
    state = AsyncData(
      atual.copiar(
        itens: _comAtivo(atual.itens, tipo, ativo),
        salvando: {...atual.salvando, tipo},
      ),
    );
    try {
      await ref
          .read(notificacoesRepositoryProvider)
          .definirPreferencia(tipo, ativo);
    } on Object catch (e) {
      if (_vale(geracao)) {
        final agora = _atual;
        if (agora != null) {
          state = AsyncData(
            agora.copiar(
              itens: _comAtivo(agora.itens, tipo, anterior.ativo),
              salvando: {...agora.salvando}..remove(tipo),
            ),
          );
        }
      }
      throw comoAppException(e);
    }
    if (!_vale(geracao)) return;
    final agora = _atual;
    if (agora == null) return;
    state = AsyncData(
      agora.copiar(salvando: {...agora.salvando}..remove(tipo)),
    );
  }
}

final preferenciasProvider =
    AsyncNotifierProvider.autoDispose<PreferenciasNotifier, PreferenciasEstado>(
      PreferenciasNotifier.new,
      retry: _semRepeticao,
    );
