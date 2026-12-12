import 'package:material_ui/material_ui.dart';

/// Páginas provisórias das rotas das Tasks 10-16. Cada tarefa troca o
/// placeholder pela página real em `router.dart` e remove o seu daqui.
///
/// As quatro abas do aluno ([comAppBar] falso) são só corpo: o `AppBar` é da
/// `AlunoShell`. As páginas reais dessas abas também não devem ter `AppBar`.
class PlaceholderPage extends StatelessWidget {
  const PlaceholderPage(this.titulo, {super.key, this.comAppBar = true});

  final String titulo;
  final bool comAppBar;

  @override
  Widget build(BuildContext context) {
    final corpo = Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(titulo, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('Em construção'),
        ],
      ),
    );
    if (!comAppBar) return corpo;
    return Scaffold(
      appBar: AppBar(title: Text(titulo)),
      body: corpo,
    );
  }
}
