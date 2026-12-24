import '../types/update_types.dart';

typedef DownloadProgress = void Function(int received, int total);

/// 版本检查与 APK 下载契约。镜像选择、断点续传等细节对 UI 透明。
abstract interface class UpdatePort {
  Future<UpdateCheckResult> checkForUpdate();

  Future<String> downloadApk(
    ReleaseInfo release, {
    required DownloadProgress onProgress,
  });
}
