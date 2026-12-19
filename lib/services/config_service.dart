import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_config.dart';

class ConfigService {
  static const String remoteConfigUrl = 'https://arousx.fun/kebiao/config.json';
  static const String _cachedConfigKey = 'remote_config_json_v1';
  static const String _cachedParserKey = 'remote_parser_js_v1';

  /// Loads cached remote config if available, otherwise bundled asset config.
  /// Always succeeds offline in milliseconds.
  Future<AppRemoteConfig> loadInitialConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_cachedConfigKey);
    if (cached != null && cached.isNotEmpty) {
      try {
        return AppRemoteConfig.fromJson(
          jsonDecode(cached) as Map<String, dynamic>,
        );
      } catch (_) {
        // Fallback to bundled asset
      }
    }
    final bundled = await rootBundle.loadString('assets/config/config.json');
    return AppRemoteConfig.fromJson(
      jsonDecode(bundled) as Map<String, dynamic>,
    );
  }

  /// Always uses the parser bundled with this APK.
  /// The original app cached parser.js from arousx.fun in SharedPreferences;
  /// that stale cache would silently shadow every parser fix shipped in the APK.
  Future<String> loadParserScript() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cachedParserKey);
    } catch (_) {}
    return rootBundle.loadString('assets/config/parser.js');
  }

  /// Silently checks https://arousx.fun/kebiao/config.json & parser.js.
  /// Never uploads any student data. Returns updated config if successful.
  Future<AppRemoteConfig?> refreshRemoteConfig() async {
    try {
      final res = await http
          .get(Uri.parse(remoteConfigUrl))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;

      final decoded = utf8.decode(res.bodyBytes);
      final map = jsonDecode(decoded) as Map<String, dynamic>;
      final config = AppRemoteConfig.fromJson(map);
      if (config.bellSchedule.isEmpty) return null;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cachedConfigKey, decoded);

      // Also fetch latest parser.js over HTTPS
      final parserUrl = config.urls.parserScriptUrl;
      if (parserUrl.startsWith('https://')) {
        try {
          final jsRes = await http
              .get(Uri.parse(parserUrl))
              .timeout(const Duration(seconds: 6));
          if (jsRes.statusCode == 200) {
            final jsBody = utf8.decode(jsRes.bodyBytes);
            // Never cache remote parser.js: it must always match the APK's
            // bundled parser, otherwise new exam-sync fixes have no effect.
            if (jsBody.contains('__GDBTU_PARSER__')) {
              await prefs.remove(_cachedParserKey);
            }
          }
        } catch (_) {
          // Keep cached or bundled parser.js
        }
      }

      return config;
    } catch (_) {
      return null;
    }
  }
}
