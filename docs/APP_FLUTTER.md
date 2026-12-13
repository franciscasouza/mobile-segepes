# App Flutter do aluno — build, configuração e checklist de aparelho

Guia do aplicativo SEGEPES (repositório `mobile-segepes`), fase 2B: perfil **Aluno** completo; o perfil **Professor** só tem uma tela provisória (fase 3). Público: quem vai compilar, configurar o Firebase e testar o app em aparelho. Contrato da API: [API_APP_V1.md](API_APP_V1.md).

> Escrito a partir do repositório (`pubspec.yaml`, `.flutter-version`, `android/`, `ios/`, `lib/`). Em caso de divergência, o código vence.

Atalhos: [Avisos](#1-avisos-antes-de-começar) · [Pré-requisitos](#2-pré-requisitos) · [Rodar](#3-como-rodar) · [Estrutura](#4-estrutura-e-convenções) · [APK de teste](#5-gerar-um-apk-de-teste) · [Firebase/push](#6-firebase-e-push) · [**Build de loja**](#7-build-de-loja-assinatura-e-cadeia-de-suprimentos) · [**Android: backup**](#8-android-backup-e-transferência-de-aparelho) · [LGPD](#9-privacidade-e-lgpd) · [Fronteira de verificação](#10-o-que-é-verificado-onde) · [**Checklist de aparelho**](#11-checklist-de-fumaça-no-aparelho) · [Pendências](#12-pendências-de-publicação-e-pendências-conhecidas)

---

## 1. Avisos antes de começar

- **A URL padrão do app é a de produção** (valor em `lib/core/config/env.dart`; o guia da API tem o host). Sem `--dart-define=API_BASE_URL=https://<host>/api/app/v1`, o app fala com produção. Para testar, aponte explicitamente para o ambiente de homologação.
- **Nunca grave neste repositório, neste guia, em issue ou em chat** CPF, senha, token, nome de aluno ou host reais. Os exemplos usam marcadores: `https://<host>/api/app/v1`, CPF de exemplo `52998224725`, senha `senha-de-teste`. No teste, o usuário digita as credenciais de um **aluno de teste** no próprio aparelho; elas não são anotadas em lugar nenhum.
- **Nunca comite** `google-services.json`, `GoogleService-Info.plist`, `key.properties`, keystores (`*.jks`, `*.keystore`), `.dart_defines.json` nem arquivos `*.env`. Todos já estão no `.gitignore` do projeto (ver [6.1](#61-arquivos-de-configuração-ignorados-pelo-git) e [7.1](#71-assinatura-do-android)).
- O build de **release** hoje **não está pronto para loja**: assina com a chave de **debug** ([7.1](#71-assinatura-do-android)) e depende de download em tempo de build ([7.2](#72-cadeia-de-suprimentos-binário-do-sqlcipher)).

---

## 2. Pré-requisitos

| Item | Versão / observação |
|---|---|
| **Flutter** | Versão do arquivo `.flutter-version`: hoje **Flutter 3.50.3 / Dart 3.14.3** (canal estável). `pubspec.yaml` exige `sdk: ^3.14.3`. Use exatamente essa versão (ou a que o arquivo indicar quando for atualizado). |
| **Android** | Android Studio com Android SDK e um emulador ou aparelho com depuração USB. **JDK 17** (o projeto compila com Java/Kotlin 17; o JDK embutido no Android Studio serve). O repositório usa **Gradle 9.5.0**, **Android Gradle Plugin 9.3.1** e **Kotlin 2.4.20** (`android/gradle/wrapper/gradle-wrapper.properties`, `android/settings.gradle.kts`). `minSdk`/`targetSdk` seguem os padrões do Flutter 3.50 (minSdk 24). |
| **iOS** | Mac com **Xcode** atual, aparelho iOS real para push (o simulador não recebe push do FCM de forma confiável) e conta de desenvolvedor Apple. Alvo mínimo: **iOS 15.0**. O projeto não tem `Podfile` (os plugins entram por Swift Package Manager); se algum plugin exigir CocoaPods, o Flutter gera o `Podfile` no primeiro build e o CocoaPods precisa estar instalado. |
| **Rede** | Acesso a `github.com` em todo build limpo (ver [7.2](#72-cadeia-de-suprimentos-binário-do-sqlcipher)) e ao host da API. |
| **Git** | O Flutter SDK fica **fora** do repositório (cada máquina instala o seu). |

Confira o ambiente com `flutter doctor -v` (todos os itens de Android e/ou iOS devem estar verdes).

> **Gradle wrapper.** Num clone novo, `android/gradle/wrapper/gradle-wrapper.jar`, `android/gradlew`, `android/gradlew.bat` e `android/local.properties` **não existem**: todos são ignorados pelo `android/.gitignore` e **não são versionados** (isso é esperado, não é checkout quebrado). O único arquivo do wrapper no repositório é `android/gradle/wrapper/gradle-wrapper.properties`, que fixa o Gradle 9.5.0. O Flutter e o Android Studio recriam os demais ao compilar/abrir. Se o build do Android falhar logo no início por falta do wrapper, rode `flutter pub get` (gera `local.properties` com o caminho do SDK) e abra a pasta `android/` no Android Studio, ou regenere o wrapper na sua máquina.

---

## 3. Como rodar

A partir da raiz do repositório:

```bash
flutter pub get
flutter run --dart-define=API_BASE_URL=https://<host>/api/app/v1
```

- A URL **não leva barra final**. No emulador Android, `localhost` do computador é `10.0.2.2`. O app só aceita HTTPS (não há exceção de tráfego sem criptografia nos manifestos).
- Para não repetir a URL, crie `.dart_defines.json` (ignorado pelo git) com `{ "API_BASE_URL": "https://<host>/api/app/v1" }` e rode `flutter run --dart-define-from-file=.dart_defines.json`.
- **`build_runner` não é necessário para rodar nem para testar.** O código gerado do Drift (`lib/data/cache/app_database.g.dart`) **está versionado**. Só rode `dart run build_runner build --delete-conflicting-outputs` depois de alterar as tabelas do Drift em `app_database.dart`, e comite o `.g.dart` resultante. (Os DTOs são escritos à mão, sem geração de código.)
- Verificação local de qualquer alteração: `flutter analyze` (deve dar zero avisos) e `flutter test` (deve ficar verde).

---

## 4. Estrutura e convenções

```
mobile-segepes/
  pubspec.yaml, pubspec.lock (versionado), analysis_options.yaml, .flutter-version
  android/, ios/                 projetos nativos (applicationId / bundle id: br.com.segepes.app)
  lib/
    main.dart                    inicialização (Firebase opcional, ProviderScope)
    app.dart                     MaterialApp.router, tema, pt-BR
    core/config/env.dart         API_BASE_URL (--dart-define)
    core/errors/                 AppException e mapeamento de erros da API
    core/format/                 datas, números, CPF, rótulos ("—")
    core/ui/                     ErrorView, LoadingView, OfflineBadge
    data/models/                 modelos imutáveis com fromJson à mão
    data/storage/                armazenamento seguro, sessão, id da instalação
    data/cache/                  banco local criptografado (Drift + SQLCipher) e cache de leitura
    data/api/                    dio, interceptor de autenticação, clientes da API
    data/repositories/           repositórios do aluno, notificações, PDF de solicitação
    features/                    auth, shell (router), aluno/{boletim,frequencia,horario,conteudos,carteirinha,solicitacoes}, notificacoes, conta
    push/                        PushService (interface), FcmPushService, PushCoordinator
  test/                          espelha lib/; fixtures/ com JSON do guia da API; support/ com fakes
```

Convenções:

- **Estado:** `flutter_riverpod`; **navegação:** `go_router`; **HTTP:** `dio`. Dependências entram por providers e os testes usam repositórios falsos (`overrideWithValue`).
- **Importação do Material:** o app importa `package:material_ui/material_ui.dart` (o Flutter 3.50 marca `package:flutter/material.dart` como obsoleto). Mantenha esse padrão em arquivos novos.
- **Texto e idioma:** pt-BR único; datas formatadas a partir dos dados de `pt_BR` (`initializeDateFormatting` em `main.dart`).
- **O app não calcula nada:** exibe o que o servidor devolve (`notaTotal`, `situacao`, percentuais, totais). Valor nulo aparece como **"—"**, nunca `0`; `notaTotal` nunca é chamada de "média".
- **Origem do repositório:** este repositório foi separado da pasta `SEGEPES.Mobile/` do repositório do site, com o histórico preservado. As regras do `.gitignore` do site (`bin/`, `packages/`, `*.md`) e o `.dockerignore` dele não valem aqui.

---

## 5. Gerar um APK de teste

```bash
flutter build apk --dart-define=API_BASE_URL=https://<host>/api/app/v1
```

O arquivo sai em `build/app/outputs/flutter-apk/app-release.apk`. Instale com `adb install -r <arquivo>` ou copie para o aparelho.

> **Atenção:** esse APK de `release` é assinado com a chave de **debug**. Serve para teste interno; **não** serve para a loja nem para distribuição fora da equipe. Veja [7.1](#71-assinatura-do-android).

Para depurar com o aparelho conectado: `flutter run --dart-define=API_BASE_URL=...` (modo debug; o checklist de banco, item 13, usa um build de debug).

---

## 6. Firebase e push

O app usa **somente** `firebase_core` e `firebase_messaging` (nenhum outro serviço Firebase, nenhum analytics ou crash reporting). **Sem a configuração abaixo o app compila e roda normalmente, com push desativado** (`NoopPushService`; o log mostra só "push desativado").

### 6.1 Arquivos de configuração ignorados pelo git

| Plataforma | Caminho (a partir da raiz do repositório) | Ignorado em |
|---|---|---|
| Android | `android/app/google-services.json` | `.gitignore` do projeto |
| iOS | `ios/Runner/GoogleService-Info.plist` | `.gitignore` do projeto |

Confira sempre com `git check-ignore -v android/app/google-services.json ios/Runner/GoogleService-Info.plist` e, antes de qualquer commit, com `git status` (os arquivos **não** podem aparecer). O `.gitignore` **raiz** do repositório não os ignora; o do projeto sim.

### 6.2 Passo a passo

1. No console do Firebase, crie o projeto (ou use o existente).
2. Registre o app **Android** com o id `br.com.segepes.app` e baixe o `google-services.json` para `android/app/`.
3. Registre o app **iOS** com o bundle id `br.com.segepes.app` e baixe o `GoogleService-Info.plist`. Coloque em `ios/Runner/`. **Cuidado:** só copiar o arquivo não o inclui no app, mas "arrastar para o grupo Runner com *Add to targets: Runner*" grava uma referência ao arquivo no `project.pbxproj` (versionado, ver passo 5). Um clone **sem** o plist (ele é ignorado pelo git) passaria a falhar no Xcode com "Build input file cannot be found", contradizendo "sem os arquivos o app roda com push desativado". Não comite essa referência fixa. Caminho seguro **sugerido, a confirmar no Xcode da sua máquina (não foi testado aqui)**: não adicionar o plist como arquivo do projeto; em vez disso, criar no alvo Runner uma fase *Run Script* (depois de *Copy Bundle Resources*) que copia o arquivo só se ele existir, por exemplo `if [ -f "${PROJECT_DIR}/Runner/GoogleService-Info.plist" ]; then cp "${PROJECT_DIR}/Runner/GoogleService-Info.plist" "${BUILT_PRODUCTS_DIR}/${PRODUCT_NAME}.app/GoogleService-Info.plist"; fi`. Se o *User Script Sandboxing* do Xcode bloquear a cópia, desative-o só para esse alvo. Valide os dois cenários (com e sem o plist) antes de comitar o `project.pbxproj`.
4. **iOS — chave APNs:** na conta Apple Developer, crie uma chave de autenticação APNs (arquivo `.p8`) e **envie-a ao Firebase** (Configurações do projeto → Cloud Messaging → app iOS). Guarde o `.p8` fora do repositório.
5. **iOS — capacidades no Xcode** (alvo Runner → Signing & Capabilities): adicione **Push Notifications** e **Background Modes → Remote notifications**. Isso cria `ios/Runner/Runner.entitlements` e altera o `project.pbxproj`; comite essas duas mudanças (não contêm segredo), **mas antes confira no diff do `project.pbxproj` que não entrou nenhuma referência a `GoogleService-Info.plist`** (ver o aviso do passo 3); se entrou, remova-a e use a fase *Run Script* condicional. Hoje o projeto **não** tem entitlements: sem este passo o iOS não recebe push.
6. **Servidor:** o envio exige a credencial (service account) do Firebase no servidor (`FCM_CREDENTIALS_PATH`); veja as seções 5 e 6 do [API_APP_V1.md](API_APP_V1.md). O texto do push é genérico; o app busca o conteúdo na API.
7. Rode o app e faça o teste do [checklist](#11-checklist-de-fumaça-no-aparelho), itens 10 e 16 a 21.

### 6.3 Pontos que só o aparelho confirma

- **Android 13+ (`POST_NOTIFICATIONS`):** a permissão deve vir do manifesto do plugin (o manifesto do app não a declara). Verifique no **manifesto mesclado** (Android Studio → `AndroidManifest.xml` → aba *Merged Manifest*, ou `android/app/build/intermediates/merged_manifests/`). Se não aparecer, acrescente `<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>` ao manifesto do app.
- **Plugin `google-services` condicional:** o `android/build.gradle.kts` só coloca `com.google.gms:google-services:4.4.2` no classpath, e o `android/app/build.gradle.kts` só o aplica, **se `google-services.json` existir**. Com o Android Gradle Plugin 9.3.1 isso precisa ser compilado **das duas formas** em máquina real: **sem** o arquivo (deve compilar e abrir com push desativado) e **com** o arquivo (deve compilar e registrar o token). Qualquer falha de compatibilidade entre o plugin 4.4.2 e o AGP 9.3.1 aparece aqui.
- **iOS sem `GoogleService-Info.plist`:** o app deve abrir normalmente com push desativado (a inicialização do Firebase em `main.dart` está dentro de `try/catch`, mas uma falha nativa do iOS não é capturada pelo Dart). Confirme que **não trava nem fica parado antes de `runApp`**.
- **Toque na notificação com o app fechado:** o app guarda o toque até a sessão ser restaurada e o roteador redirecionar; depois abre `/notificacoes`. Confirme no aparelho que a tela certa abre (e que sem sessão o toque não abre nada indevido).
- **Primeira execução:** o token só é enviado ao servidor depois que o sistema operacional mostra e o usuário responde ao diálogo de permissão. Negar a permissão não é erro: o app apenas fica sem notificações.
- **API clássica do FCM (deliberada):** o `firebase_messaging` 17 marca `getToken`, `onTokenRefresh` e `deleteToken` como obsoletos (a API nova, `register`/`onRegistered`, entrega o Firebase Installation ID). O app **mantém a API clássica de propósito**: o servidor envia para o **token de registro do FCM** (`PUT devices/push-token`). Migrar para o Installation ID exige **antes** confirmar no servidor que ele aceita esse identificador; senão a entrega de push quebra. O arquivo `lib/push/fcm_push_service.dart` tem `ignore_for_file: deprecated_member_use` por isso.

---

## 7. Build de loja: assinatura e cadeia de suprimentos

### 7.1 Assinatura do Android

**Estado atual:** em `android/app/build.gradle.kts`, o `buildTypes.release` usa `signingConfigs.getByName("debug")` (sobra do modelo do Flutter, com um `TODO`). Um APK/AAB assim **não pode ir para a Play Store** e qualquer pessoa pode reassiná-lo. Antes de qualquer build de loja:

1. **Criar o keystore** (fora do repositório, ex.: `~/segepes/segepes-upload.jks`):
   ```bash
   keytool -genkey -v -keystore ~/segepes/segepes-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
   Guarde o arquivo e as senhas em cofre de senhas da instituição, com cópia de segurança. Perder o keystore (sem o Play App Signing) impede atualizar o app.
2. **Criar `android/key.properties`** (**ignorado pelo git**: está no `android/.gitignore` e no `.gitignore` do projeto; confirme com `git check-ignore -v android/key.properties`):
   ```properties
   storePassword=<senha-do-keystore>
   keyPassword=<senha-da-chave>
   keyAlias=upload
   storeFile=<caminho-absoluto-do-keystore>
   ```
3. **Ligar o `signingConfigs.release`** em `android/app/build.gradle.kts` (lendo o `key.properties`) e trocar `signingConfig = signingConfigs.getByName("debug")` por `signingConfigs.getByName("release")` no `buildTypes.release`. Siga o roteiro oficial de [assinatura de apps Android do Flutter](https://docs.flutter.dev/deployment/android#sign-the-app); essa alteração é feita **na máquina do responsável pela publicação** e comitada **sem** nenhum segredo (só o código que lê o `key.properties`).
4. **Nunca comite** keystore, `key.properties` ou senhas; antes de cada commit, confira `git status`. Prefira o **Play App Signing** (a Google guarda a chave de assinatura final; a sua é só a chave de upload).
5. Para a Play Store, gere `flutter build appbundle --dart-define=API_BASE_URL=https://<host>/api/app/v1`. Verifique a assinatura do artefato final (`apksigner verify --print-certs`): o certificado **não** pode ser o "Android Debug".

> Se o wrapper do Gradle (jar e `gradlew`, não versionados) ainda não tiver sido criado na sua máquina, deixe o Flutter/Android Studio recriá-lo (ver nota em [2](#2-pré-requisitos)) antes de configurar a assinatura.

### 7.2 Cadeia de suprimentos: binário do SQLCipher

O banco local é criptografado com **SQLCipher**. O `sqlite3` 3.9.3 (versão **exata** no `pubspec.yaml`) obtém o binário por um **build hook** que baixa uma biblioteca pré-compilada. No `pubspec.yaml`:

```yaml
hooks:
  user_defines:
    sqlite3:
      source: sqlcipher
```

Consequências e cuidados:

- **Todo build limpo (e todo CI) precisa de acesso a `github.com`.** O hook baixa `libsqlcipher` de `https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-3.9.3/`. O sha256 de cada arquivo está fixado no pacote publicado no pub.dev e é **verificado**: divergência faz o build falhar. Sem rede, o build **falha fechado** (`CouldNotDownloadException`); nunca cai para outro binário. O `flutter test` também aciona o hook.
- **Recomendações (para release e CI):**
  - **Espelhar** os binários em um repositório de artefatos da instituição e apontar o hook para ele com `url_pattern` no mesmo bloco (hoje **não** configurado):
    ```yaml
    hooks:
      user_defines:
        sqlite3:
          source: sqlcipher
          url_pattern: "https://<artefatos>/$RELEASE_TAG/$FILENAME"
    ```
    (`$RELEASE_TAG` vira `sqlite3-3.9.3`; `$FILENAME` é o nome do arquivo, ex.: `libsqlcipher.arm64.macos.dylib`. O sha256 continua sendo verificado.)
  - Ou **guardar em cache no CI** a pasta `.dart_tool/hooks_runner/` (os downloads ficam em `.dart_tool/hooks_runner/shared/sqlite3/build/download-<hash>/`).
  - Opcional: verificar a procedência de um binário baixado com `gh attestation verify --repo simolus3/sqlite3.dart <arquivo>` (atestados SLSA nível 3, disponíveis desde a 3.5.2).
- **Não atualize** o `sqlite3` com `pub upgrade` sem revisar: a versão fixa define o binário.
- **Sem fallback silencioso:** o código de abertura (`lib/data/cache/app_database.dart`) executa `pragma cipher_version` e **recusa abrir o banco** se o SQLCipher não estiver presente. Confira no aparelho (checklist, item 13) que o app abre o banco em build de **release**.
- **Licenças:** o SQLCipher e o OpenSSL (que ele embute) exigem aviso de licença. **O app ainda não tem tela de licenças.** Antes da publicação, inclua os avisos do SQLCipher (Zetetic, licença tipo BSD) e do OpenSSL na tela de licenças do app (ex.: `showLicensePage`/`LicenseRegistry`) e/ou na ficha da loja. O SBOM (CycloneDX) de cada release do `sqlite3` lista as dependências.

---

## 8. Android: backup e transferência de aparelho

**Já feito (decisão R9):** o manifesto define `android:allowBackup="false"` e `android:fullBackupContent="false"`, para o banco local e os arquivos do app não irem para o backup na nuvem.

**Lacuna conhecida:** no **Android 12 (API 31) ou superior**, a **transferência de aparelho para aparelho** (cabo/Wi-Fi ao trocar de celular) **não é impedida** por esses dois atributos. Recomenda-se acrescentar `android:dataExtractionRules`:

1. Criar `android/app/src/main/res/xml/data_extraction_rules.xml`:
   ```xml
   <?xml version="1.0" encoding="utf-8"?>
   <data-extraction-rules>
       <cloud-backup>
           <exclude domain="root"/>
           <exclude domain="file"/>
           <exclude domain="database"/>
           <exclude domain="sharedpref"/>
           <exclude domain="external"/>
       </cloud-backup>
       <device-transfer>
           <exclude domain="root"/>
           <exclude domain="file"/>
           <exclude domain="database"/>
           <exclude domain="sharedpref"/>
           <exclude domain="external"/>
       </device-transfer>
   </data-extraction-rules>
   ```
2. No `<application>` do `AndroidManifest.xml`, acrescentar `android:dataExtractionRules="@xml/data_extraction_rules"` (mantendo `allowBackup="false"` e `fullBackupContent="false"`).
3. Conferir no **manifesto mesclado** que o atributo chegou ao build final (checklist, item 15).

Esta etapa é **recomendada** e **ainda não aplicada** no repositório. Mesmo sem ela, a chave do banco fica no armazenamento seguro (Keystore) e não acompanha a transferência, então um banco transferido não abriria; a regra elimina a cópia do arquivo cifrado.

---

## 9. Privacidade e LGPD

- **Nenhum SDK de analytics ou de crash de terceiros.** O único serviço Firebase é o FCM (`firebase_messaging`, mais `firebase_core`).
- **Logs sem dado pessoal:** nada de `print`/`debugPrint` com token, CPF, senha, nota ou nome; as mensagens de log só trazem códigos e ids (o lint `avoid_print` está ligado).
- **Push genérico:** o texto da notificação não traz dados do aluno; o app busca o conteúdo na API depois.
- **Banco local criptografado** (Drift + SQLCipher) com **chave aleatória de 32 bytes** guardada no armazenamento seguro do sistema (Keychain/Keystore). Tokens e o id da instalação também ficam no armazenamento seguro.
- **Cache só do aluno** (turmas, boletim, frequência, horário, conteúdos, carteirinha), **apagado por inteiro no login, no logout e na troca de contexto**. Solicitações, notificações, foto e PDF não entram no cache de dados; o PDF fica em arquivo temporário privado, apagado no logout e na troca de contexto.
- **Dado antigo é rotulado** ("Atualizado em …") e só é servido por falta de conexão/timeout ou erro 5xx; nunca em resposta 4xx.
- **Em aberto (itens de produto, não de código):** o **encarregado/revisor LGPD ainda não foi nomeado**; falta a **política de privacidade** publicada.

---

## 10. O que é verificado onde

**Roda em CI e na máquina de desenvolvimento** (SDK do Flutter, sem aparelho): `flutter analyze` (zero avisos) e `flutter test` (suíte completa, tela a tela, repositórios, cache, interceptor, push com serviço falso).

**Só um aparelho (ou emulador/simulador) confirma** — por isso existe o checklist abaixo:

| Tema | Por que não dá para testar sem aparelho |
|---|---|
| Armazenamento seguro real (Keychain/Keystore) | os testes usam um armazenamento falso |
| SQLCipher no aparelho (binário nativo, cifra do arquivo) | depende do binário baixado pelo hook e do SO |
| Push FCM (token, permissão, toque, primeiro/segundo plano) | depende de Firebase, APNs e do SO |
| Leitura do QR da carteirinha | depende de câmera e leitor reais |
| Abrir o PDF (`open_filex`) | depende de um leitor de PDF instalado |
| Gesto de puxar para atualizar | gesto real em tela real |
| Layouts em tela pequena, texto grande, teclado aberto | depende de tamanho de tela, acessibilidade e IME |
| Versão real do app (`package_info_plus`) | nos testes o valor é simulado; no aparelho deve ser a versão do `pubspec.yaml` (`1.0.0+1`) |
| Builds Android/iOS (Gradle, Xcode, assinatura) | exigem os SDKs nativos |

---

## 11. Checklist de fumaça no aparelho

**Quem executa:** o responsável do projeto, em um **aluno de teste**, com as credenciais digitadas por ele no momento do teste. Nada disto é gravado em arquivo, commit, issue ou captura de tela compartilhada (CPF, senha, token, host e nomes reais ficam fora). Marque cada linha com **OK**, **Falhou** ou **Obs.** (e escreva a observação).

**Preparação:** build com `--dart-define=API_BASE_URL=https://<host>/api/app/v1` apontando para **homologação**; aparelho Android (e, se possível, iOS) real; para os itens de push, `google-services.json`/`GoogleService-Info.plist` configurados ([6](#6-firebase-e-push)).

### 11.1 Fluxo do aluno

| # | Passo | Resultado esperado | OK / Falhou / Obs. |
|---|---|---|---|
| 1 | Abrir o app, entrar com CPF e senha do aluno de teste; depois **Sair** (tela Conta). | Entra e mostra o boletim; ao sair, volta ao login sem erro. Nenhuma mensagem de erro técnica. | |
| 2 | Entrar com um aluno cuja senha está **pendente** de troca. | Só alcança a tela de troca de senha (não consegue abrir boletim nem outras abas); após trocar, segue para o app normalmente. | |
| 3 | Com a sessão aberta, **matar o app** (fechar nos recentes) e reabrir. | A sessão é restaurada sem pedir login; aparece o boletim. | |
| 4 | Carregar boletim, frequência e horário; ligar o **modo avião**; navegar entre as telas. | Os dados continuam aparecendo, com o aviso **"Atualizado em <data/hora local> — sem conexão"**. | |
| 5 | Desligar o modo avião e atualizar (puxar para atualizar / reabrir a tela). | Os dados atualizam e o aviso de "sem conexão" some. | |
| 6 | Abrir o boletim. | Mostra **nota total** (soma das notas finais); disciplina dispensada, nota oculta e "Ainda nao cursada" aparecem com **"—"** (nunca `0`); a palavra **"média"** não aparece em lugar nenhum; não há "aprovado/reprovado" calculado pelo app. | |
| 7 | Abrir a **carteirinha** e ler o QR com outro aparelho/leitor. | O QR é lido e leva à página pública de validação do SEGEPES; a **foto** aparece (ou as iniciais, se não houver foto). A carteirinha só é pedida ao servidor ao abrir esta tela. | |
| 8 | Em Solicitações: **criar** uma solicitação, **enviar uma mensagem** nela e **cancelá-la** (enquanto pendente). | As três ações funcionam e a lista/detalhe refletem cada uma; mensagem de erro clara se algo falhar. | |
| 9 | Abrir uma solicitação com PDF **Pronto** (preparada pela secretaria no ambiente de homologação): **baixar e abrir**. | O PDF baixa e abre num leitor instalado; sem leitor, o app avisa sem travar. | |
| 10 | **Push:** pedir à secretaria que mude o status de uma solicitação do aluno de teste, com o app em **segundo plano** e depois em **primeiro plano**; tocar na notificação. | Chega aviso com texto **genérico** (sem dados do aluno); em primeiro plano o contador de não lidas atualiza; **tocar abre a tela de notificações** e o item aparece na lista. | |
| 11 | **Trocar de contexto** (usuário com dois perfis/instituições): Conta → lista de instituições/perfis → escolher outro contexto. | Os dados do contexto anterior **somem** (nada do outro contexto aparece, nem sem conexão); os do novo carregam do zero. | |
| 12 | **Revogar o dispositivo**, por dois caminhos (um de cada vez, usando dois aparelhos com o mesmo aluno de teste, A e B). (a) **No site:** revogar o aparelho B. (b) **No app, a partir do aparelho A:** Conta → *Aparelhos conectados* → no item do aparelho B tocar no botão **Revogar acesso** (ícone de celular riscado) → confirmar em **"Revogar acesso?"** (botão *Revogar*). O próprio aparelho (marcado "Este aparelho") não tem o botão: para sair dele use **Sair**. Depois, voltar a usar o aparelho B. | Em (b) o aparelho B some da lista do A. Nos dois caminhos, no próximo uso do B que exigir a API (a renovação da sessão falha na hora; telas só de leitura podem funcionar até o access token expirar, até cerca de 15 min), o app volta ao **login** (sessão inválida), sem laço de erros. | |
| 13 | **Banco local cifrado** (aparelho de teste com root ou emulador; build de **debug**): extrair o arquivo `segepes_cache.db` (ex.: `adb exec-out run-as br.com.segepes.app cat files/segepes_cache.db > cache.db`; no Android o diretório costuma ser `files/`) e abrir com `sqlite3 cache.db ".tables"`. | O `sqlite3` responde **"file is not a database"**; `xxd cache.db \| head` não mostra o texto `SQLite format 3`. | |
| 14 | **Desinstalar e reinstalar** o app, nos **dois** sistemas (no iOS é o caso que importa: os itens do Keychain sobrevivem à desinstalação). Com um aluno de teste logado, desinstalar; reinstalar e abrir; depois entrar de novo. Por fim, **atualizar** o app por cima (instalar um build novo **sem** desinstalar). | Ao abrir depois de reinstalar, o app vai para o **login** (não abre o boletim do aluno anterior). Na primeira abertura de uma instalação nova o app não encontra a marca `instalacao.marca` no diretório de suporte do app (apagado na desinstalação) e apaga do armazenamento seguro a sessão, a `instalacaoId` e a chave do banco local que tenham sobrado; depois grava a marca. Ao entrar de novo é gerada **nova `instalacaoId`**: em Conta → Aparelhos conectados, o aparelho atual é um registro novo (o antigo pode continuar listado até ser revogado, pelo botão **Revogar acesso**, ou expirar). Nenhum dado do uso anterior permanece no aparelho. Na **atualização** por cima a marca continua lá e a sessão é mantida (exceto uma vez, ao instalar o primeiro build com esta marca sobre um build antigo de desenvolvimento). | |

### 11.2 Verificações adicionais (build, Android, push e layout)

| # | Passo | Resultado esperado | OK / Falhou / Obs. |
|---|---|---|---|
| 15 | **Backup/transferência (R9):** abrir o **manifesto mesclado** do build (Android Studio → *Merged Manifest*) e conferir os atributos de `<application>`. | `allowBackup="false"` e `fullBackupContent="false"` presentes; **depois de aplicar [8](#8-android-backup-e-transferência-de-aparelho)**, `dataExtractionRules` presente e com `<device-transfer>` excluindo tudo. Em Android 12+, uma transferência de aparelho de teste não leva o app/dados. | |
| 16 | **`POST_NOTIFICATIONS` (Android 13+):** conferir o manifesto mesclado. | `android.permission.POST_NOTIFICATIONS` presente (vinda do plugin). Se ausente, adicionar ao manifesto do app. | |
| 17 | **Build com e sem `google-services.json`:** `flutter build apk` sem o arquivo e depois com ele em `android/app/`. | Ambos compilam (AGP 9.3.1 + google-services 4.4.2). Sem o arquivo, o app abre com push desativado; com o arquivo, o token é registrado. | |
| 18 | **iOS sem `GoogleService-Info.plist`:** fazer um **clone limpo** do repositório (sem o plist, que é ignorado pelo git; com o `project.pbxproj` já comitado após o passo 5 de [6.2](#62-passo-a-passo)) e compilar/rodar no Xcode em aparelho. Repetir depois **com** o plist no lugar. | Sem o plist: o **build conclui** (sem "Build input file cannot be found"), o app abre normalmente, **não trava nem fica parado antes de `runApp`** e fica com push desativado. Com o plist: o build conclui e o push funciona (item 21). | |
| 19 | **Toque com o app fechado (abertura a frio):** matar o app, enviar um push (item 10), tocar na notificação. | O app abre, restaura a sessão, passa pelo redirecionamento do roteador e **abre a tela de notificações** (não fica na tela de carregamento nem no login). | |
| 20 | **Primeira execução / permissão:** instalar limpo, entrar e observar o diálogo de notificações (Android 13+ e iOS). | O sistema mostra o diálogo; o token só é enviado **depois** da resposta. Negar não gera erro e o resto do app funciona. | |
| 21 | **iOS: APNs/capacidades:** confirmar chave APNs no Firebase e as capacidades *Push Notifications* e *Background Modes → Remote notifications* no Xcode; repetir o item 10 em aparelho iOS real. | Push chega em aparelho iOS (segundo e primeiro plano) e o toque abre as notificações. | |
| 22 | **Assinatura de release ([7.1](#71-assinatura-do-android)):** `apksigner verify --print-certs` no APK/AAB de loja. | O certificado **não** é o "Android Debug". Keystore e `key.properties` não aparecem em `git status`. | |
| 23 | **SQLCipher em release:** instalar o build de **release** e abrir qualquer tela de dados do aluno. | Os dados carregam e vão para o cache (sem erro de banco): o binário SQLCipher foi baixado/espelhado corretamente. | |
| 24 | **Versão real do app (`package_info_plus`):** abrir a tela Conta (rodapé "Versão …") e conferir o aparelho em "Aparelhos conectados" (versão registrada no login). | Mostra a versão do `pubspec.yaml` (hoje `1.0.0`, build `1`), não um valor vazio. | |
| 25 | **Puxar para atualizar:** em boletim, frequência, horário, conteúdos, carteirinha, solicitações (lista e detalhe), notificações e Conta, puxar a lista para baixo. | O indicador aparece e os dados recarregam (com e sem conexão; sem conexão mostra o aviso de dado antigo/erro). | |
| 26 | **Layouts:** repetir as telas principais e o login em **tela pequena**, com **texto grande** (Configurações → Acessibilidade → tamanho da fonte no máximo) e com o **teclado aberto** (login, nova solicitação, mensagem). | Nada fica cortado ou sobreposto; os botões continuam alcançáveis (rolagem funciona); campos não ficam escondidos pelo teclado. | |
| 27 | **Erros de rede e manutenção:** (a) tentar login sem conexão; (b) quando possível, com o site em manutenção. | (a) mensagem clara de falta de conexão e opção de tentar de novo; (b) mensagem de manutenção, **sessão mantida** (não desloga). | |

> **Resultado do teste:** ao terminar, anote data, aparelho(s), versão do Android/iOS e a lista de itens "Falhou/Obs." **sem** dados pessoais, e abra as correções como tarefas separadas.

---

## 12. Pendências de publicação e pendências conhecidas

### 12.1 Antes de publicar nas lojas

- **Contas de desenvolvedor Apple e Google:** definir os **titulares** (dono das contas) e abrir as contas. Em aberto.
- **Tipo de distribuição:** **pública** ou **restrita** (ex.: só para a instituição/aparelhos gerenciados). Em aberto. Se for **pública**, as duas lojas exigem um **login de demonstração com dados fictícios** para a revisão (uma instituição/aluno de teste sem dado real, mantido ativo).
- **Política de privacidade** publicada e o **revisor/encarregado LGPD** nomeado (ainda não nomeado).
- **`applicationId` / bundle id:** hoje `br.com.segepes.app` (escolha provisória). Se for trocar, faça-o **antes da primeira publicação** (depois disso o id não muda): `android/app/build.gradle.kts` (`namespace` e `applicationId`, mais a pasta Kotlin `android/app/src/main/kotlin/...`), `ios/Runner.xcodeproj` (`PRODUCT_BUNDLE_IDENTIFIER`) e refazer o registro dos apps no Firebase (novos `google-services.json` e `GoogleService-Info.plist`).
- **Assinatura de release** ([7.1](#71-assinatura-do-android)), **espelho/cache do binário SQLCipher** ([7.2](#72-cadeia-de-suprimentos-binário-do-sqlcipher)) e **avisos de licença** do SQLCipher/OpenSSL.
- **Ícone, nome de exibição, textos e capturas de tela** da ficha das lojas (hoje o ícone é o padrão do Flutter).
- **Versão:** definir `version:` no `pubspec.yaml` (`nome+build`); a cada envio à loja o número de build aumenta.

### 12.2 Pendências técnicas conhecidas (documentadas, não corrigidas)

| Item | Situação | Ação |
|---|---|---|
| Release assina com a chave de debug | Sobra do modelo do Flutter | [7.1](#71-assinatura-do-android) |
| Download do binário SQLCipher em tempo de build | Exige `github.com` em todo build limpo | Espelhar (`url_pattern`) ou cache de `.dart_tool/hooks_runner` ([7.2](#72-cadeia-de-suprimentos-binário-do-sqlcipher)) |
| Transferência de aparelho no Android 12+ | `allowBackup`/`fullBackupContent` não cobrem | Adicionar `dataExtractionRules` ([8](#8-android-backup-e-transferência-de-aparelho)) |
| `POST_NOTIFICATIONS` | Depende do manifesto do plugin | Conferir no manifesto mesclado (item 16) |
| Plugin google-services 4.4.2 com AGP 9.3.1 | Condicional; não provado em máquina real | Compilar com e sem o arquivo (item 17) |
| iOS sem `GoogleService-Info.plist` | Esperado: push desativado; falha nativa não capturada pelo Dart | Confirmar no aparelho (item 18) |
| API clássica do FCM (obsoleta no `firebase_messaging` 17) | Mantida de propósito (servidor envia ao token de registro) | Só migrar após validar o Installation ID no servidor |
| Tela de licenças | Não existe | Criar e incluir SQLCipher/OpenSSL |
| iOS: capacidades de push e entitlements | Ainda não criados no projeto | [6.2](#62-passo-a-passo), passo 5 |
| Professor | Somente tela provisória | Fase 3 |

---

## Apêndice: comandos úteis

```bash
# a partir da raiz do repositório
flutter doctor -v
flutter pub get
flutter analyze
flutter test
flutter run   --dart-define=API_BASE_URL=https://<host>/api/app/v1
flutter build apk       --dart-define=API_BASE_URL=https://<host>/api/app/v1   # teste interno
flutter build appbundle --dart-define=API_BASE_URL=https://<host>/api/app/v1   # loja (após assinar)
dart run build_runner build --delete-conflicting-outputs                          # só após mudar tabelas do Drift
git check-ignore -v android/key.properties android/app/google-services.json ios/Runner/GoogleService-Info.plist
```
