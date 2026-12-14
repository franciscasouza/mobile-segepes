import 'package:material_ui/material_ui.dart';

import '../../core/format/formatters.dart';
import '../../core/ui/componentes.dart';
import '../../data/models/professor.dart';
import 'textos_professor.dart';

/// Caminhos das telas do professor.
String caminhoDisciplina(int id) => '/professor/disciplinas/$id';
String caminhoAula(int disciplinaId, int aulaId) =>
    '/professor/disciplinas/$disciplinaId/aulas/$aulaId';
String caminhoAvaliacao(int disciplinaId, int avaliacaoId) =>
    '/professor/disciplinas/$disciplinaId/avaliacoes/$avaliacaoId';

/// "Atualizado em …" com o `geradoEm` do servidor (contrato §1).
class AtualizadoEm extends StatelessWidget {
  const AtualizadoEm(this.geradoEm, {super.key});

  final DateTime geradoEm;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Text(
        'Atualizado em ${formatarDataHora(geradoEm)}',
        style: tema.textTheme.bodySmall?.copyWith(
          color: tema.colorScheme.outline,
        ),
      ),
    );
  }
}

/// Faixa de aviso (bloqueio, pendência), no tom indicado.
class Aviso extends StatelessWidget {
  const Aviso({
    super.key,
    required this.icone,
    required this.titulo,
    this.texto,
    this.tom = Tom.aviso,
  });

  final IconData icone;
  final String titulo;
  final String? texto;
  final Tom tom;

  @override
  Widget build(BuildContext context) {
    final c = coresDoTom(context, tom);
    final extra = texto?.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.fundo,
          borderRadius: const BorderRadius.all(Radius.circular(14)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icone, color: c.texto, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: TextStyle(
                        color: c.texto,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (extra.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(extra, style: TextStyle(color: c.texto)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Aviso do bloqueio da disciplina: a mensagem e a orientação do servidor.
class AvisoBloqueio extends StatelessWidget {
  const AvisoBloqueio(this.bloqueio, {super.key});

  final Bloqueio bloqueio;

  @override
  Widget build(BuildContext context) => Aviso(
    icone: Icons.lock_outline,
    tom: Tom.erro,
    titulo: bloqueio.mensagem.trim().isEmpty
        ? textoDoMotivo(bloqueio.codigo)
        : bloqueio.mensagem,
    texto: bloqueio.orientacaoReabertura,
  );
}

/// Slot da chamada como uma pílula (P, F, FJ, —).
class PilulaSlot extends StatelessWidget {
  const PilulaSlot(this.slot, {super.key});

  final Slot slot;

  @override
  Widget build(BuildContext context) {
    final (texto, tom, rotulo) = switch (slot) {
      Slot.presente => ('P', Tom.sucesso, 'Presente'),
      Slot.falta => ('F', Tom.erro, 'Falta'),
      Slot.faltaJustificada => ('FJ', Tom.aviso, 'Falta justificada'),
      Slot.vazio => ('—', Tom.neutro, 'Sem registro'),
    };
    final c = coresDoTom(context, tom);
    return Semantics(
      label: rotulo,
      excludeSemantics: true,
      child: Container(
        width: 36,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.fundo,
          borderRadius: const BorderRadius.all(Radius.circular(8)),
        ),
        child: Text(
          texto,
          style: TextStyle(color: c.texto, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// Iniciais para o avatar (até duas letras).
String iniciais(String nome) {
  final partes = nome
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (partes.isEmpty) return '?';
  final primeira = partes.first[0];
  final ultima = partes.length > 1 ? partes.last[0] : '';
  return (primeira + ultima).toUpperCase();
}

/// Avatar redondo com as iniciais do aluno.
class AvatarAluno extends StatelessWidget {
  const AvatarAluno(this.nome, {super.key, this.apagado = false});

  final String nome;
  final bool apagado;

  @override
  Widget build(BuildContext context) {
    final c = coresDoTom(context, apagado ? Tom.neutro : Tom.info);
    return CircleAvatar(
      radius: 18,
      backgroundColor: c.fundo,
      foregroundColor: c.texto,
      child: ExcludeSemantics(
        child: Text(
          iniciais(nome),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
