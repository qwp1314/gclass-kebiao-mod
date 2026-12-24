import '../../models/app_config.dart';
import '../../models/timetable_state.dart';

/// 课表数据持久化契约。存储介质、序列化格式、容错方式由实现内部决定。
abstract interface class TimetableStorePort {
  Future<TimetableData> loadTimetable(AppRemoteConfig config);

  /// 返回是否真正落盘；调用方按返回值判断，不依赖异常。
  Future<bool> saveTimetable(TimetableData data);

  Future<void> clearTimetable();
}
