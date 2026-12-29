import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Reuse the local installation identifier across chat, login and account switches.
// This identifier is a display/grouping hint only. It never proves identity.
Future<String> installationId() async {
  const key = 'chat_device_id_v1';
  final prefs = await SharedPreferences.getInstance();
  final existing = prefs.getString(key)?.trim() ?? '';
  if (existing.isNotEmpty) return existing;
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  final id = 'device_$hex';
  await prefs.setString(key, id);
  return id;
}

Future<Map<String, String>> sessionDeviceHeaders() async {
  const channel = MethodChannel('accord/session_device');
  Map<String, String>? device;
  try {
    device = await channel.invokeMapMethod<String, String>('describe');
  } on MissingPluginException {
    // Older builds and desktop clients still have an installation identifier.
  } on PlatformException {
    device = null;
  }
  String version = '';
  try {
    final package = await PackageInfo.fromPlatform();
    version = package.version;
    if (package.buildNumber.isNotEmpty) {
      version = '$version (${package.buildNumber})';
    }
  } on Exception {
    // Device details are optional for login.
  }
  final data = {
    'id': await installationId(),
    'os': device?['os'] ?? (kIsWeb ? 'Web' : defaultTargetPlatform.name),
    'model': device?['model'] ?? '',
    'app_version': version,
  };
  return {
    'x-accord-device':
        base64Url.encode(utf8.encode(jsonEncode(data))).replaceAll('=', '')
  };
}
