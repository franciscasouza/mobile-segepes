import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/format/formatters.dart';
import '../../../core/ui/componentes.dart';
import '../../../core/ui/logo_segepes.dart';
import '../../../data/models/aluno_carteirinha.dart';
import '../../shell/router.dart' show rotaBoletim;
import '../loaded_async_view.dart';
import 'carteirinha_providers.dart';

const _semValor = '—';
const _mensagemSemMatriculaAtiva =
    'Você não possui matrícula ativa para emitir a carteirinha.';

const _tamanhoDoQr = 272.0;
const _margemDoQr = 24.0;
const _tamanhoDaFoto = 96.0;

/// Iniciais para o avatar: primeira letra da primeira e da última palavra,
/// em maiúscula. Uma palavra dá uma letra; nome vazio dá "?".
String iniciaisDoNome(String nome) {
  final palavras = nome.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  if (palavras.isEmpty) return '?';
  // Por ponto de código (`runes`), para não partir um caractere fora do plano
  // básico ao meio.
  String letra(String p) => String.fromCharCode(p.runes.first).toUpperCase();
  final primeira = letra(palavras.first);
  return palavras.length == 1 ? primeira : primeira + letra(palavras.last);
}

/// Carteirinha estudantil do aluno: foto (ou iniciais), dados e o QR de
/// validação. Tela cheia (fora da casca das abas): tem `AppBar` e botão de
/// voltar, e o corpo rola em telas pequenas.
///
/// A rota do servidor pode EMITIR a carteirinha: esta tela é a ÚNICA que lê
/// [carteirinhaProvider] (`autoDispose`), então ela só é chamada com a tela
/// aberta.
class CarteirinhaPage extends ConsumerWidget {
  const CarteirinhaPage({super.key});

  /// Volta para a tela anterior; em link direto vai ao boletim.
  void _voltar(BuildContext context) {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go(rotaBoletim);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final carteirinha = ref.watch(carteirinhaProvider);
    // Observada na tela inteira (não só no cabeçalho) para a foto ser pedida
    // UMA vez por abertura, mesmo que a carteirinha recarregue por baixo.
    final foto = ref.watch(fotoProvider);

    void recarregar() => ref.invalidate(carteirinhaProvider);

    final erro = carteirinha.error;
    final semMatricula =
        erro is AppException && erro.code == AppErrorCode.naoEncontrado;

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => _voltar(context)),
        title: const Text('Carteirinha'),
      ),
      body: semMatricula
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  _mensagemSemMatriculaAtiva,
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : LoadedAsyncView(
              valor: carteirinha,
              aoTentarDeNovo: recarregar,
              construir: (dados, _) => RefreshIndicator(
                onRefresh: () async {
                  recarregar();
                  try {
                    await ref.read(carteirinhaProvider.future);
                  } on Object {
                    // O erro aparece na própria tela.
                  }
                },
                child: _Corpo(
                  dados,
                  foto: foto.value,
                  agora: ref.watch(agoraProvider)(),
                ),
              ),
            ),
    );
  }
}

class _Corpo extends StatelessWidget {
  const _Corpo(this.dados, {required this.foto, required this.agora});

  final Carteirinha dados;
  final Uint8List? foto;
  final DateTime agora;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final emitidaEm = dados.emitidaEm;
    final expiraEm = dados.expiraEm;
    // A validade de verdade é decidida pelo servidor ao validar; aqui só
    // avisamos, e o QR continua na tela.
    final vencida = expiraEm != null && expiraEm.isBefore(agora);
    return SingleChildScrollView(
      // Permite puxar para atualizar mesmo quando tudo cabe na tela.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Cartao(
            margem: EdgeInsets.zero,
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _FaixaDaMarca(
                  dados.nomeInstituicao.trim().isEmpty
                      ? _semValor
                      : dados.nomeInstituicao,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                  child: Column(
                    children: [
                      _Foto(foto: foto, nome: dados.nome),
                      const SizedBox(height: 12),
                      Text(
                        dados.nome,
                        textAlign: TextAlign.center,
                        style: tema.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 16),
                      QrDeValidacao(dados.urlValidacao),
                      const SizedBox(height: 6),
                      Text(
                        'Apresente na portaria para validar',
                        textAlign: TextAlign.center,
                        style: tema.textTheme.bodySmall?.copyWith(
                          color: tema.colorScheme.outline,
                        ),
                      ),
                      if (vencida) ...[
                        const SizedBox(height: 12),
                        const _AvisoVencida(),
                      ],
                      const SizedBox(height: 12),
                      const Divider(height: 1),
                      const SizedBox(height: 8),
                      _Linha('Matrícula', _ouTraco(dados.matricula)),
                      _Linha('Curso', _ouTraco(dados.curso)),
                      _Linha('Turma', _ouTraco(dados.turma)),
                      if (emitidaEm != null)
                        _Linha('Emitida em', formatarDataHora(emitidaEm)),
                      if (expiraEm != null)
                        _Linha('Válida até', formatarDataHora(expiraEm)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Topo da carteirinha: o degradê da marca, o selo, o nome e a instituição.
class _FaixaDaMarca extends StatelessWidget {
  const _FaixaDaMarca(this.instituicao);

  final String instituicao;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(gradient: CoresMarca.degrade),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          const SeloSegepes(tamanho: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'SEGEPES',
                  style: TextStyle(
                    color: Color(0xFFFFFFFF),
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
                Text(
                  instituicao,
                  style: const TextStyle(
                    color: Color(0xEBFFFFFF),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

String _ouTraco(String v) => v.trim().isEmpty ? _semValor : v;

/// QR de validação: branco com módulos pretos e margem (zona de silêncio)
/// em branco, para leitura mesmo no tema escuro. O texto codificado é
/// EXATAMENTE [data] (sem `trim` nem recodificação).
@visibleForTesting
class QrDeValidacao extends StatelessWidget {
  const QrDeValidacao(this.data, {super.key});

  final String data;

  @override
  Widget build(BuildContext context) => QrImageView(
    data: data,
    size: _tamanhoDoQr,
    padding: const EdgeInsets.all(_margemDoQr),
    backgroundColor: const Color(0xFFFFFFFF),
    eyeStyle: const QrEyeStyle(
      eyeShape: QrEyeShape.square,
      color: Color(0xFF000000),
    ),
    dataModuleStyle: const QrDataModuleStyle(
      dataModuleShape: QrDataModuleShape.square,
      color: Color(0xFF000000),
    ),
    semanticsLabel: 'QR code de validação da carteirinha',
  );
}

class _AvisoVencida extends StatelessWidget {
  const _AvisoVencida();

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cores.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.warning_amber, size: 20, color: cores.onErrorContainer),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              'Carteirinha vencida',
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: cores.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

class _Linha extends StatelessWidget {
  const _Linha(this.rotulo, this.valor);

  final String rotulo;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          Text(
            rotulo,
            style: tema.textTheme.labelMedium?.copyWith(
              color: tema.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            valor,
            textAlign: TextAlign.center,
            style: tema.textTheme.bodyLarge,
          ),
        ],
      ),
    );
  }
}

/// Foto do aluno ou, sem foto (falha, vazia, corrompida ou ainda a caminho),
/// o avatar com as iniciais. A foto fica só em memória.
class _Foto extends StatelessWidget {
  const _Foto({required this.foto, required this.nome});

  final Uint8List? foto;
  final String nome;

  @override
  Widget build(BuildContext context) {
    final avatar = _Avatar(nome);
    final bytes = foto;
    if (bytes == null || bytes.isEmpty) return avatar;
    return ClipOval(
      child: Image.memory(
        bytes,
        width: _tamanhoDaFoto,
        height: _tamanhoDaFoto,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => avatar,
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.nome);

  final String nome;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return CircleAvatar(
      radius: _tamanhoDaFoto / 2,
      backgroundColor: tema.colorScheme.primaryContainer,
      child: ExcludeSemantics(
        child: Text(
          iniciaisDoNome(nome),
          style: tema.textTheme.headlineMedium?.copyWith(
            color: tema.colorScheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}
