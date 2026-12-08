import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'native_bridge.dart';

class ReleaseInfo {
  final String appName;
  final String version;
  final int versionCode;
  final String buildDate;
  final String apkUrl;
  final String downloadFilename;
  final List<String> notes;
  final int? apkSizeBytes;

  const ReleaseInfo({
    required this.appName,
    required this.version,
    required this.versionCode,
    required this.buildDate,
    required this.apkUrl,
    required this.downloadFilename,
    required this.notes,
    this.apkSizeBytes,
  });

  String get sizeLabel {
    final b = apkSizeBytes;
    if (b == null || b <= 0) return 'Android 安装包';
    final mb = b / (1024 * 1024);
    return mb >= 1 ? '${mb.toStringAsFixed(1)} MB' : '${(b / 1024).round()} KB';
  }
}

class UpdateCheckResult {
  final LocalAppInfo localInfo;
  final ReleaseInfo? remote;
  final bool hasUpdate;
  final String? error;

  const UpdateCheckResult({
    required this.localInfo,
    this.remote,
    required this.hasUpdate,
    this.error,
  });
}

class UpdateService {
  /// 更新来源：用户自己的 GitHub 仓库 Releases（tag 形如 v1.0.3+5）。
  static const String repoOwner = 'qwp1314';
  static const String repoName = 'gclass-kebiao-mod';
  static const String releasesPageUrl =
      'https://github.com/$repoOwner/$repoName/releases';
  static const String _apiLatest =
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest';

  /// 解析 tag：`v1.0.3+5` / `1.0.3+5` / `v1.0.3-code5` → (version, versionCode)
  static (String, int) _parseTag(String raw) {
    var tag = raw.trim();
    if (tag.startsWith('v') || tag.startsWith('V')) {
      tag = tag.substring(1);
    }
    var version = tag;
    var code = 0;
    final plus = tag.indexOf('+');
    if (plus >= 0) {
      version = tag.substring(0, plus);
      code = int.tryParse(tag.substring(plus + 1).trim()) ?? 0;
    } else {
      final m = RegExp(r'^(.*?)-?(?:code|build)(\d+)$').firstMatch(tag);
      if (m != null) {
        version = m.group(1)!;
        code = int.tryParse(m.group(2)!) ?? 0;
      }
    }
    version = version.replaceAll(RegExp(r'[-_]+$'), '');
    return (version, code);
  }

  /// 把 Release 正文（Markdown）压成一行一条的更新说明
  static List<String> _parseNotes(String? body) {
    if (body == null || body.trim().isEmpty) return const [];
    final lines = <String>[];
    for (final raw in body.split('\n')) {
      var line = raw.trim();
      if (line.isEmpty || line.startsWith('#') || line.startsWith('---')) {
        continue;
      }
      line = line.replaceFirst(RegExp(r'^[-*+]\s+'), '');
      line = line.replaceFirst(RegExp(r'^\d+\.\s+'), '');
      line = line.replaceAll('**', '').replaceAll('`', '');
      if (line.isEmpty) continue;
      lines.add(line);
      if (lines.length >= 12) break;
    }
    return lines;
  }

  static int _compareSemver(String a, String b) {
    final pa = a.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final pb = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  static Future<UpdateCheckResult> checkForUpdate() async {
    final local = await NativeBridge.getAppInfo();
    try {
      final uri = Uri.parse(
        '$_apiLatest?t=${DateTime.now().millisecondsSinceEpoch}',
      );
      final resp = await http.get(
        uri,
        headers: const {
          'Accept': 'application/vnd.github+json',
          'X-GitHub-Api-Version': '2022-11-28',
        },
      ).timeout(const Duration(seconds: 10));
      if (resp.statusCode == 404) {
        return UpdateCheckResult(
          localInfo: local,
          hasUpdate: false,
          error: '仓库里还没有发布版本，请先在 GitHub 打 tag 发一次 Release',
        );
      }
      if (resp.statusCode == 403 || resp.statusCode == 429) {
        return UpdateCheckResult(
          localInfo: local,
          hasUpdate: false,
          error: 'GitHub 接口访问过于频繁，请稍后再试',
        );
      }
      if (resp.statusCode != 200) {
        return UpdateCheckResult(
          localInfo: local,
          hasUpdate: false,
          error: '检查更新失败（HTTP ${resp.statusCode}）',
        );
      }

      final map = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      final parsed = _parseTag((map['tag_name'] as String?) ?? '');
      final version = parsed.$1.isEmpty
          ? ((map['name'] as String?)?.trim() ?? '1.0.0')
          : parsed.$1;
      var versionCode = parsed.$2;

      String apkUrl = '';
      String downloadFilename = '';
      int? sizeBytes;
      final assets = (map['assets'] as List<dynamic>?) ?? const [];
      for (final asset in assets) {
        if (asset is! Map<String, dynamic>) continue;
        final name = (asset['name'] as String?) ?? '';
        if (!name.toLowerCase().endsWith('.apk')) continue;
        apkUrl = (asset['browser_download_url'] as String?) ?? '';
        downloadFilename = name;
        sizeBytes = (asset['size'] as num?)?.toInt();
        if (versionCode == 0) {
          final m = RegExp(r'(?:code|v|-)(\d+)(?=\.apk$)', caseSensitive: false)
              .firstMatch(name);
          if (m != null) versionCode = int.tryParse(m.group(1)!) ?? 0;
        }
        break;
      }
      if (versionCode == 0) versionCode = 1;

      final publishedAt = (map['published_at'] as String?) ?? '';
      final buildDate =
          publishedAt.length >= 10 ? publishedAt.substring(0, 10) : publishedAt;

      final remote = ReleaseInfo(
        appName: 'GClass 课刻',
        version: version,
        versionCode: versionCode,
        buildDate: buildDate,
        apkUrl: apkUrl,
        downloadFilename: downloadFilename.isEmpty
            ? 'GClass-课刻-v$version.apk'
            : downloadFilename,
        notes: _parseNotes((map['body'] as String?)),
        apkSizeBytes: sizeBytes,
      );

      final newer = (remote.versionCode > local.versionCode) ||
          (remote.versionCode == local.versionCode &&
              _compareSemver(remote.version, local.versionName) > 0);

      if (newer && apkUrl.isEmpty) {
        return UpdateCheckResult(
          localInfo: local,
          remote: remote,
          hasUpdate: false,
          error: '新版本还没上传安装包，请稍后再试',
        );
      }

      return UpdateCheckResult(
        localInfo: local,
        remote: remote,
        hasUpdate: newer,
      );
    } catch (_) {
      return UpdateCheckResult(
        localInfo: local,
        hasUpdate: false,
        error: '网络不可用，无法连接 GitHub',
      );
    }
  }

  /// 国内直连 GitHub 下载经常卡住或超时，失败时依次换镜像重试
  static const List<String> _mirrorPrefixes = <String>[
    'https://ghfast.top/',
    'https://gh-proxy.com/',
    '',
  ];

  /// Streams the APK into the app's private cache directory and returns the saved file path.
  static Future<String> downloadApk(
    ReleaseInfo release, {
    required void Function(int received, int total) onProgress,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('Web 预览环境不支持直接安装 APK');
    }
    if (release.apkUrl.isEmpty) {
      throw StateError('新版本还没上传安装包，请稍后再试');
    }
    final local = await NativeBridge.getAppInfo();
    if (local.cacheDir.isEmpty) {
      throw StateError('无法获取本机缓存目录');
    }

    final updatesDir = Directory('${local.cacheDir}/updates');
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }
    final outFile = File('${updatesDir.path}/gclass_v${release.versionCode}.apk');

    Object? lastError;
    var attempt = 0;
    for (final prefix in _mirrorPrefixes) {
      final url = prefix.isEmpty ? release.apkUrl : '$prefix${release.apkUrl}';
      attempt++;
      try {
        onProgress(0, release.apkSizeBytes ?? 0);
        await _downloadTo(url, outFile, release, onProgress);
        final savedLen = await outFile.length();
        if (savedLen < 100 * 1024) {
          throw StateError('下载文件不完整');
        }
        return outFile.path;
      } catch (e) {
        lastError = e;
        try {
          if (await outFile.exists()) await outFile.delete();
        } catch (_) {}
      }
    }
    throw Exception(_friendlyError(lastError, attempt));
  }

  static String _friendlyError(Object? e, int attempts) {
    final msg = e?.toString() ?? '';
    if (msg.contains('TimeoutException') || msg.contains('timed out')) {
      return '下载超时（已尝试 $attempts 个通道）。网络较慢时可稍后重试，或到 GitHub Releases 页手动下载';
    }
    if (msg.contains('SocketException') || msg.contains('HandshakeException')) {
      return '连接被中断（已尝试 $attempts 个通道），请检查网络后重试';
    }
    return msg.replaceFirst('Exception: ', '').replaceFirst('Bad state: ', '');
  }

  static Future<void> _downloadTo(
    String url,
    File outFile,
    ReleaseInfo release,
    void Function(int received, int total) onProgress,
  ) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(url));
      request.headers['Accept'] = 'application/octet-stream';
      final response = await client.send(request).timeout(
            const Duration(seconds: 45),
          );
      if (response.statusCode != 200) {
        throw HttpException('下载失败（HTTP ${response.statusCode}）');
      }
      final total = response.contentLength ?? release.apkSizeBytes ?? 0;
      var received = 0;
      final startedAt = DateTime.now();
      final sink = outFile.openWrite();
      try {
        // 卡住 30 秒没有任何数据就判为断流，换下一个通道
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 30),
          onTimeout: (s) => s.addError(
            TimeoutException('下载中断', const Duration(seconds: 30)),
          ),
        )) {
          sink.add(chunk);
          received += chunk.length;
          // 20 秒还拉不到 400KB 说明这条通道基本废，直接换下一条
          if (received < 400 * 1024 &&
              DateTime.now().difference(startedAt) >
                  const Duration(seconds: 20)) {
            throw TimeoutException('通道速度过慢', const Duration(seconds: 20));
          }
          onProgress(received, total);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
    } finally {
      client.close();
    }
  }
}
