import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Quantidade de notificações não lidas (selo do sino). Provisório: devolve 0
/// até a Task 15, que troca a definição por uma leitura real sem mexer na
/// casca.
final notificacoesNaoLidasProvider = Provider<int>((ref) => 0);
