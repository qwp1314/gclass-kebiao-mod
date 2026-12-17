import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_config.dart';
import '../models/timetable_state.dart';

class StorageService {
  static const String _timetableKey = 'gdbtu_timetable_data_v1';

  Future<TimetableData> loadTimetable(AppRemoteConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_timetableKey);
    if (raw == null || raw.isEmpty) {
      return TimetableData.empty(config);
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return TimetableData.fromJson(map, config);
    } catch (_) {
      return TimetableData.empty(config);
    }
  }

  /// 返回是否真落盘：setString 失败返回 false 而不抛错，
  /// 调用方需要区分时必须看返回值，不能默认成功。
  Future<bool> saveTimetable(TimetableData data) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.setString(_timetableKey, jsonEncode(data.toJson()));
  }

  Future<void> clearTimetable() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_timetableKey);
  }
}
