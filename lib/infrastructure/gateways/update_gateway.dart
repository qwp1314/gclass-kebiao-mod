import '../../core/contracts/update_port.dart';
import '../../services/update_service.dart';

/// 把现有静态 UpdateService 适配为可注入的 UpdatePort。
class UpdateGateway implements UpdatePort {
  const UpdateGateway();

  @override
  Future<UpdateCheckResult> checkForUpdate() => UpdateService.checkForUpdate();

  @override
  Future<String> downloadApk(
    ReleaseInfo release, {
    required DownloadProgress onProgress,
  }) =>
      UpdateService.downloadApk(release, onProgress: onProgress);
}
