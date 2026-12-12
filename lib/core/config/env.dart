/// Configuração de build. A URL da API vem de
/// `--dart-define=API_BASE_URL=...` (sem barra final).
class Env {
  const Env._();

  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://segepes.com.br/api/app/v1',
  );
}
