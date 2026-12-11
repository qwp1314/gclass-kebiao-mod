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

  /// 检查更新的通道。直连最干净但国内经常连不上，
  /// 所以同时打三个源、谁先成功用谁 —— 不再是一个地址 10 秒硬等再报错。
  static const List<String> _apiPrefixes = <String>[
    '',
    'https://gh-proxy.com/',
    'https://ghfast.top/',
  ];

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

  /// 多通道竞速：任意一条先返回 200 就采用，其余请求直接丢弃。
  static Future<http.Response> _fetchLatestJson() async {
    final completer = Completer<http.Response>();
    final clients = <http.Client>[];
    var pending = _apiPrefixes.length;
    Object? lastError;

    void settleError(Object e) {
      lastError = e;
      pending--;
      if (pending == 0 && !completer.isCompleted) {
        completer.completeError(lastError ?? StateError('所有通道都失败'));
      }
    }

    for (final prefix in _apiPrefixes) {
      final url = '$prefix$_apiLatest?t=${DateTime.now().millisecondsSinceEpoch}';
      final client = http.Client();
      clients.add(client);
      client
          .get(Uri.parse(url), headers: const {
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
          })
          .timeout(const Duration(seconds: 7))
          .then((resp) {
        if (resp.statusCode == 200 && !completer.isCompleted) {
          completer.complete(resp);
        } else {
          settleError(StateError('HTTP ${resp.statusCode}'));
        }
      }).catchError((Object e) {
        settleError(e);
      });
    }

    try {
      return await completer.future;
    } finally {
      for (final c in clients) {
        try {
          c.close();
        } catch (_) {}
      }
    }
  }

  static Future<UpdateCheckResult> checkForUpdate() async {
    final local = await NativeBridge.getAppInfo();
    try {
      final resp = await _fetchLatestJson();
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
        appName: 'GClass',
        version: version,
        versionCode: versionCode,
        buildDate: buildDate,
        apkUrl: apkUrl,
        downloadFilename: downloadFilename.isEmpty
            ? 'GClass-v$version.apk'
            : downloadFilename,
        // 更新内容固定这一句，不再按 Release 正文解析
        notes: const ['修复了已知问题'],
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
    } catch (e) {
      final msg = e.toString();
      final timeout = msg.contains('TimeoutException');
      return UpdateCheckResult(
        localInfo: local,
        hasUpdate: false,
        error: timeout
            ? '检查更新超时（已试 ${_apiPrefixes.length} 个通道），请稍后重试'
            : '网络不可用，无法连接更新服务器',
      );
    }
  }

  /// 下载通道，顺序按实测速度排：gh-proxy 最快，直连次之，ghfast 常常只有几十 KB/s。
  /// 真正下载前还会对每条通道做一次 64KB 测速，取最快的那条，
  /// 所以这个顺序只是兜底，不必依赖它。
  static const List<String> _mirrorPrefixes = <String>[
    'https://gh-proxy.com/',
    '',
    'https://ghfast.top/',
    'https://ghproxy.net/',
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

    // 先测速：给每条通道一次机会，拿到响应就算通，耗时短的排前面
    final ranked = await _rankMirrors(release.apkUrl);

    Object? lastError;
    var attempt = 0;
    for (final prefix in ranked) {
      final url = prefix.isEmpty ? release.apkUrl : '$prefix${release.apkUrl}';
      attempt++;
      try {
        // 上一轮已经下了一部分就从断点继续，不要从头再来
        var startAt = 0;
        if (await outFile.exists()) {
          startAt = await outFile.length();
          final total = release.apkSizeBytes ?? 0;
          if (total > 0 && startAt >= total) startAt = 0;
        }
        // 续传时把已有进度先报到界面上，避免进度条从 0 突然跳到一半
        onProgress(startAt, release.apkSizeBytes ?? 0);
        await _downloadTo(url, outFile, release, onProgress, startAt: startAt);
        final savedLen = await outFile.length();
        if (savedLen < 100 * 1024) {
          throw StateError('下载文件不完整');
        }
        final total = release.apkSizeBytes ?? 0;
        if (total > 0 && savedLen < total * 0.98) {
          throw StateError('下载文件不完整');
        }
        return outFile.path;
      } catch (e) {
        lastError = e;
        // 只有「文件根本下不动」才删；有进度就留着给下一条通道续传
        try {
          if (await outFile.exists() && await outFile.length() < 100 * 1024) {
            await outFile.delete();
          }
        } catch (_) {}
      }
    }
    throw Exception(_friendlyError(lastError, attempt));
  }

  /// 给每条通道发一个只取 1 字节的 Range 请求，能通且回得快就排前面。
  /// 全部失败时退回原始顺序，让下载阶段去重试拿真实错误。
  static Future<List<String>> _rankMirrors(String apkUrl) async {
    final scored = <MapEntry<String, int>>[];
    await Future.wait(_mirrorPrefixes.map((prefix) async {
      final url = prefix.isEmpty ? apkUrl : '$prefix$apkUrl';
      final sw = Stopwatch()..start();
      final client = http.Client();
      try {
        final req = http.Request('GET', Uri.parse(url));
        req.headers['Range'] = 'bytes=0-0';
        final resp = await client.send(req).timeout(const Duration(seconds: 5));
        sw.stop();
        if (resp.statusCode == 200 || resp.statusCode == 206) {
          scored.add(MapEntry(prefix, sw.elapsedMilliseconds));
        }
      } catch (_) {
        // 这条通道测速失败，直接不进候选
      } finally {
        client.close();
      }
    }));
    if (scored.isEmpty) return _mirrorPrefixes;
    scored.sort((a, b) => a.value.compareTo(b.value));
    return scored.map((e) => e.key).toList();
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
    void Function(int received, int total) onProgress, {
    int startAt = 0,
  }) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(url));
      request.headers['Accept'] = 'application/octet-stream';
      if (startAt > 0) {
        // 断点续传：镜像站基本都支持 Range，不支持会回 200 就当从头下
        request.headers['Range'] = 'bytes=$startAt-';
      }
      final response = await client.send(request).timeout(
            const Duration(seconds: 45),
          );
      final resuming = startAt > 0 && response.statusCode == 206;
      if (response.statusCode != 200 && response.statusCode != 206) {
        throw HttpException('下载失败（HTTP ${response.statusCode}）');
      }
      final total = resuming
          ? startAt + (response.contentLength ?? 0)
          : (response.contentLength ?? release.apkSizeBytes ?? 0);
      var received = resuming ? startAt : 0;
      final startedAt = DateTime.now();
      final baseReceived = received;
      final sink = outFile.openWrite(
        mode: resuming ? FileMode.append : FileMode.write,
      );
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
          // 12 秒还拉不到 200KB 说明这条通道基本废，直接换下一条。
          // 只统计本段新增字节，别把断点之前下载的量算成速度。
          if (received - baseReceived < 200 * 1024 &&
              DateTime.now().difference(startedAt) >
                  const Duration(seconds: 12)) {
            throw TimeoutException('通道速度过慢', const Duration(seconds: 12));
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
