import '../../models/app_config.dart';

/// 配置与脚本来源的唯一对外契约。
/// 远程拉取、缓存策略、回退逻辑都在实现内部，应用层只依赖本接口。
abstract interface class ConfigPort {
  Future<AppRemoteConfig> loadInitialConfig();

  Future<String> loadParserScript();

  Future<AppRemoteConfig?> refreshRemoteConfig();
}
