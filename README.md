# mobile-segepes

Aplicativo Flutter do SEGEPES (alunos e professores dos CEETs).

- **Estado:** perfil **Aluno** completo (login, boletim, frequência, horário, conteúdos, carteirinha, solicitações, notificações). O perfil **Professor** tem a leitura offline (disciplinas, diário, resultados) e o lançamento de chamada, conteúdo e notas pela fila offline, com envio em lotes, conflitos e pendências (etapas 1 e 2 da fase 3). Aulas e avaliações (criar, editar, cancelar), que são só online, são a etapa 3.
- **Backend:** API `/api/app/v1` do SEGEPES.Web (repositório do site). O contrato está em [docs/API_APP_V1.md](docs/API_APP_V1.md) (aluno) e [docs/API_APP_V1_PROFESSOR.md](docs/API_APP_V1_PROFESSOR.md) (professor, com as instruções da fila offline em [docs/API_APP_V1_PROFESSOR_APP.md](docs/API_APP_V1_PROFESSOR_APP.md)), cópias de referência. A fonte de verdade fica no repositório do backend.
- **Guia completo** (ambiente, build, push, segurança e checklist no aparelho): [docs/APP_FLUTTER.md](docs/APP_FLUTTER.md).

## Começando

Flutter na versão do arquivo [`.flutter-version`](.flutter-version) (hoje 3.50.3 / Dart 3.14.3, canal estável). Para compilar release no Android, use JDK 21.

```
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=API_BASE_URL=https://<host>/api/app/v1
```

`API_BASE_URL` é obrigatório e aponta para o servidor onde a API do app está implantada. Para não repetir, crie `.dart_defines.json` (ignorado pelo git) e use `--dart-define-from-file`.

## Regras do projeto

- Nunca commitar segredos: chaves de assinatura, `key.properties`, `google-services.json`, `GoogleService-Info.plist`, CPFs, senhas ou tokens reais.
- Toda a interface importa `package:material_ui/material_ui.dart`, nunca `package:flutter/material.dart`.
- O app não calcula nota, média, situação nem frequência: exibe o que o servidor devolve.
- Teste em aparelho com um aluno de teste. Credenciais são digitadas na hora, nunca guardadas aqui.
