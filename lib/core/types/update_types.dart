import 'platform_results.dart';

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
