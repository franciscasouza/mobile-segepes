import 'dart:io' show Platform;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Descrição do aparelho enviada no login. Só plataforma, versão do app e
/// modelo; nunca nome ou identificadores do dono.
@immutable
class DeviceDescriptor {
  const DeviceDescriptor({
    required this.plataforma,
    required this.versaoApp,
    this.modelo,
  });

  /// "Android" ou "Ios" (valores aceitos pela API).
  final String plataforma;
  final String versaoApp;
  final String? modelo;

  @override
  bool operator ==(Object other) =>
      other is DeviceDescriptor &&
      other.plataforma == plataforma &&
      other.versaoApp == versaoApp &&
      other.modelo == modelo;

  @override
  int get hashCode => Object.hash(plataforma, versaoApp, modelo);
}

abstract class DeviceInfo {
  Future<DeviceDescriptor> describe();
}

/// Implementação sobre `package_info_plus` e `device_info_plus`. Verificada
/// em aparelho (checklist da Task 18); não é testada em `flutter test`.
class PlatformDeviceInfo implements DeviceInfo {
  PlatformDeviceInfo([DeviceInfoPlugin? plugin])
    : _plugin = plugin ?? DeviceInfoPlugin();

  final DeviceInfoPlugin _plugin;

  @override
  Future<DeviceDescriptor> describe() async {
    final package = await PackageInfo.fromPlatform();
    final String plataforma;
    String? modelo;
    if (Platform.isIOS) {
      plataforma = 'Ios';
      modelo = (await _plugin.iosInfo).utsname.machine;
    } else {
      plataforma = 'Android';
      modelo = (await _plugin.androidInfo).model;
    }
    if (modelo.isEmpty) modelo = null;
    return DeviceDescriptor(
      plataforma: plataforma,
      versaoApp: package.version,
      modelo: modelo,
    );
  }
}
